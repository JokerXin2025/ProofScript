import ProofScript.Page.Core
import ProofScript.Page.I18n
import ProofScript.Core.ProofText

open Lean Elab Command
open ProofScript


private syntax titleSub := &"sub"

structure TitleLeft where
  level : Nat
deriving ToJson, FromJson

structure TitleComponent where
  level : Nat
  content : Array ProofText.Inline
deriving ToJson

/-- A page title with an optional label and ProofText inline formatting.
    Each `sub` before `title` increases the title level by one, without a depth limit. -/
page_component "title" subs:titleSub* &"title" : body:ProofText.proofTextBody
  left TitleLeft := do
    return { level := subs.size + 1 }
  build := do
    let (_, content) ← ProofText.parseInlineSyntax body.raw
    when_page_build
      commitPageComponent (toJson ({ level := left.level, content } : TitleComponent)) (keepSource := false)
