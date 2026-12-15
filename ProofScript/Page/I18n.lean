/-
    ProofScript.Page.I18n
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import ProofScript.Core.Language
import ProofScript.Core.Codec
import ProofScript.Page.Core

open Lean Elab Command

namespace ProofScript

def allPageComponents (env : Environment) : Array Component := Id.run do
  let mut result := #[]
  for modName in env.header.moduleNames do
    result := result ++ moduleExtensionEntries pageComponentExt env modName
  result := result ++ moduleExtensionEntries pageComponentExt env env.mainModule
  return result

def allStageComponents (env : Environment) : Array Component := Id.run do
  let mut result := #[]
  for modName in env.header.moduleNames do
    result := result ++ moduleExtensionEntries stageComponentExt env modName
  result := result ++ moduleExtensionEntries stageComponentExt env env.mainModule
  return result

/-- Shared `add_i18n` path for page components. Each `lang => ...` entry reruns the component's build
    with the left data recorded by `#page`/`#stage` and the entry's right-half syntax, committing a
    complete translated component. A language already used by the source component or by another
    translation of the same label is an error. -/
def commitI18nComponents {α : Type} [FromJson α] (kind : String) (labelStx : TSyntax `ident)
    (items : Array Syntax)
    (run : PageComponentScope → α → Syntax → CommandElabM Unit) : CommandElabM Unit := whenPageBuild do
  let label := labelStx.getId.eraseMacroScopes
  let labelStr := label.toString (escape := false)
  let env ← getEnv
  let some target := (allPageComponents env ++ allStageComponents env).find? (·.label == some label)
    | throwErrorAt labelStx s!"unknown i18n label '{labelStr}'"
  unless target.kind == kind do
    throwErrorAt labelStx s!"i18n label '{labelStr}' belongs to a {target.kind} component, not {kind}"
  let some stored := (allPageLefts env).find? (·.label == label)
    | throwErrorAt labelStx s!"i18n label '{labelStr}' has no recorded page data"
  let left ← match fromJson? (α := α) stored.left with
    | .ok left => pure left
    | .error error => throwErrorAt labelStx s!"invalid recorded page data for '{labelStr}': {error}"
  for item in items do
    let langStx : TSyntax `term := ⟨item.getArg 0⟩
    let bodyStx := item.getArg 2
    liftCoreM <| InfoCodec.annotate (α := Language) langStx
    let lang ← liftCoreM <| InfoCodec.decode (α := Language) langStx
    if lang == target.lang then
      throwErrorAt langStx s!"language '{lang.code}' is already the source language of '{labelStr}'"
    if (allI18nComponents (← getEnv)).any (fun component => component.label == some label && component.lang == lang) then
      throwErrorAt langStx s!"duplicate i18n language '{lang.code}' for label '{labelStr}'"
    withRef bodyStx <| run { kind, label := some label, lang, translation := true } left bodyStx

open scoped InfoJson in
/-- Build the `.ProofScript/i18n/<module>.json` document. Each label has one entry whose translations
    are keyed by language; every translation is a complete value that replaces the page's value. -/
def moduleI18nDocument (owner : Name) (translations : Array Component) : Json := Id.run do
  let mut entries : Array (String × String × Array (String × Json)) := #[]
  for translation in translations do
    if let some label := translation.label then
      let labelText := label.toString (escape := false)
      let payload := json% { source: $(translation.source), value: $(translation.value) }
      if let some idx := entries.findIdx? (fun (kind, text, _) =>
          kind == translation.kind && text == labelText) then
        let (kind, text, previous) := entries[idx]!
        entries := entries.set! idx (kind, text, previous.push (translation.lang.code, payload))
      else
        entries := entries.push (translation.kind, labelText, #[(translation.lang.code, payload)])
  let sorted := entries.qsort fun a b => a.2.1 < b.2.1 || (a.2.1 == b.2.1 && a.1 < b.1)
  let serializedEntries := sorted.map fun (kind, label, entryTranslations) =>
    json% {
      kind: $kind,
      label: $label,
      translations: $(Json.mkObj entryTranslations.toList)
    }
  return json% {
    module: $owner,
    entries: $serializedEntries
  }

end ProofScript
