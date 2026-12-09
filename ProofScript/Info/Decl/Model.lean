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

structure ParameterTemplate where
  lang : OptionalInput Language := {}
  content : ParameterTemplateContent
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

declare_syntax_cat parameterTemplateEntry
syntax ident " => " term : parameterTemplateEntry
syntax (name := parameterTemplates) "[" sepByIndentSemicolon(parameterTemplateEntry) "]" : term

private partial def findSyntaxOfKind (stx : Syntax) (kind : SyntaxNodeKind) : Option Syntax :=
  if stx.isOfKind kind then some stx
  else if stx.getKind == `choice then stx.getArgs.findSome? (findSyntaxOfKind · kind)
  else none

/-- Language constructor metadata is not part of a template's identity. -/
def DefinitionTemplate.key (template : DefinitionTemplate) : String × Option String :=
  (template.label, template.lang.value.map (·.code))

def DefinitionTemplate.mode (template : DefinitionTemplate) : DisplayMode := template.content.mode

def ParameterTemplate.key (template : ParameterTemplate) : Option String :=
  template.lang.value.map (·.code)

def ParameterTemplate.mode (template : ParameterTemplate) : DisplayMode := template.content.mode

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
    if let some compact := findSyntaxOfKind stx.raw ``internationalNames then
      let items := compact[1].getSepArgs
      return { entries := (← items.mapM fun item =>
        decodeCompactEntry ⟨item⟩).toList }
    let `(term| [$[$items:term],*]) := stx
      | throwErrorAt stx "expected a list of `lang => string` entries"
    return { entries := (← items.mapM decodeLegacyEntry).toList }
  annotate stx := do
    if let some compact := findSyntaxOfKind stx.raw ``internationalNames then
      compact[1].getSepArgs |>.forM fun raw =>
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
    if let some compact := findSyntaxOfKind stx.raw ``definitionTemplates then
      let items := compact[1].getSepArgs
      return { entries := ← items.mapM fun item =>
        decodeCompactEntry ⟨item⟩ }
    return { entries := ← InfoCodec.decode (α := Array DefinitionTemplate) stx }
  annotate stx := do
    if let some compact := findSyntaxOfKind stx.raw ``definitionTemplates then
      compact[1].getSepArgs |>.forM fun raw =>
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

structure ParameterTemplates where
  entries : Array ParameterTemplate := #[]
deriving Inhabited, BEq

namespace ParameterTemplates

def values (templates : ParameterTemplates) : Array ParameterTemplate := templates.entries

instance : ToJson ParameterTemplates where
  toJson templates := toJson templates.entries

private def decodeCompactEntry (stx : TSyntax `parameterTemplateEntry) : CoreM ParameterTemplate := do
  let args := stx.raw.getArgs
  let some lang := args[0]? | throwErrorAt stx "expected a (lang | default) => template% entry"
  let some content := args[2]? | throwErrorAt stx "expected a (lang | default) => template% entry"
  let lang : TSyntax `ident := ⟨lang⟩
  let content : TSyntax `term := ⟨content⟩
  let langValue ← if lang.getId.eraseMacroScopes == `default then
    pure none
  else
    some <$> decodeBuiltinLanguage lang
  return ⟨{ value := langValue }, ← InfoCodec.decode (α := ParameterTemplateContent) content⟩

instance : InfoCodec ParameterTemplates where
  decode stx := do
    if stx.raw.isOfKind ``templateText || stx.raw.isOfKind ``templateFormula then
      return { entries := #[⟨{}, ← InfoCodec.decode (α := ParameterTemplateContent) stx⟩] }
    if let some compact := findSyntaxOfKind stx.raw ``parameterTemplates then
      let items := compact[1].getSepArgs
      return { entries := ← items.mapM fun item =>
        decodeCompactEntry ⟨item⟩ }
    return { entries := ← InfoCodec.decode (α := Array ParameterTemplate) stx }
  annotate stx := do
    if stx.raw.isOfKind ``templateText || stx.raw.isOfKind ``templateFormula then
      InfoCodec.annotate (α := ParameterTemplateContent) stx
    else if let some compact := findSyntaxOfKind stx.raw ``parameterTemplates then
      compact[1].getSepArgs |>.forM fun raw => do
        let item : TSyntax `parameterTemplateEntry := ⟨raw⟩
        let args := item.raw.getArgs
        if args.size == 3 then
          let lang : TSyntax `ident := ⟨args[0]!⟩
          unless lang.getId.eraseMacroScopes == `default do
            annotateField `ParameterTemplates "lang" lang.raw lang (InfoCodec.annotate (α := Language))
          InfoCodec.annotate (α := ParameterTemplateContent) ⟨args[2]!⟩
        else pure ()
    else
      InfoCodec.annotate (α := Array ParameterTemplate) stx

end ParameterTemplates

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
  /-- Multilingual theorem parameter templates using `template%` with `self`, `type` and `arg(N)`. -/
  parameter_template : ParameterTemplates := {}
  extra : ExtraFields := {}

end ProofScript
