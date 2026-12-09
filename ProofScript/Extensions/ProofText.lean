/-
ProofText block AST, TeX-style block/paragraph parser, and `#page text` component.

Portions of the custom DSL parser and source-position handling are adapted from
or inspired by Verso (`Verso.Parser` / `Verso.SyntaxUtils`):
Copyright (c) 2023-2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/
import ProofScript.Page.Component.Core
import ProofScript.Page.I18n
import ProofScript.Extensions.ProofText.Inline
import ProofScript.Core.EncodingM
import ProofScript.Script.Expression

namespace ProofScript.ProofText

open Lean
open Lean.Elab Command
open Lean.Elab.Tactic
open ProofScript

mutual

  inductive Block where
  | paragraph (content : Array Inline)
  | code (language : Option String) (source : String)
  | orderedList (start : Nat) (items : Array ListItem)
  | unorderedList (items : Array ListItem)
  | quote (content : Array Block)
  | elab (term : ProofScript.ProofText.ElabTerm)
  deriving ToJson

  structure ListItem where
    ordinal : Option Nat := none
    content : Array Block
  deriving ToJson

end

private def stripIndent (source : String) : String :=
  let lines := source.splitOn "\n"
  let lines := if lines.head?.any (·.trimAscii.isEmpty) then lines.drop 1 else lines
  let lines := if lines.getLast?.any (·.trimAscii.isEmpty) then lines.dropLast else lines
  let indents := lines.filterMap fun line =>
    if line.trimAscii.isEmpty then none
    else some <| line.toList.takeWhile (· == ' ') |>.length
  let indent := indents.foldl Nat.min (indents.head?.getD 0)
  String.intercalate "\n" <| lines.map fun line => String.ofList (line.toList.drop indent)

private inductive ListKind where
| ordered
| unordered
deriving BEq

private def listItemCommandAt? (c : Cursor) : Option (ListKind × Option Nat × String × Cursor) :=
  if c.curr? != some '\\' then none
  else
    let after := c.next
    match after.curr? with
    | some '-' => some (.unordered, none, "\\-", after.next)
    | some '+' => some (.ordered, none, "\\+", after.next)
    | some ch =>
        if ch.isDigit then
          let (digits, afterDigits) := takeWhileCursor after Char.isDigit
          match digits.toNat? with
          | some n => some (.ordered, some n, s!"\\{digits}", afterDigits)
          | none => none
        else none
    | none => none

private def isQuoteCommandAt? (c : Cursor) : Option Cursor :=
  if c.curr? == some '\\' && c.next.curr? == some '"' then
    some c.next.next
  else none

private def isCodeBlockCommandAt? (c : Cursor) : Option Cursor :=
  if c.curr? == some '\\' && c.next.curr? == some '[' then
    some c.next.next
  else none

private def isElabCommandAt? (c : Cursor) : Option Cursor :=
  if c.curr? != some '\\' then none
  else
    let after := c.next
    match after.curr? with
    | some ch =>
        if ch.isAlpha then
          let (name, afterName) := takeWhileCursor after Char.isAlpha
          if name == "elab" then some afterName else none
        else none
    | none => none

private partial def parseParagraphInlines (c : Cursor) (expectCloseBrace : Bool)
    (out : Array Inline) : Except ParseError (Array Inline × Cursor × Nat) := do
  let (out', afterItem) ← parseOneInlineItem c out
  let (cNext, sep) := consumeWhitespace afterItem
  if cNext.atEnd || (expectCloseBrace && cNext.curr? == some '}') then
    return (out', cNext, sep)
  if sep >= 2 then
    return (out', cNext, sep)
  if sep == 1 then
    if (isPureBlockCommandAt cNext).isSome then
      return (out', cNext, sep)
    else
      parseParagraphInlines cNext expectCloseBrace (appendText out' " ")
  else
    if let some (blkCmd, afterBlk) := isPureBlockCommandAt cNext then
      failAt cNext.pos afterBlk.pos s!"block command '{blkCmd}' must be on a new line"
    else
      parseParagraphInlines cNext expectCloseBrace out'

partial def parseBlocksInContext (c : Cursor) (expectCloseBrace : Bool)
    (openPos : String.Pos.Raw) (unclosedMsg : String) :
    Except ParseError (Array Block × Cursor) := do
  let (c0, _) := consumeWhitespace c
  if c0.atEnd then
    if expectCloseBrace then failAt openPos c0.pos unclosedMsg
    else return (#[], c0)
  if expectCloseBrace && c0.curr? == some '}' then
    return (#[], c0.next)

  let rec collectListItems (kind : ListKind) (cAfterItem : Cursor) (items : Array ListItem) :
      Except ParseError (Array ListItem × Cursor × Nat) := do
    let (cNext, sep) := consumeWhitespace cAfterItem
    if cNext.atEnd || (expectCloseBrace && cNext.curr? == some '}') then
      return (items, cNext, sep)
    if sep == 0 then
      failHere cNext "paragraph element must start on a new line"
    if sep == 1 then
      match listItemCommandAt? cNext with
      | some (nextKind, nextOrd, nextCmdName, afterNextCmd) =>
          if nextKind == kind then
            unless afterNextCmd.curr? == some '{' do
              failAt cNext.pos afterNextCmd.pos s!"expected '\{...}' after '{nextCmdName}'"
            let (nextBlocks, afterNextItem) ←
              parseBlocksInContext afterNextCmd.next true cNext.pos
                s!"unclosed ProofText command '{nextCmdName}'"
            collectListItems kind afterNextItem
              (items.push { ordinal := nextOrd, content := nextBlocks })
          else
            return (items, cNext, sep)
      | none => return (items, cNext, sep)
    else
      return (items, cNext, sep)

  let rec loopBlocks (cur : Cursor) (isFirst : Bool) (sepNewlines : Nat) (blocks : Array Block) :
      Except ParseError (Array Block × Cursor) := do
    if cur.atEnd then
      if expectCloseBrace then failAt openPos cur.pos unclosedMsg
      else return (blocks, cur)
    if expectCloseBrace && cur.curr? == some '}' then
      return (blocks, cur.next)
    if !isFirst && sepNewlines == 0 then
      failHere cur "paragraph element must start on a new line"

    if let some (kind, ordinal, cmdName, afterCmd) := listItemCommandAt? cur then
      unless afterCmd.curr? == some '{' do
        failAt cur.pos afterCmd.pos s!"expected '\{...}' after '{cmdName}'"
      let (itemBlocks, afterItem) ←
        parseBlocksInContext afterCmd.next true cur.pos s!"unclosed ProofText command '{cmdName}'"
      let firstItem : ListItem := { ordinal, content := itemBlocks }
      let (items, cNext, nextSep) ← collectListItems kind afterItem #[firstItem]
      let listBlock := match kind with
        | .unordered => Block.unorderedList items
        | .ordered =>
            let start := items[0]?.bind (·.ordinal) |>.getD 1
            Block.orderedList start items
      loopBlocks cNext false nextSep (blocks.push listBlock)
    else if let some afterQuoteCmd := isQuoteCommandAt? cur then
      unless afterQuoteCmd.curr? == some '{' do
        failAt cur.pos afterQuoteCmd.pos "expected '{...}' after '\\\"'"
      let (quoteBlocks, afterQuote) ←
        parseBlocksInContext afterQuoteCmd.next true cur.pos "unclosed ProofText command '\\\"'"
      let (cNext, nextSep) := consumeWhitespace afterQuote
      loopBlocks cNext false nextSep (blocks.push (.quote quoteBlocks))
    else if let some afterBracket := isCodeBlockCommandAt? cur then
      let langStart := afterBracket.pos
      let rec scanLang (cLang : Cursor) : Except ParseError (String × Cursor) :=
        match cLang.curr? with
        | none | some '\n' | some '{' =>
            failAt cur.pos cLang.pos "unclosed code block language '[...]'"
        | some ']' =>
            .ok (cur.extract langStart cLang.pos, cLang.next)
        | some _ => scanLang cLang.next
      let (rawLang, afterLang) ← scanLang afterBracket
      let langTrim := rawLang.trimAscii.toString
      let language := if langTrim.isEmpty then none else some langTrim
      let (rawCode, afterCode) ←
        parseHashBracedRaw afterLang cur.pos s!"\\[{rawLang}]" "unclosed code block"
      let code := stripIndent rawCode
      let (cNext, nextSep) := consumeWhitespace afterCode
      loopBlocks cNext false nextSep (blocks.push (.code language code))
    else if let some afterElabName := isElabCommandAt? cur then
      let (term, afterElab) ← parseElabCommand afterElabName cur.pos
      let (cNext, nextSep) := consumeWhitespace afterElab
      if cNext.atEnd || (expectCloseBrace && cNext.curr? == some '}') || nextSep >= 1 then
        loopBlocks cNext false nextSep (blocks.push (.elab term))
      else
        if let some (blkCmd, afterBlk) := isPureBlockCommandAt cNext then
          failAt cNext.pos afterBlk.pos s!"block command '{blkCmd}' must be on a new line"
        else
          let (inlines, cAfterPara, paraSep) ←
            parseParagraphInlines cNext expectCloseBrace #[.elab term]
          loopBlocks cAfterPara false paraSep (blocks.push (.paragraph inlines))
    else
      let (inlines, cAfterPara, paraSep) ←
        parseParagraphInlines cur expectCloseBrace #[]
      loopBlocks cAfterPara false paraSep (blocks.push (.paragraph inlines))

  loopBlocks c0 true 0 #[]

def parseBlocksCursor (c : Cursor) : Except ParseError (Array Block) := do
  let (blocks, _) ← parseBlocksInContext c false c.pos "unclosed ProofText block"
  return blocks

def parse (rawSource : String) : Except String (Array Block) :=
  match parseBlocksCursor { input := rawSource, pos := 0, stop := rawSource.rawEndPos } with
  | .ok blocks => .ok blocks
  | .error err => .error err.message

def parseBlocksSyntax [Monad m] [MonadFileMap m] [MonadError m] (body : Syntax) :
    m (String × Array Block) := do
  let (raw, cursor) ← extractProofTextCursor body
  match parseBlocksCursor cursor with
  | .ok blocks => return (raw, blocks)
  | .error err => throwProofTextError body err

private def elaborateElabTerm (fallbackRef : Syntax) (term : ProofScript.ProofText.ElabTerm) :
    CommandElabM Expr := do
  let ref := match term.sourcePos? with
    | some (s, e) =>
        if s.byteIdx > 0 then Syntax.atom (.synthetic s e true) "" else fallbackRef
    | none => fallbackRef
  withRef ref do
    let stx ← ofExcept <| Parser.runParserCategory (← getEnv) `term term.source
    let expectedSource? := term.options.expected
    runTermElabM fun _ => do
      let expected? ← match expectedSource? with
        | none => pure none
        | some expected => do
            let expectedStx ← ofExcept <| Parser.runParserCategory (← getEnv) `term expected
            some <$> Term.elabType expectedStx
      let expr ← Term.elabTermAndSynthesize stx expected?
      let type ← Meta.inferType expr
      let holder ← Meta.mkFreshExprMVar (some type)
      let _ ← Tactic.run holder.mvarId! do
        let captured ← ProofScript.captureExpression expr
        (← getMainGoal).assign captured
        replaceMainGoal []
      instantiateMVars holder

private partial def elaborateInline (fallbackRef : Syntax) (inline : Inline) :
    CommandElabM Inline := do
  match inline with
  | .text _ | .code _ | .reference _ _ | .math _ => pure inline
  | .elab term =>
      let expr ← elaborateElabTerm fallbackRef term
      pure <| .elab { term with expr := some expr }
  | .strong content => return .strong (← content.mapM (elaborateInline fallbackRef))
  | .emphasis content => return .emphasis (← content.mapM (elaborateInline fallbackRef))
  | .strike content => return .strike (← content.mapM (elaborateInline fallbackRef))
  | .underline content => return .underline (← content.mapM (elaborateInline fallbackRef))
  | .highlight content => return .highlight (← content.mapM (elaborateInline fallbackRef))
  | .superscript content => return .superscript (← content.mapM (elaborateInline fallbackRef))
  | .subscript content => return .subscript (← content.mapM (elaborateInline fallbackRef))
  | .rm content => return .rm (← content.mapM (elaborateInline fallbackRef))
  | .sf content => return .sf (← content.mapM (elaborateInline fallbackRef))
  | .tt content => return .tt (← content.mapM (elaborateInline fallbackRef))
  | .link content url => return .link (← content.mapM (elaborateInline fallbackRef)) url

private partial def elaborateBlock (fallbackRef : Syntax) (block : Block) :
    CommandElabM Block := do
  match block with
  | .paragraph content => return .paragraph (← content.mapM (elaborateInline fallbackRef))
  | .code .. => pure block
  | .elab term =>
      let expr ← elaborateElabTerm fallbackRef term
      pure <| .elab { term with expr := some expr }
  | .orderedList start items =>
      return .orderedList start (← items.mapM fun item => do
        return { item with content := ← item.content.mapM (elaborateBlock fallbackRef) })
  | .unorderedList items =>
      return .unorderedList (← items.mapM fun item => do
        return { item with content := ← item.content.mapM (elaborateBlock fallbackRef) })
  | .quote content => return .quote (← content.mapM (elaborateBlock fallbackRef))

private def encodeElabTerm (term : ElabTerm) : EncodingM ElabTerm := do
  match term.expr with
  | none => return term
  | some expr =>
      let ref ← encodeExpr expr
      return { term with ref := some ref }

private partial def encodeInline (inline : Inline) : EncodingM Inline :=
  match inline with
  | .elab term => return .elab (← encodeElabTerm term)
  | .strong content => return .strong (← content.mapM encodeInline)
  | .emphasis content => return .emphasis (← content.mapM encodeInline)
  | .strike content => return .strike (← content.mapM encodeInline)
  | .underline content => return .underline (← content.mapM encodeInline)
  | .highlight content => return .highlight (← content.mapM encodeInline)
  | .superscript content => return .superscript (← content.mapM encodeInline)
  | .subscript content => return .subscript (← content.mapM encodeInline)
  | .rm content => return .rm (← content.mapM encodeInline)
  | .sf content => return .sf (← content.mapM encodeInline)
  | .tt content => return .tt (← content.mapM encodeInline)
  | .link content url => return .link (← content.mapM encodeInline) url
  | _ => return inline

private partial def encodeBlock (block : Block) : EncodingM Block :=
  match block with
  | .paragraph content =>
      return .paragraph (← content.mapM encodeInline)
  | .elab term => return .elab (← encodeElabTerm term)
  | .orderedList start items =>
      return .orderedList start (← items.mapM fun item => do
        return { item with content := ← item.content.mapM encodeBlock })
  | .unorderedList items =>
      return .unorderedList (← items.mapM fun item => do
        return { item with content := ← item.content.mapM encodeBlock })
  | .quote content => return .quote (← content.mapM encodeBlock)
  | _ => return block

structure TextComponent where
  blocks : I18n (Array Block)
  label : Option Name := none
  lang : Language := .en
  source : String

instance : ToJson TextComponent where
  toJson component :=
    withEncodedExprs do
      let blocks ← (component.blocks component.lang).mapM encodeBlock
      return [
        ("source", toJson component.source),
        ("lang", toJson component.lang),
        ("label", toJson (component.label.map (·.toString (escape := false)))),
        ("blocks", toJson blocks)
      ]

page_component "text" meta?:(i18nMeta)? body:proofTextBody => do
  if let some metaStx := meta? then
    annotateI18nMeta metaStx.raw
  when_page_build do
    let metaData ← parseI18nMetaOpt meta? "text"
    let (raw, blocks) ← parseBlocksSyntax body.raw
    let blocks ← blocks.mapM (elaborateBlock body.raw)
    let component : TextComponent := {
      blocks := fun _ => blocks
      label := metaData.label
      lang := metaData.lang
      source := raw
    }
    let labels := match metaData.label with
      | some label => #[("text", label.toString (escape := false))]
      | none => #[]
    addI18nPageComponent body.raw "text" .text metaData (toJson component) labels

@[command_elab addI18nTextCmd]
def elabAddI18nText : CommandElab := fun stx => do
  let `(command| add_i18n text $label:ident $entries:i18nProofTextEntries) := stx
    | throwUnsupportedSyntax
  annotateI18nProofTextEntries entries
  let items ← unpackI18nProofTextEntries entries
  commitI18nTranslations .text label items fun lang bodyStx => do
    let (raw, blocks) ← parseBlocksSyntax bodyStx
    let blocks ← blocks.mapM (elaborateBlock bodyStx)
    return withEncodedExprs do
      let blocks ← blocks.mapM encodeBlock
      return [
        ("source", toJson raw),
        ("lang", toJson lang),
        ("blocks", toJson blocks)
      ]

end ProofScript.ProofText
