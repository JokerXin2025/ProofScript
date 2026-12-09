/-
ProofText inline AST, TeX-style command parser, and custom Lean DSL parser combinator.

Portions of the custom DSL `ParserFn` and source-position mapping design are adapted from
or inspired by Verso (`Verso.Parser` / `Verso.SyntaxUtils`):
Copyright (c) 2023-2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/
import Lean

namespace ProofScript.ProofText

open Lean Parser

structure ElabOptions where
  template : Option String := none
  expected : Option String := none
  deriving Inhabited

structure ElabTerm where
  options : ElabOptions := {}
  source : String
  expr : Option Expr := none
  ref : Option Json := none
  sourcePos? : Option (String.Pos.Raw × String.Pos.Raw) := none
  deriving Inhabited

instance : ToJson ElabOptions where
  toJson options := json% {
    template: $(options.template), expected: $(options.expected) }

instance : ToJson ElabTerm where
  toJson term := json% {
    template: $(term.options.template), expected: $(term.options.expected),
    source: $(term.source), expr: $(term.ref) }

inductive ReferenceKind where
| heading
| theorem
| definition
| figure
deriving Repr, BEq, Hashable, ToJson

inductive Inline where
| text (value : String)
| strong (content : Array Inline)
| emphasis (content : Array Inline)
| code (value : String)
| strike (content : Array Inline)
| underline (content : Array Inline)
| highlight (content : Array Inline)
| superscript (content : Array Inline)
| subscript (content : Array Inline)
| rm (content : Array Inline)
| sf (content : Array Inline)
| tt (content : Array Inline)
| link (content : Array Inline) (url : String)
| reference (kind : ReferenceKind) (label : String)
| math (latex : String)
| elab (term : ElabTerm)
deriving ToJson

structure Cursor where
  input : String
  pos : String.Pos.Raw
  stop : String.Pos.Raw
  deriving Inhabited

structure ParseError where
  startPos : String.Pos.Raw
  stopPos : String.Pos.Raw
  message : String
  deriving Inhabited

def Cursor.atEnd (c : Cursor) : Bool :=
  c.pos.byteIdx >= c.stop.byteIdx

def Cursor.curr? (c : Cursor) : Option Char :=
  if c.atEnd then none else some (c.pos.get c.input)

def Cursor.next (c : Cursor) : Cursor :=
  if c.atEnd then c else { c with pos := c.pos.next c.input }

def Cursor.extract (c : Cursor) (start stop : String.Pos.Raw) : String :=
  String.Pos.Raw.extract c.input start stop

def failAt (startPos stopPos : String.Pos.Raw) (message : String) : Except ParseError α :=
  .error { startPos, stopPos, message }

def failHere (c : Cursor) (message : String) : Except ParseError α :=
  .error { startPos := c.pos, stopPos := c.next.pos, message }

def isHorizSpace (ch : Char) : Bool :=
  ch == ' ' || ch == '\t' || ch == '\r'

partial def consumeWhitespace (c : Cursor) (newlines : Nat := 0) : Cursor × Nat :=
  match c.curr? with
  | some '\n' => consumeWhitespace c.next (newlines + 1)
  | some ch =>
      if isHorizSpace ch then consumeWhitespace c.next newlines
      else (c, newlines)
  | none => (c, newlines)

partial def takeWhileCursor (c : Cursor) (p : Char → Bool) : String × Cursor :=
  let rec loop (cur : Cursor) : Cursor :=
    match cur.curr? with
    | some ch => if p ch then loop cur.next else cur
    | none => cur
  let next := loop c
  (c.extract c.pos next.pos, next)

def validLabel (label : String) : Bool :=
  match label.toList with
  | [] => false
  | first :: rest =>
      first.isAlpha && rest.all fun c => c.isAlphanum || c == '-' || c == '_'

def validDeclReference (label : String) : Bool :=
  !label.isEmpty &&
    label.toList.all (fun c => c.isAlphanum || c == '_' || c == '.') &&
    (label.splitOn ".").all (!·.isEmpty)

def appendText (out : Array Inline) (text : String) : Array Inline :=
  if text.isEmpty then out
  else
    match out.back? with
    | some (.text previous) => out.pop.push (.text (previous ++ text))
    | _ => out.push (.text text)

def appendInline (out : Array Inline) (item : Inline) : Array Inline :=
  match item with
  | .text t => appendText out t
  | _ => out.push item

def appendInlines (out : Array Inline) (items : Array Inline) : Array Inline :=
  items.foldl appendInline out

def parseElabOptions (source : String) : Except String ElabOptions := do
  let mut result : ElabOptions := {}
  for raw in source.splitOn "," do
    let item := raw.trimAscii.toString
    if item.isEmpty then continue
    let parts := item.splitOn ":="
    let #[key, value] := parts.toArray
      | throw "invalid \\elab option; expected 'name := \"value\"'"
    let value := value.trimAscii.toString
    unless value.length >= 2 && value.startsWith "\"" && value.endsWith "\"" do
      throw "invalid \\elab option value; expected a string literal"
    let value := value.drop 1 |>.dropEnd 1 |>.toString
    match key.trimAscii.toString with
    | "template" =>
        unless result.template.isNone do throw "duplicate \\elab option 'template'"
        result := { result with template := some value }
    | "expected" =>
        unless result.expected.isNone do throw "duplicate \\elab option 'expected'"
        result := { result with expected := some value }
    | _ => throw s!"unknown \\elab option '{key.trimAscii}'"
  return result

/-- Scan a `{...}` block containing a Lean term, balancing braces while respecting
    Lean string literals, character literals, line comments, and block comments. -/
partial def scanLeanBraced (c : Cursor) (openPos : String.Pos.Raw) :
    Except ParseError (String × (String.Pos.Raw × String.Pos.Raw) × Cursor) :=
  let bodyStart := c.pos
  let rec loop (cur : Cursor) (depth : Nat) (mode : Nat) (escaped : Bool) :
      Except ParseError (String × (String.Pos.Raw × String.Pos.Raw) × Cursor) :=
    match cur.curr? with
    | none => failAt openPos cur.pos "unclosed \\elab expression"
    | some ch =>
        let next := cur.next
        if mode == 1 then -- string literal
          if escaped then loop next depth mode false
          else if ch == '\\' then loop next depth mode true
          else if ch == '"' then loop next depth 0 false
          else loop next depth mode false
        else if mode == 2 then -- char literal
          if escaped then loop next depth mode false
          else if ch == '\\' then loop next depth mode true
          else if ch == '\'' then loop next depth 0 false
          else loop next depth mode false
        else if mode == 3 then -- line comment
          if ch == '\n' then loop next depth 0 false
          else loop next depth mode false
        else if mode == 4 then -- block comment
          if ch == '-' && next.curr? == some '/' then
            loop next.next depth 0 false
          else loop next depth mode false
        else if ch == '"' then loop next depth 1 false
        else if ch == '\'' then loop next depth 2 false
        else if ch == '-' && next.curr? == some '-' then
          loop next.next depth 3 false
        else if ch == '/' && next.curr? == some '-' then
          loop next.next depth 4 false
        else if ch == '{' then loop next (depth + 1) 0 false
        else if ch == '}' then
          if depth == 1 then
            .ok (c.extract bodyStart cur.pos, (bodyStart, cur.pos), next)
          else loop next (depth - 1) 0 false
        else loop next depth 0 false
  loop c 1 0 false

partial def scanElabOptionsParens (c : Cursor) (openPos : String.Pos.Raw) :
    Except ParseError (String × Cursor) :=
  let bodyStart := c.pos
  let rec loop (cur : Cursor) (depth : Nat) (inString : Bool) (escaped : Bool) :
      Except ParseError (String × Cursor) :=
    match cur.curr? with
    | none => failAt openPos cur.pos "unclosed \\elab options"
    | some ch =>
        let next := cur.next
        if inString then
          if escaped then loop next depth true false
          else if ch == '\\' then loop next depth true true
          else if ch == '"' then loop next depth false false
          else loop next depth true false
        else if ch == '"' then loop next depth true false
        else if ch == '(' then loop next (depth + 1) false false
        else if ch == ')' then
          if depth == 1 then .ok (c.extract bodyStart cur.pos, next)
          else loop next (depth - 1) false false
        else loop next depth false false
  loop c 1 false false

def parseElabCommand (c : Cursor) (cmdStart : String.Pos.Raw) :
    Except ParseError (ElabTerm × Cursor) := do
  let (afterOpts, options) ←
    if c.curr? == some '(' then
      let optOpen := c.pos
      let (rawOpts, rest) ← scanElabOptionsParens c.next optOpen
      match parseElabOptions rawOpts with
      | .ok opts => pure (rest, opts)
      | .error msg => failAt optOpen rest.pos msg
    else
      pure (c, {})
  unless afterOpts.curr? == some '{' do
    failAt cmdStart afterOpts.pos "\\elab expects '{...}'"
  let braceOpen := afterOpts.pos
  let (source, range, rest) ← scanLeanBraced afterOpts.next braceOpen
  return ({ options, source, sourcePos? := some range }, rest)

/-- Scan `#* {...}#*` raw content.
    When `hashCount == 0`, nested `{` and `}` are balanced.
    When `hashCount > 0`, scans verbatim until `}` followed by `hashCount` `#` characters. -/
partial def parseHashBracedRaw (c : Cursor) (cmdStart : String.Pos.Raw)
    (cmdName : String) (unclosedMsg : String) : Except ParseError (String × Cursor) := do
  let (hashes, afterHashes) := takeWhileCursor c (· == '#')
  let hashCount := hashes.length
  unless afterHashes.curr? == some '{' do
    failAt cmdStart afterHashes.pos s!"expected '\{...}' after '{cmdName}'"
  let openBracePos := afterHashes.pos
  let bodyStart := afterHashes.next.pos
  if hashCount == 0 then
    let rec loopBraced (cur : Cursor) (depth : Nat) : Except ParseError (String × Cursor) :=
      match cur.curr? with
      | none => failAt openBracePos cur.pos unclosedMsg
      | some '{' => loopBraced cur.next (depth + 1)
      | some '}' =>
          if depth == 1 then
            .ok (c.extract bodyStart cur.pos, cur.next)
          else loopBraced cur.next (depth - 1)
      | some _ => loopBraced cur.next depth
    loopBraced afterHashes.next 1
  else
    let rec loopHashes (cur : Cursor) : Except ParseError (String × Cursor) :=
      match cur.curr? with
      | none => failAt openBracePos cur.pos unclosedMsg
      | some '}' =>
          let (closingHashes, afterClose) := takeWhileCursor cur.next (· == '#')
          if closingHashes.length >= hashCount then
            let endCur := Id.run do
              let mut endCur := cur.next
              for _ in [:hashCount] do
                endCur := endCur.next
              return endCur
            .ok (c.extract bodyStart cur.pos, endCur)
          else
            loopHashes afterClose
      | some _ => loopHashes cur.next
    loopHashes afterHashes.next

/-- Check whether `c` is positioned at a pure block-only command (`\-`, `\+`, `\<num>`, `\"`, `\[`). -/
def isPureBlockCommandAt (c : Cursor) : Option (String × Cursor) :=
  if c.curr? != some '\\' then none
  else
    let after := c.next
    match after.curr? with
    | some '-' => some ("\\-", after.next)
    | some '+' => some ("\\+", after.next)
    | some '"' => some ("\\\"", after.next)
    | some '[' => some ("\\[", after.next)
    | some ch =>
        if ch.isDigit then
          let (digits, rest) := takeWhileCursor after Char.isDigit
          some (s!"\\{digits}", rest)
        else none
    | none => none

private def isOrdinaryInlineChar (ch : Char) : Bool :=
  !isHorizSpace ch && ch != '\n' && ch != '\\' && ch != '$' && ch != '{' && ch != '}'

mutual

  /-- Parse inline elements inside a `{...}` container (or top-level inline input when `expectCloseBrace = false`). -/
  partial def parseInlinesInContext (c : Cursor) (expectCloseBrace : Bool)
      (openPos : String.Pos.Raw) (unclosedMsg : String) :
      Except ParseError (Array Inline × Cursor) := do
    let (c0, _) := consumeWhitespace c
    if c0.atEnd then
      if expectCloseBrace then failAt openPos c0.pos unclosedMsg
      else return (#[], c0)
    if expectCloseBrace && c0.curr? == some '}' then
      return (#[], c0.next)
    let rec loop (cur : Cursor) (out : Array Inline) :
        Except ParseError (Array Inline × Cursor) := do
      let (out', afterItem) ← parseOneInlineItem cur out
      let (cNext, sepNewlines) := consumeWhitespace afterItem
      if cNext.atEnd then
        if expectCloseBrace then failAt openPos cNext.pos unclosedMsg
        else return (out', cNext)
      if expectCloseBrace && cNext.curr? == some '}' then
        return (out', cNext.next)
      if sepNewlines >= 2 then
        failAt afterItem.pos cNext.pos "paragraph break is not allowed inside an inline element"
      let out'' := if sepNewlines == 1 then appendText out' " " else out'
      loop cNext out''
    loop c0 #[]

  /-- Parse a single inline item at `c` (where `c` is already at a non-whitespace character)
      and append it to `out`. -/
  partial def parseOneInlineItem (c : Cursor) (out : Array Inline) :
      Except ParseError (Array Inline × Cursor) := do
    match c.curr? with
    | none => return (out, c)
    | some '}' => failHere c "unexpected '}'"
    | some '{' =>
        let openPos := c.pos
        let (inner, afterClose) ← parseInlinesInContext c.next true openPos "unclosed '{'"
        let out := appendText out "{"
        let out := appendInlines out inner
        let out := appendText out "}"
        return (out, afterClose)
    | some '$' =>
        let openPos := c.pos
        let bodyStart := c.next.pos
        let rec scanMath (cur : Cursor) : Except ParseError (Array Inline × Cursor) :=
          match cur.curr? with
          | none => failAt openPos cur.pos "unclosed inline math"
          | some '$' =>
              let latex := c.extract bodyStart cur.pos
              .ok (out.push (.math latex), cur.next)
          | some _ => scanMath cur.next
        scanMath c.next
    | some '\\' =>
        let cmdStart := c.pos
        let after := c.next
        match after.curr? with
        | none => failAt cmdStart after.pos "dangling ProofText escape"
        | some ' ' => return (appendText out " ", after.next)
        | some '\\' => return (appendText out "\\", after.next)
        | some '$' => return (appendText out "$", after.next)
        | some '{' => return (appendText out "{", after.next)
        | some '}' => return (appendText out "}", after.next)
        | some '^' =>
            let afterCmd := after.next
            unless afterCmd.curr? == some '{' do
              failAt cmdStart afterCmd.pos "expected '{...}' after '\\^'"
            let (inner, afterClose) ←
              parseInlinesInContext afterCmd.next true cmdStart "unclosed ProofText command '\\^'"
            return (out.push (.superscript inner), afterClose)
        | some '_' =>
            let afterCmd := after.next
            unless afterCmd.curr? == some '{' do
              failAt cmdStart afterCmd.pos "expected '{...}' after '\\_'"
            let (inner, afterClose) ←
              parseInlinesInContext afterCmd.next true cmdStart "unclosed ProofText command '\\_'"
            return (out.push (.subscript inner), afterClose)
        | some '-' | some '+' | some '"' | some '[' =>
            let ch := after.curr?.getD ' '
            failAt cmdStart after.next.pos s!"block command '\\{ch}' cannot be used as an inline element"
        | some ch =>
            if ch.isDigit then
              let (digits, afterDigits) := takeWhileCursor after Char.isDigit
              failAt cmdStart afterDigits.pos s!"block command '\\{digits}' cannot be used as an inline element"
            else if ch.isAlpha then
              let (name, afterName) := takeWhileCursor after Char.isAlpha
              let parseStyled (ctor : Array Inline → Inline) :
                  Except ParseError (Array Inline × Cursor) := do
                unless afterName.curr? == some '{' do
                  failAt cmdStart afterName.pos s!"expected '\{...}' after '\\{name}'"
                let (inner, afterClose) ←
                  parseInlinesInContext afterName.next true cmdStart s!"unclosed ProofText command '\\{name}'"
                return (out.push (ctor inner), afterClose)
              let parseRef (kind : ReferenceKind) (validate : String → Bool) (errPrefix : String) :
                  Except ParseError (Array Inline × Cursor) := do
                unless afterName.curr? == some '{' do
                  failAt cmdStart afterName.pos s!"expected '\{...}' after '\\{name}'"
                let labelStart := afterName.next.pos
                let rec scanRef (cur : Cursor) : Except ParseError (String × Cursor) :=
                  match cur.curr? with
                  | none => failAt cmdStart cur.pos s!"unclosed ProofText command '\\{name}'"
                  | some '}' => .ok (c.extract labelStart cur.pos, cur.next)
                  | some _ => scanRef cur.next
                let (label, afterClose) ← scanRef afterName.next
                unless validate label do
                  failAt cmdStart afterClose.pos s!"{errPrefix} '{label}'"
                return (out.push (.reference kind label), afterClose)
              match name with
              | "b" => parseStyled Inline.strong
              | "i" => parseStyled Inline.emphasis
              | "u" => parseStyled Inline.underline
              | "d" => parseStyled Inline.strike
              | "h" => parseStyled Inline.highlight
              | "rm" => parseStyled Inline.rm
              | "sf" => parseStyled Inline.sf
              | "tt" => parseStyled Inline.tt
              | "code" =>
                  let (codeStr, afterClose) ←
                    parseHashBracedRaw afterName cmdStart "\\code" "unclosed inline code"
                  return (out.push (.code codeStr), afterClose)
              | "elab" =>
                  let (term, afterClose) ← parseElabCommand afterName cmdStart
                  return (out.push (.elab term), afterClose)
              | "link" =>
                  unless afterName.curr? == some '[' do
                    failAt cmdStart afterName.pos "expected '[url]{...}' after '\\link'"
                  let urlStart := afterName.next.pos
                  let rec scanUrl (cur : Cursor) (bracketDepth : Nat) :
                      Except ParseError (String × Cursor) :=
                    match cur.curr? with
                    | none | some '\n' => failAt cmdStart cur.pos "unclosed '\\link' URL"
                    | some '[' => scanUrl cur.next (bracketDepth + 1)
                    | some ']' =>
                        if bracketDepth == 1 then
                          .ok (c.extract urlStart cur.pos, cur.next)
                        else scanUrl cur.next (bracketDepth - 1)
                    | some _ => scanUrl cur.next bracketDepth
                  let (url, afterUrl) ← scanUrl afterName.next 1
                  unless afterUrl.curr? == some '{' do
                    failAt cmdStart afterUrl.pos "expected '{...}' after '\\link[...]'"
                  let (labelInlines, afterClose) ←
                    parseInlinesInContext afterUrl.next true cmdStart "unclosed ProofText command '\\link'"
                  return (out.push (.link labelInlines url), afterClose)
              | "title" => parseRef .heading validLabel "invalid heading label"
              | "thm" => parseRef .theorem validDeclReference "invalid theorem reference"
              | "def" => parseRef .definition validDeclReference "invalid definition reference"
              | "fig" => parseRef .figure validLabel "invalid figure label"
              | _ => failAt cmdStart afterName.pos s!"unknown ProofText command '\\{name}'"
            else
              failAt cmdStart after.next.pos s!"unknown ProofText command '\\{ch}'"
    | some _ =>
        let (chunk, afterChunk) := takeWhileCursor c isOrdinaryInlineChar
        return (appendText out chunk, afterChunk)

end

def parseInlineCursor (c : Cursor) : Except ParseError (Array Inline) := do
  let (inlines, _) ← parseInlinesInContext c false c.pos "unclosed inline ProofText"
  return inlines

def parseInline (text : String) : Except String (Array Inline) :=
  match parseInlineCursor { input := text, pos := 0, stop := text.rawEndPos } with
  | .ok inlines => .ok inlines
  | .error err => .error err.message

/-! ## Custom Lean Parser Combinator for `{...}` / `#* {...}#*` ProofText Blocks -/

private def startsWithAt (c : ParserContext) (pos : String.Pos.Raw) (prefixStr : String) : Bool := Id.run do
  let mut p := pos
  for ch in prefixStr.toList do
    if c.atEnd p || c.get p != ch then
      return false
    p := c.next p
  return true

private def isTopLevelCommandRecoverLine (c : ParserContext) (lineStart : String.Pos.Raw) : Bool :=
  startsWithAt c lineStart "#page " ||
  startsWithAt c lineStart "add_i18n " ||
  startsWithAt c lineStart "#guard_msgs" ||
  startsWithAt c lineStart "/--" ||
  startsWithAt c lineStart "run_cmd" ||
  startsWithAt c lineStart "set_option "

private partial def skipLeanBracedRaw (c : ParserContext) (pos : String.Pos.Raw) : String.Pos.Raw :=
  let rec loop (p : String.Pos.Raw) (depth : Nat) (mode : Nat) (escaped : Bool) : String.Pos.Raw :=
    if c.atEnd p then p
    else
      let ch := c.get p
      let next := c.next p
      if mode == 1 then
        if escaped then loop next depth mode false
        else if ch == '\\' then loop next depth mode true
        else if ch == '"' then loop next depth 0 false
        else loop next depth mode false
      else if mode == 2 then
        if escaped then loop next depth mode false
        else if ch == '\\' then loop next depth mode true
        else if ch == '\'' then loop next depth 0 false
        else loop next depth mode false
      else if mode == 3 then
        if ch == '\n' then loop next depth 0 false
        else loop next depth mode false
      else if mode == 4 then
        if ch == '-' && !c.atEnd next && c.get next == '/' then
          loop (c.next next) depth 0 false
        else loop next depth mode false
      else if ch == '"' then loop next depth 1 false
      else if ch == '\'' then loop next depth 2 false
      else if ch == '-' && !c.atEnd next && c.get next == '-' then
        loop (c.next next) depth 3 false
      else if ch == '/' && !c.atEnd next && c.get next == '-' then
        loop (c.next next) depth 4 false
      else if ch == '{' then loop next (depth + 1) 0 false
      else if ch == '}' then
        if depth == 1 then next else loop next (depth - 1) 0 false
      else loop next depth 0 false
  loop pos 1 0 false

private def skipHashBracedInParser (c : ParserContext) (pos : String.Pos.Raw) : Option String.Pos.Raw := Id.run do
  let mut p := pos
  let mut hashes := 0
  while !c.atEnd p && c.get p == '#' do
    hashes := hashes + 1
    p := c.next p
  if hashes == 0 || c.atEnd p || c.get p != '{' then
    return none
  p := c.next p
  while !c.atEnd p do
    if c.get p == '}' then
      let mut hp := c.next p
      let mut matched := 0
      while matched < hashes && !c.atEnd hp && c.get hp == '#' do
        matched := matched + 1
        hp := c.next hp
      if matched == hashes then
        return some hp
    p := c.next p
  return none

/-- Low-level parser function for `#* { ... } #*` ProofText DSL blocks. -/
def proofTextBodyFn : ParserFn := fun c s => Id.run do
  let iniSz := s.stackSize
  let startPos := s.pos
  if c.atEnd startPos then
    return s.mkEOIError ["'{'"]
  let mut p := startPos
  let mut hashCount := 0
  while !c.atEnd p && c.get p == '#' do
    hashCount := hashCount + 1
    p := c.next p
  if c.atEnd p || c.get p != '{' then
    return s.mkUnexpectedErrorAt "expected '{' or '#{' to start ProofText" startPos
  let contentStart := c.next p
  let mut found : Option (String.Pos.Raw × String.Pos.Raw) := none
  if hashCount > 0 then
    let mut cur := contentStart
    while !c.atEnd cur do
      if c.get cur == '}' then
        let mut hp := c.next cur
        let mut matched := 0
        while matched < hashCount && !c.atEnd hp && c.get hp == '#' do
          matched := matched + 1
          hp := c.next hp
        if matched == hashCount then
          found := some (cur, hp)
          break
      cur := c.next cur
  else
    let mut cur := contentStart
    let mut depth : Nat := 1
    let mut lastClosePos? : Option String.Pos.Raw := none
    while !c.atEnd cur do
      let ch := c.get cur
      if ch == '\\' then
        let next := c.next cur
        if c.atEnd next then
          cur := next
        else
          let ch1 := c.get next
          if ch1 == '\\' || ch1 == '{' || ch1 == '}' || ch1 == '$' || ch1 == ' ' then
            cur := c.next next
          else if ch1 == '[' then
            let mut lp := c.next next
            while !c.atEnd lp && c.get lp != ']' && c.get lp != '\n' && c.get lp != '{' do
              lp := c.next lp
            if !c.atEnd lp && c.get lp == ']' then
              if let some afterHashBlock := skipHashBracedInParser c (c.next lp) then
                cur := afterHashBlock
              else
                cur := c.next lp
            else
              cur := next
          else if startsWithAt c next "code" then
            let afterCode : String.Pos.Raw := ⟨next.byteIdx + 4⟩
            if let some afterHashBlock := skipHashBracedInParser c afterCode then
              cur := afterHashBlock
            else
              cur := afterCode
          else if startsWithAt c next "elab" then
            let mut ep : String.Pos.Raw := ⟨next.byteIdx + 4⟩
            if !c.atEnd ep && c.get ep == '(' then
              let mut pDepth := 1
              ep := c.next ep
              while !c.atEnd ep && pDepth > 0 do
                if c.get ep == '(' then pDepth := pDepth + 1
                else if c.get ep == ')' then pDepth := pDepth - 1
                ep := c.next ep
            if !c.atEnd ep && c.get ep == '{' then
              cur := skipLeanBracedRaw c (c.next ep)
            else
              cur := ep
          else
            cur := next
      else if ch == '{' then
        depth := depth + 1
        cur := c.next cur
      else if ch == '}' then
        depth := depth - 1
        if depth == 0 then
          found := some (cur, c.next cur)
          break
        else
          lastClosePos? := some cur
          cur := c.next cur
      else if ch == '\n' && depth > 0 && lastClosePos?.isSome then
        let nextLine := c.next cur
        if isTopLevelCommandRecoverLine c nextLine then
          if let some closePos := lastClosePos? then
            found := some (closePos, c.next closePos)
            break
        cur := nextLine
      else
        cur := c.next cur
    if found.isNone then
      if let some closePos := lastClosePos? then
        found := some (closePos, c.next closePos)
  let some (contentStop, closeStop) := found
    | return s.mkUnexpectedErrorAt "unclosed ProofText block" startPos
  let sAfterClose := whitespace c (s.setPos closeStop)
  let trailingStop := sAfterClose.pos
  let openInfo := SourceInfo.original
    (c.mkEmptySubstringAt startPos) startPos
    (c.mkEmptySubstringAt contentStart) contentStart
  let contentInfo := SourceInfo.original
    (c.mkEmptySubstringAt contentStart) contentStart
    (c.mkEmptySubstringAt contentStop) contentStop
  let closeInfo := SourceInfo.original
    (c.mkEmptySubstringAt contentStop) contentStop
    (c.substring closeStop trailingStop) closeStop
  let openAtom := Syntax.atom openInfo (c.extract startPos contentStart)
  let contentAtom := Syntax.atom contentInfo (c.extract contentStart contentStop)
  let closeAtom := Syntax.atom closeInfo (c.extract contentStop closeStop)
  let sOut := sAfterClose.pushSyntax openAtom |>.pushSyntax contentAtom |>.pushSyntax closeAtom
  return sOut.mkNode `ProofScript.ProofText.proofTextBody iniSz

def proofTextBody : Parser where
  fn := proofTextBodyFn

@[combinator_parenthesizer proofTextBody]
def proofTextBody.parenthesizer := PrettyPrinter.Parenthesizer.visitToken

@[combinator_formatter proofTextBody]
def proofTextBody.formatter := PrettyPrinter.Formatter.visitAtom Name.anonymous

/-- Extract the raw ProofText content string and a cursor anchored to the file's `FileMap` positions
    when available. -/
def extractProofTextCursor [Monad m] [MonadFileMap m] (body : Syntax) : m (String × Cursor) := do
  let contentStx := body[1]
  let raw := contentStx.getAtomVal
  let fileMap ← getFileMap
  match contentStx.getPos?, contentStx.getTailPos? with
  | some startPos, some stopPos =>
      if String.Pos.Raw.extract fileMap.source startPos stopPos == raw then
        return (raw, { input := fileMap.source, pos := startPos, stop := stopPos })
      else
        return (raw, { input := raw, pos := 0, stop := raw.rawEndPos })
  | _, _ =>
      return (raw, { input := raw, pos := 0, stop := raw.rawEndPos })

def throwProofTextError [Monad m] [MonadError m] (fallbackRef : Syntax) (err : ParseError) : m α :=
  let ref := Syntax.atom (.synthetic err.startPos err.stopPos true) ""
  if err.startPos.byteIdx > 0 then
    throwErrorAt ref err.message
  else
    throwErrorAt fallbackRef err.message

def parseInlineSyntax [Monad m] [MonadFileMap m] [MonadError m] (body : Syntax) :
    m (String × Array Inline) := do
  let (raw, cursor) ← extractProofTextCursor body
  match parseInlineCursor cursor with
  | .ok inlines => return (raw, inlines)
  | .error err => throwProofTextError body err

end ProofScript.ProofText
