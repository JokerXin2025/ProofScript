import ProofScript.Page.Component.Core
import ProofScript.Page.I18n
import ProofScript.Extensions.ProofText.Inline

open Lean Elab Command
open ProofScript


private syntax titleSub := &"sub"

structure TitleComponent where
  content : I18n (Array ProofText.Inline)
  level : Nat
  label : Option Name := none
  lang : Language := .en
  source : String

instance : ToJson TitleComponent where
  toJson component :=
    Json.mkObj [
      ("source", toJson component.source),
      ("level", toJson component.level),
      ("label", toJson (component.label.map (·.toString (escape := false)))),
      ("lang", toJson component.lang),
      ("content", toJson (component.content component.lang))
    ]

private def addTitleComponent (level : Nat) (body : TSyntax ``ProofText.proofTextBody)
    (meta? : Option (TSyntax ``i18nMeta)) : CommandElabM Unit := do
  let metaData ← parseI18nMetaOpt meta? "title"
  let (raw, content) ← ProofText.parseInlineSyntax body.raw
  let value : TitleComponent := {
    content := fun _ => content
    level
    label := metaData.label
    lang := metaData.lang
    source := raw
  }
  let labels := match metaData.label with
    | some label => #[("heading", label.toString (escape := false))]
    | none => #[]
  addI18nPageComponent (← getRef) "title" .title metaData (toJson value) labels

/-- A page title with optional reference label and ProofText inline formatting. -/
page_component "title" meta?:(i18nMeta)? body:ProofText.proofTextBody => do
  if let some metaStx := meta? then
    annotateI18nMeta metaStx.raw
  when_page_build
    addTitleComponent 1 body meta?

/-- Each `sub` before `title` increases the title level by one, without a depth limit. -/
page_component "sub" subs:titleSub* &"title" meta?:(i18nMeta)? body:ProofText.proofTextBody => do
  if let some metaStx := meta? then
    annotateI18nMeta metaStx.raw
  when_page_build
    addTitleComponent (subs.size + 2) body meta?
