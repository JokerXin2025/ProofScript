import Lean

namespace ProofScript.ProofText

open Lean

structure ElabOptions where
  template : Option String := none
  expected : Option String := none
  deriving Inhabited

structure ElabTerm where
  options : ElabOptions := {}
  source : String
  expr : Option Expr := none
  ref : Option Json := none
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
| strongEmphasis (content : Array Inline)
| code (value : String)
| strike (content : Array Inline)
| underline (content : Array Inline)
| highlight (content : Array Inline)
| superscript (content : Array Inline)
| subscript (content : Array Inline)
| link (content : Array Inline) (url : String)
| reference (kind : ReferenceKind) (label : String)
| math (latex : String)
| elab (term : ElabTerm)
| softBreak
| hardBreak
deriving ToJson

private def validLabel (label : String) : Bool :=
  match label.toList with
  | [] => false
  | first :: rest =>
      first.isAlpha && rest.all fun c => c.isAlphanum || c == '-' || c == '_'

private def appendText (out : Array Inline) (text : String) : Array Inline :=
  if text.isEmpty then out
  else
    match out.back? with
    | some (.text previous) => out.pop.push (.text (previous ++ text))
    | _ => out.push (.text text)

private def findFrom (text needle : String) (start : Nat) : Option Nat :=
  let tail := text.drop start |>.toString
  match tail.splitOn needle with
  | before :: _ :: _ => some (start + before.length)
  | _ => none

def parseElabOptions (source : String) : Except String ElabOptions := do
  let mut result : ElabOptions := {}
  for raw in source.splitOn "," do
    let item := raw.trimAscii.toString
    if item.isEmpty then continue
    let parts := item.splitOn ":="
    let #[key, value] := parts.toArray
      | throw "invalid @elab option; expected 'name := \"value\"'"
    let value := value.trimAscii.toString
    unless value.length >= 2 && value.startsWith "\"" && value.endsWith "\"" do
      throw "invalid @elab option value; expected a string literal"
    let value := value.drop 1 |>.dropEnd 1 |>.toString
    match key.trimAscii.toString with
    | "template" =>
        unless result.template.isNone do throw "duplicate @elab option 'template'"
        result := { result with template := some value }
    | "expected" =>
        unless result.expected.isNone do throw "duplicate @elab option 'expected'"
        result := { result with expected := some value }
    | _ => throw s!"unknown @elab option '{key.trimAscii}'"
  return result

private partial def scanBracedLoop (rest : List Char) (body : List Char) (depth : Nat)
    (mode : Nat) (escaped : Bool) : Except String (String × List Char) :=
  match rest with
  | [] => throw "unclosed @elab expression"
  | c :: tail =>
      if mode == 1 then
        if escaped then scanBracedLoop tail (body ++ [c]) depth mode false
        else if c == '\\' then scanBracedLoop tail (body ++ [c]) depth mode true
        else if c == '"' then scanBracedLoop tail (body ++ [c]) depth 0 false
        else scanBracedLoop tail (body ++ [c]) depth mode false
      else if mode == 2 then
        if escaped then scanBracedLoop tail (body ++ [c]) depth mode false
        else if c == '\\' then scanBracedLoop tail (body ++ [c]) depth mode true
        else if c == '\'' then scanBracedLoop tail (body ++ [c]) depth 0 false
        else scanBracedLoop tail (body ++ [c]) depth mode false
      else if mode == 3 then
        if c == '\n' then scanBracedLoop tail (body ++ [c]) depth 0 false
        else scanBracedLoop tail (body ++ [c]) depth mode false
      else if mode == 4 then
        if c == '-' && tail.head? == some '/' then
          scanBracedLoop tail.tail! (body ++ [c, '/']) depth 0 false
        else scanBracedLoop tail (body ++ [c]) depth mode false
      else if c == '"' then scanBracedLoop tail (body ++ [c]) depth 1 false
      else if c == '\'' then scanBracedLoop tail (body ++ [c]) depth 2 false
      else if c == '-' && tail.head? == some '-' then
        scanBracedLoop tail.tail! (body ++ [c, '-']) depth 3 false
      else if c == '/' && tail.head? == some '-' then
        scanBracedLoop tail.tail! (body ++ [c, '-']) depth 4 false
      else if c == '{' then scanBracedLoop tail (body ++ [c]) (depth + 1) 0 false
      else if c == '}' then
        if depth == 1 then return (String.ofList body, tail)
        else scanBracedLoop tail (body ++ [c]) (depth - 1) 0 false
      else scanBracedLoop tail (body ++ [c]) depth 0 false

private def scanBraced (chars : List Char) : Except String (String × List Char) :=
  scanBracedLoop chars [] 1 0 false

private partial def takeElabOptions (rest : List Char) (out : List Char) (depth : Nat) :
    Except String (String × List Char) :=
  match rest with
  | [] => throw "unclosed @elab options"
  | c :: tail =>
      if c == '(' then takeElabOptions tail (out ++ [c]) (depth + 1)
      else if c == ')' then
        if depth == 1 then return (String.ofList out, tail)
        else takeElabOptions tail (out ++ [c]) (depth - 1)
      else takeElabOptions tail (out ++ [c]) depth

private def parseElabAt (text : String) : Except String (ElabTerm × String) := do
  let chars := text.toList
  let (afterName, options) ←
    if chars.head? == some '(' then
      do
        let (raw, rest) ← takeElabOptions (chars.drop 1) [] 1
        let options ← parseElabOptions raw
        pure (rest, options)
    else pure (chars, {})
  unless afterName.head? == some '{' do throw "@elab expects '{...}'"
  let (source, rest) ← scanBraced afterName.tail!
  return ({ options, source }, String.ofList rest)

private partial def parseInlineCore (text : String)
                                    : Except String (Array Inline) := do
  let rec loop  (rest : String)
                (out : Array Inline)
                : Except String (Array Inline) := do
    if rest.isEmpty then return out
    if rest.startsWith "\\" then
      let escaped := rest.drop 1 |>.toString
      if escaped.isEmpty then throw "dangling ProofText escape"
      return ← loop (escaped.drop 1 |>.toString) (appendText out (escaped.take 1 |>.toString))
    let parseDelimited (opener closer : String) (ctor : Array Inline → Inline) :
        Except String (Array Inline) := do
      let bodyStart := opener.length
      let some closeAt := findFrom rest closer bodyStart
        | throw s!"unclosed ProofText delimiter '{opener}'"
      let body := rest.drop bodyStart |>.take (closeAt - bodyStart) |>.toString
      let parsed ← parseInlineCore body
      loop (rest.drop (closeAt + closer.length) |>.toString) (out.push (ctor parsed))
    if rest.startsWith "@elab" then
      let tail := rest.drop 5 |>.toString
      let (term, remaining) ← parseElabAt tail
      loop remaining (out.push (.elab term))
    else if rest.startsWith "*_" then
      parseDelimited "*_" "_*" Inline.strongEmphasis
    else if rest.startsWith "~~" then
      parseDelimited "~~" "~~" Inline.strike
    else if rest.startsWith "__" then
      parseDelimited "__" "__" Inline.underline
    else if rest.startsWith "==" then
      parseDelimited "==" "==" Inline.highlight
    else if rest.startsWith "*" then
      parseDelimited "*" "*" Inline.strong
    else if rest.startsWith "_" then
      parseDelimited "_" "_" Inline.emphasis
    else if rest.startsWith "^" then
      parseDelimited "^" "^" Inline.superscript
    else if rest.startsWith "~" then
      parseDelimited "~" "~" Inline.subscript
    else if rest.startsWith "`" then
      let some closeAt := findFrom rest "`" 1
        | throw "unclosed inline code"
      let code := rest.drop 1 |>.take (closeAt - 1) |>.toString
      loop (rest.drop (closeAt + 1) |>.toString) (out.push (.code code))
    else if rest.startsWith "$" then
      let some closeAt := findFrom rest "$" 1
        | throw "unclosed inline math"
      let latex := rest.drop 1 |>.take (closeAt - 1) |>.toString
      loop (rest.drop (closeAt + 1) |>.toString) (out.push (.math latex))
    else if rest.startsWith "[" then
      let some labelEnd := findFrom rest "](" 1
        | return ← loop (rest.drop 1 |>.toString) (appendText out "[")
      let some urlEnd := findFrom rest ")" (labelEnd + 2)
        | throw "unclosed ProofText link"
      let labelText := rest.drop 1 |>.take (labelEnd - 1) |>.toString
      let url := rest.drop (labelEnd + 2) |>.take (urlEnd - labelEnd - 2) |>.toString
      let label ← parseInlineCore labelText
      loop (rest.drop (urlEnd + 1) |>.toString) (out.push (.link label url))
    else if rest.startsWith "@<" then
      let some closeAt := findFrom rest ">" 2
        | throw "unclosed heading reference"
      let label := rest.drop 2 |>.take (closeAt - 2) |>.toString
      unless validLabel label do throw s!"invalid heading label '{label}'"
      loop (rest.drop (closeAt + 1) |>.toString) (out.push (.reference .heading label))
    else if rest.startsWith "@thm:" || rest.startsWith "@def:" || rest.startsWith "@fig:" then
      let (marker, kind) : String × ReferenceKind :=
        if rest.startsWith "@thm:" then ("@thm:", ReferenceKind.theorem)
        else if rest.startsWith "@def:" then ("@def:", ReferenceKind.definition)
        else ("@fig:", ReferenceKind.figure)
      let tail := rest.drop marker.length |>.toString
      let label := String.ofList <| tail.toList.takeWhile fun c =>
        c.isAlphanum || c == '_' ||
          ((kind == .theorem || kind == .definition) && c == '.') ||
          (kind == .figure && c == '-')
      let label := if kind == .theorem || kind == .definition then
        String.ofList ((label.toList.reverse.dropWhile (· == '.')).reverse)
      else label
      unless (if kind == .theorem then
        !label.isEmpty && label.toList.all (fun c => c.isAlphanum || c == '_' || c == '.') &&
          (label.splitOn ".").all (!·.isEmpty)
      else if kind == .definition then
        !label.isEmpty && label.toList.all (fun c => c.isAlphanum || c == '_' || c == '.') &&
          (label.splitOn ".").all (!·.isEmpty)
      else validLabel label) do
        throw s!"invalid reference after '{marker}'"
      loop (tail.drop label.length |>.toString) (out.push (.reference kind label))
    else
      loop (rest.drop 1 |>.toString) (appendText out (rest.take 1 |>.toString))
  loop text #[]

def parseInline (text : String) : Except String (Array Inline) :=
  parseInlineCore text

end ProofScript.ProofText
