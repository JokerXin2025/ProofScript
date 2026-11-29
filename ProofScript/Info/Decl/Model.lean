import ProofScript.Info.ExtraFields
import ProofScript.Core.Codec
import ProofScript.Core.Language
import ProofScript.Info.Template
import ProofScript.Info.ObjectCodec

open Lean
open Lean.Parser


namespace ProofScript

inductive DeclKind where
| «concept»
| «theorem»
| «operator»
| «relation»
| «alias»
| «wrapper»
deriving BEq, ToJson, InfoCodec

structure DefinitionTemplate where
  label : String
  lang : OptionalInput Language := {}
  content : TemplateContent
deriving Inhabited, BEq, ToJson, InfoCodec

/-! The declaration configuration lists use dedicated syntax.  Keeping the
    containers distinct from ordinary Lean arrays/lists lets their codecs
    accept the compact, line-oriented forms without changing global list
    parsing. -/
declare_syntax_cat internationalNameEntry
syntax ident " => " str : internationalNameEntry
syntax (name := internationalNames) "[" sepByIndentSemicolon(internationalNameEntry) "]" : term

declare_syntax_cat internationalNameLanguage
syntax ident : internationalNameLanguage
syntax (name := internationalNameLanguages) "[" sepByIndentSemicolon(internationalNameLanguage) "]" : term

declare_syntax_cat definitionTemplateEntry
syntax str " => " term : definitionTemplateEntry
syntax str " | " ident " => " term : definitionTemplateEntry
syntax (name := definitionTemplates) "[" sepByIndentSemicolon(definitionTemplateEntry) "]" : term

declare_syntax_cat definitionTemplateRemovalEntry
syntax str : definitionTemplateRemovalEntry
syntax str " | " ident : definitionTemplateRemovalEntry
syntax (name := definitionTemplateRemovals) "[" sepByIndentSemicolon(definitionTemplateRemovalEntry) "]" : term

/-- Language constructor metadata is not part of a template's identity. -/
def DefinitionTemplate.key (template : DefinitionTemplate) : String × Option String :=
  (template.label, template.lang.value.map (·.code))

def DefinitionTemplate.mode (template : DefinitionTemplate) : DisplayMode := template.content.mode

private def decodeBuiltinLanguage (stx : TSyntax `term) : CoreM Language := do
  let `(term| $lang:ident) := stx
    | throwErrorAt stx "expected a built-in language constructor"
  let identifier := lang.getId.eraseMacroScopes
  let constructor := ``Language ++ Name.mkSimple identifier.getString!
  unless (← getEnv).contains constructor do
    throwErrorAt stx "expected a built-in language constructor"
  InfoCodec.decode (α := Language) stx

structure InternationalNames where
  entries : List (Language × String) := []
deriving Inhabited, BEq

namespace InternationalNames

def key (entry : Language × String) : String := entry.1.code

def values (names : InternationalNames) : List (Language × String) := names.entries

instance : ToJson InternationalNames where
  toJson names := toJson <| names.entries.map fun (lang, value) =>
    json% { lang: $(lang), value: $(value) }

private def decodeCompactEntry (stx : TSyntax `internationalNameEntry) : CoreM (Language × String) := do
  let args := stx.raw.getArgs
  let some lang := args[0]? | throwErrorAt stx "expected a language => string entry"
  let some value := args[2]? | throwErrorAt stx "expected a language => string entry"
  let lang : TSyntax `ident := ⟨lang⟩
  let value : TSyntax `str := ⟨value⟩
  return (← decodeBuiltinLanguage lang, value.getString)

private def decodeLegacyEntry (stx : TSyntax `term) : CoreM (Language × String) := do
  let fields ← readObject stx
  validateObjectFields stx fields #["lang", "value"] #["lang", "value"]
  let lang ← match fields.find? (objectFieldName · == "lang") with
    | some field => decodeBuiltinLanguage (← objectFieldValue field)
    | none => throwErrorAt stx "legacy name entries require `lang`"
  let value ← match fields.find? (objectFieldName · == "value") with
    | some field => InfoCodec.decode (α := String) (← objectFieldValue field)
    | none => throwErrorAt stx "legacy name entries require `value`"
  return (lang, value)

instance : InfoCodec InternationalNames where
  decode stx := do
    if stx.raw.isOfKind ``internationalNames then
      let items := stx.raw[1].getSepArgs
      return { entries := (← items.mapM fun item =>
        decodeCompactEntry ⟨item⟩).toList }
    let `(term| [$[$items:term],*]) := stx
      | throwErrorAt stx "expected a list of `lang => string` entries"
    return { entries := (← items.mapM decodeLegacyEntry).toList }
  annotate stx := do
    if stx.raw.isOfKind ``internationalNames then
      stx.raw[1].getSepArgs |>.forM fun raw =>
        let item : TSyntax `internationalNameEntry := ⟨raw⟩
        match item.raw.getArgs[0]? with
        | some lang =>
            let lang : TSyntax `ident := ⟨lang⟩
            annotateField `InternationalNames "lang" lang.raw lang (InfoCodec.annotate (α := Language))
        | none => pure ()
    else pure ()

end InternationalNames

structure DefinitionTemplates where
  entries : Array DefinitionTemplate := #[]
deriving Inhabited, BEq

namespace DefinitionTemplates

def values (templates : DefinitionTemplates) : Array DefinitionTemplate := templates.entries

instance : ToJson DefinitionTemplates where
  toJson templates := toJson templates.entries

private def decodeCompactEntry (stx : TSyntax `definitionTemplateEntry) : CoreM DefinitionTemplate := do
  let args := stx.raw.getArgs
  let some label := args[0]? | throwErrorAt stx "expected a label [| lang] => template% entry"
  let label : TSyntax `str := ⟨label⟩
  if args.size == 3 then
    let content : TSyntax `term := ⟨args[2]!⟩
    return ⟨label.getString, {}, ← InfoCodec.decode (α := TemplateContent) content⟩
  if args.size == 5 then
    let lang : TSyntax `ident := ⟨args[2]!⟩
    let content : TSyntax `term := ⟨args[4]!⟩
    return ⟨label.getString,
      { value := some (← decodeBuiltinLanguage lang) },
      ← InfoCodec.decode (α := TemplateContent) content⟩
  throwErrorAt stx "expected a label [| lang] => template% entry"

instance : InfoCodec DefinitionTemplates where
  decode stx := do
    if stx.raw.isOfKind ``definitionTemplates then
      let items := stx.raw[1].getSepArgs
      return { entries := ← items.mapM fun item =>
        decodeCompactEntry ⟨item⟩ }
    return { entries := ← InfoCodec.decode (α := Array DefinitionTemplate) stx }
  annotate stx := do
    if stx.raw.isOfKind ``definitionTemplates then
      stx.raw[1].getSepArgs |>.forM fun raw =>
        let item : TSyntax `definitionTemplateEntry := ⟨raw⟩
        let args := item.raw.getArgs
        if args.size == 3 then
          InfoCodec.annotate (α := TemplateContent) ⟨args[2]!⟩
        else if args.size == 5 then do
          InfoCodec.annotate (α := Language) ⟨args[2]!⟩
          InfoCodec.annotate (α := TemplateContent) ⟨args[4]!⟩
        else pure ()
    else
      InfoCodec.annotate (α := Array DefinitionTemplate) stx

end DefinitionTemplates

structure DeclInfo where
  /-- At most one display name per language; an empty list uses the Lean name. -/
  names : InternationalNames := {}
  /-- Ordered declaration tags; multiple tags may share a language. -/
  tags : InternationalNames := {}
  /-- Variable-name prefix for this type; an empty string requests automatic naming. -/
  var_name : String := ""
  kind : DeclKind := .concept
  /-- Zero-based raw application index, including implicit parameters. -/
  wrapper_index : Option Nat := none
  alias_target : Option DeclarationRef := none
  templates : DefinitionTemplates := {}
  /-- none selects the final list's first label when frozen; stale labels may fall back. -/
  default_template : Option String := none
  /-- Plain calc text; aliases consume the final target's value/name instead. -/
  calc_symbol : Option String := none
  /-- Theorem parameter text template: #self, #type and explicit type arguments #N.
      Formula fragments use dollar delimiters. -/
  parameter_template : Option String := none
  extra : ExtraFields := {}

end ProofScript
