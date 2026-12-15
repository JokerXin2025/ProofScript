import ProofScript.Page.I18n
import Std.Data.HashMap

open Lean

namespace ProofScript

/-- A label or translation claimed more than once inside one library. -/
structure LabelWarning where
  scope : String
  label : String
  kinds : Array String := #[]
  languages : Array String := #[]
  modules : Array String
deriving ToJson

def LabelWarning.message (warning : LabelWarning) : String :=
  let modules := ", ".intercalate warning.modules.toList
  if warning.scope == "translation" then
    let languages := ", ".intercalate warning.languages.toList
    s!"duplicate translation for label '{warning.label}' (language {languages}) in {modules}"
  else
    let kinds := ", ".intercalate warning.kinds.toList
    s!"duplicate label '{warning.label}' ({kinds}) in {modules}"

private def groupDuplicates {α β : Type} [BEq α] [Hashable α] (items : Array (α × β)) :
    Array (α × Array β) := Id.run do
  let mut groups : Std.HashMap α (Array β) := {}
  for (key, value) in items do
    groups := groups.insert key ((groups.getD key #[]).push value)
  return groups.toArray.filter (fun entry => entry.2.size > 1)

private def sortedUnique (values : Array String) : Array String :=
  values.toList.eraseDups.toArray.qsort (· < ·)

/-- Labels of every page and stage component share one namespace across the library, because
    references and translations are keyed by label alone. Translations must also be unique
    per label and language across the library's modules. -/
def labelWarnings (env : Environment) (modules : Array Name) : Array LabelWarning :=
  let labelItems : Array (String × (String × Name)) :=
    modules.foldl (init := #[]) fun acc owner =>
      (modulePageComponents env owner ++ moduleStageComponents env owner).foldl (init := acc) fun acc component =>
        if let some label := component.label then
          acc.push (label.toString (escape := false), (component.kind, owner))
        else acc
  let translationItems : Array ((String × String) × Name) :=
    modules.foldl (init := #[]) fun acc owner =>
      (moduleI18nComponents env owner).foldl (init := acc) fun acc component =>
        if let some label := component.label then
          acc.push ((label.toString (escape := false), component.lang.code), owner)
        else acc
  let labels := (groupDuplicates labelItems).map fun (label, targets) =>
    ({ scope := "label", label, kinds := sortedUnique (targets.map (·.1)),
       modules := sortedUnique (targets.map (·.2.toString)) } : LabelWarning)
  let translations := (groupDuplicates translationItems).map fun ((label, lang), owners) =>
    ({ scope := "translation", label, languages := #[lang],
       modules := sortedUnique (owners.map (·.toString)) } : LabelWarning)
  (labels ++ translations).qsort (fun a b => (toJson a).compress < (toJson b).compress)

end ProofScript
