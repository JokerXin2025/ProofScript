/-
    ProofScript.Page.I18n
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import ProofScript.Core.Language
import ProofScript.Core.Codec
import ProofScript.Page.Component.Core
import ProofScript.Extensions.ProofText.Inline

open Lean Elab Command
open Lean.Parser

namespace ProofScript

inductive I18nComponentKind where
| text
| title
deriving BEq, Hashable, Repr, Inhabited

instance : ToString I18nComponentKind where
  toString
  | .text => "text"
  | .title => "title"

instance : ToJson I18nComponentKind where
  toJson kind := toJson (toString kind)

structure I18nTargetEntry where
  kind : I18nComponentKind
  label : Name
  module : Name
  defaultLang : Language
deriving Inhabited, BEq

structure I18nTranslation where
  lang : Language
  payload : Json
deriving Inhabited

structure I18nEntry where
  kind : I18nComponentKind
  label : Name
  translations : Array I18nTranslation
deriving Inhabited

initialize i18nTargetExt : SimplePersistentEnvExtension I18nTargetEntry Unit ←
  registerSimplePersistentEnvExtension {
    name := `ProofScript.i18nTargets
    addEntryFn := fun _ _ => ()
    addImportedFn := fun _ => () }

initialize i18nEntryExt : SimplePersistentEnvExtension I18nEntry Unit ←
  registerSimplePersistentEnvExtension {
    name := `ProofScript.i18nEntries
    addEntryFn := fun _ _ => ()
    addImportedFn := fun _ => () }

def moduleI18nTargets (env : Environment) (owner : Name) : Array I18nTargetEntry :=
  moduleExtensionEntries i18nTargetExt env owner

def allI18nTargets (env : Environment) : Array I18nTargetEntry := Id.run do
  let mut result := #[]
  for modName in env.header.moduleNames do
    result := result ++ moduleExtensionEntries i18nTargetExt env modName
  result := result ++ moduleExtensionEntries i18nTargetExt env env.mainModule
  return result

def moduleI18nEntries (env : Environment) (owner : Name) : Array I18nEntry :=
  moduleExtensionEntries i18nEntryExt env owner

def allI18nEntries (env : Environment) : Array I18nEntry := Id.run do
  let mut result := #[]
  for modName in env.header.moduleNames do
    result := result ++ moduleExtensionEntries i18nEntryExt env modName
  result := result ++ moduleExtensionEntries i18nEntryExt env env.mainModule
  return result

structure I18nMeta where
  label : Option Name := none
  lang : Language := .en
deriving Inhabited

syntax i18nMetaEntry := ident " := " term
syntax i18nMeta := "(" sepBy1(i18nMetaEntry, ", ") ")"

/-- Record editor annotations for `(label := ..., lang := ...)` metadata. -/
def annotateI18nMeta (stx : Syntax) : CommandElabM Unit := do
  for entry in stx[1].getSepArgs do
    match entry with
    | `(i18nMetaEntry| $key:ident := $val:term) =>
        match key.getId.eraseMacroScopes with
        | `lang => liftCoreM <| InfoCodec.annotate (α := Language) val
        | _ => pure ()
    | _ => pure ()

/-- Parse optional `(label := ..., lang := ...)` metadata for ProofText and Title components. -/
def parseI18nMeta (stx : Syntax) (kindName : String := "component") : CommandElabM I18nMeta := do
  let mut label : Option Name := none
  let mut lang : Option Language := none
  for entry in stx[1].getSepArgs do
    match entry with
    | `(i18nMetaEntry| $key:ident := $val:term) =>
        match key.getId.eraseMacroScopes.toString with
        | "label" =>
            if label.isSome then
              throwErrorAt key s!"duplicate {kindName} metadata field 'label'"
            let `(term| $id:ident) := val
              | throwErrorAt val s!"{kindName} label must be an identifier"
            let name := id.getId.eraseMacroScopes
            let labelStr := name.toString (escape := false)
            unless validComponentLabel labelStr do
              throwErrorAt val s!"{kindName} label must match [A-Za-z][A-Za-z0-9_-]*"
            label := some name
        | "lang" =>
            if lang.isSome then
              throwErrorAt key s!"duplicate {kindName} metadata field 'lang'"
            let decoded ← liftCoreM <| InfoCodec.decode (α := Language) val
            lang := some decoded
        | other =>
            throwErrorAt key s!"unknown {kindName} metadata field '{other}'"
    | _ => throwErrorAt entry s!"invalid {kindName} metadata"
  return { label, lang := lang.getD .en }

def parseI18nMetaOpt (stx? : Option (TSyntax ``i18nMeta)) (kindName : String := "component") :
    CommandElabM I18nMeta := do
  match stx? with
  | none => return {}
  | some stx => parseI18nMeta stx.raw kindName

/-- Commit a page component together with its optional global i18n target registration. -/
def addI18nPageComponent (stx : Syntax) (kind : String) (i18nKind : I18nComponentKind)
    (metaData : I18nMeta) (value : Json)
    (labels : Array (ReferenceKind × String) := #[])
    (requests : InfoRequests := {}) : CommandElabM Unit := whenPageBuild do
  let env ← getEnv
  -- Validate local labels and component addition first so diagnostic messages
  -- on same-module duplicate labels remain consistent.
  let updated ← match addComponent env { kind, value } requests labels with
    | .ok updated => pure updated
    | .error message => throwErrorAt stx message
  if let some label := metaData.label then
    if let some existing := (allI18nTargets env).find? (·.label == label) then
      throwErrorAt stx s!"duplicate i18n label '{label.toString (escape := false)}' (already defined in {existing.module})"
    let target : I18nTargetEntry := {
      kind := i18nKind
      label
      module := env.mainModule
      defaultLang := metaData.lang
    }
    setEnv (i18nTargetExt.addEntry updated target)
  else
    setEnv updated

declare_syntax_cat i18nProofTextEntry
syntax term " => " ProofText.proofTextBody : i18nProofTextEntry
syntax i18nProofTextEntries := "[" sepByIndentSemicolon(i18nProofTextEntry) "]"

syntax (name := addI18nTextCmd) "add_i18n " &"text" ident i18nProofTextEntries : command
syntax (name := addI18nTitleCmd) "add_i18n " &"title" ident i18nProofTextEntries : command

/-- Extract `(langStx, bodyStx)` pairs from `[ lang => {...} ; ... ]`. -/
def unpackI18nProofTextEntries (entries : TSyntax ``i18nProofTextEntries) :
    CommandElabM (Array (TSyntax `term × Syntax)) := do
  let items := entries.raw[1].getSepArgs
  items.mapM fun item => do
    let args := item.getArgs
    let some langStx := args[0]? | throwErrorAt item "expected `<lang> => \{...}` entry"
    let some bodyStx := args[2]? | throwErrorAt item "expected `<lang> => \{...}` entry"
    return (⟨langStx⟩, bodyStx)

/-- Annotate language terms in `add_i18n` for editor hover support. -/
def annotateI18nProofTextEntries (entries : TSyntax ``i18nProofTextEntries) :
    CommandElabM Unit := do
  for item in entries.raw[1].getSepArgs do
    if let some langStx := item.getArgs[0]? then
      liftCoreM <| InfoCodec.annotate (α := Language) ⟨langStx⟩

/-- Validate the target label and record translated payloads in `i18nEntryExt`. -/
def commitI18nTranslations (expectedKind : I18nComponentKind) (labelStx : TSyntax `ident)
    (rawItems : Array (TSyntax `term × Syntax))
    (elaboratePayload : Language → Syntax → CommandElabM Json) : CommandElabM Unit := whenPageBuild do
  let env ← getEnv
  let label := labelStx.getId.eraseMacroScopes
  let labelStr := label.toString (escape := false)
  let some target := (allI18nTargets env).find? (·.label == label)
    | throwErrorAt labelStx s!"unknown i18n label '{labelStr}'"
  unless target.kind == expectedKind do
    throwErrorAt labelStx s!"i18n label '{labelStr}' belongs to a {target.kind} component, not {expectedKind}"
  let existingLangs := (allI18nEntries env).foldl (init := (#[] : Array String)) fun acc entry =>
    if entry.label == label then
      entry.translations.foldl (fun acc t => acc.push t.lang.code) acc
    else acc
  let mut seenLangs := existingLangs
  let mut translations : Array I18nTranslation := #[]
  for (langStx, bodyStx) in rawItems do
    let lang ← liftCoreM <| InfoCodec.decode (α := Language) langStx
    if seenLangs.contains lang.code then
      throwErrorAt langStx s!"duplicate i18n language '{lang.code}' for label '{labelStr}'"
    seenLangs := seenLangs.push lang.code
    let payload ← elaboratePayload lang bodyStx
    translations := translations.push { lang, payload }
  let entry : I18nEntry := {
    kind := expectedKind
    label
    translations
  }
  setEnv (i18nEntryExt.addEntry (← getEnv) entry)

@[command_elab addI18nTitleCmd]
def elabAddI18nTitle : CommandElab := fun stx => do
  let `(command| add_i18n title $label:ident $entries:i18nProofTextEntries) := stx
    | throwUnsupportedSyntax
  annotateI18nProofTextEntries entries
  let items ← unpackI18nProofTextEntries entries
  commitI18nTranslations .title label items fun lang bodyStx => do
    let (raw, content) ← ProofText.parseInlineSyntax bodyStx
    return json% {
      source: $raw,
      lang: $lang,
      content: $content
    }

open scoped InfoJson in
/-- Build the `.ProofScript/i18n/<module>.json` document for an `i18n.lean` module. -/
def moduleI18nDocument (env : Environment) (owner : Name) : Option Json := Id.run do
  let entries := moduleI18nEntries env owner
  if entries.isEmpty && owner.getString! != "i18n" then
    return none
  let targets := allI18nTargets env
  let mut languages : Array String := #[]
  for target in targets do
    let code := target.defaultLang.code
    unless languages.contains code do
      languages := languages.push code
  let mut merged : Array (I18nComponentKind × Name × Array Json) := #[]
  for entry in entries do
    for t in entry.translations do
      let code := t.lang.code
      unless languages.contains code do
        languages := languages.push code
    let ts := entry.translations.map (·.payload)
    if let some idx := merged.findIdx? (fun (k, l, _) => k == entry.kind && l == entry.label) then
      let (k, l, prev) := merged[idx]!
      merged := merged.set! idx (k, l, prev ++ ts)
    else
      merged := merged.push (entry.kind, entry.label, ts)
  let serializedEntries := merged.map fun (kind, label, translations) =>
    json% {
      kind: $kind,
      label: $(label.toString (escape := false)),
      translations: $translations
    }
  return some <| json% {
    module: $owner,
    languages: $languages,
    entries: $serializedEntries
  }

end ProofScript
