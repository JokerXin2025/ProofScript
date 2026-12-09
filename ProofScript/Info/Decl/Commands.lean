import ProofScript.Info.Decl.Core
import ProofScript.Info.TypedElab
import ProofScript.Core.BuildMode
import ProofScript.Utils.Linter

/-! Declaration and theorem configuration commands. -/

namespace ProofScript

open Lean Elab Command

private def commandValue (ref : Syntax) : Except String α → CommandElabM α
| .ok value => return value
| .error error => throwErrorAt ref error

/-- List edits consume only templates, even if another root field is incomplete or ambiguous. -/
private def currentDefinitionTemplates (target : Name) (ref : Syntax) :
    CommandElabM DefinitionTemplates := do
  let env ← getEnv
  let view ← commandValue ref <| resolveTypedDecl env env.mainModule target
  commandValue ref view.readTemplates

private def currentParameterTemplates (target : Name) (ref : Syntax) :
    CommandElabM ParameterTemplates := do
  let env ← getEnv
  let view ← commandValue ref <| resolveTypedDecl env env.mainModule target
  commandValue ref view.readParameterTemplates

private def currentNames (target : Name) (ref : Syntax) : CommandElabM InternationalNames := do
  let env ← getEnv
  let view ← commandValue ref <| resolveTypedDecl env env.mainModule target
  commandValue ref view.readNames

private def currentTags (target : Name) (ref : Syntax) : CommandElabM InternationalNames := do
  let env ← getEnv
  let view ← commandValue ref <| resolveTypedDecl env env.mainModule target
  commandValue ref view.readTags

private def parseInternationalNames (stx : TSyntax `term) : CommandElabM InternationalNames := do
  liftCoreM <| InfoCodec.annotate (α := InternationalNames) stx
  liftCoreM <| InfoCodec.decode (α := InternationalNames) stx

private def checkInternationalEntries (field : DeclField) (entries : InternationalNames)
    (ref : Syntax) : CommandElabM Unit := do
  let edit : DeclEdit := match field with
    | .names => ⟨.names, entries⟩
    | _ => ⟨.tags, entries⟩
  match TypedInfoChange.validate (.decl `_internationalInput #[edit]) with
  | .ok _ => pure ()
  | .error error => throwErrorAt ref error

private def parseNameLanguages (stx : TSyntax `term) : CommandElabM (List String) := do
  let rawArgs := stx.raw.getArgs
  let compact := if stx.raw.getKind == `choice then rawArgs[0]! else stx.raw
  if compact.isOfKind ``internationalNameLanguages then
    return ← compact[1].getSepArgs.toList.mapM fun raw => do
      let item : TSyntax `internationalNameLanguage := ⟨raw⟩
      let some language := item.raw.getArgs[0]? | throwErrorAt item "expected a language"
      let lang : TSyntax `ident := ⟨language⟩
      return (← liftCoreM <| InfoCodec.decode (α := Language) lang).code
  let listStx : TSyntax `term :=
    if stx.raw.getKind == `choice then ⟨rawArgs[1]!⟩ else stx
  let `(term| [$[$items:term],*]) := listStx
    | throwErrorAt stx "expected a list of languages"
  items.toList.mapM fun item => do
    let lang ← liftCoreM <| InfoCodec.decode (α := Language) item
    return lang.code

private def requireOrdinaryLabel (ref : Syntax) (label : String) : CommandElabM Unit := do
  if label.startsWith "$" then
    throwErrorAt ref "decl_info templates cannot operate on reserved labels"
  unless isNonemptyBasicAscii label do
    throwErrorAt ref "label must be a nonempty printable ASCII string"

private def parseTemplateAdditions (stx : TSyntax `term) : CommandElabM DefinitionTemplates := do
  liftCoreM <| InfoCodec.annotate (α := DefinitionTemplates) stx
  let templates ← liftCoreM <| InfoCodec.decode (α := DefinitionTemplates) stx
  for template in templates.entries do requireOrdinaryLabel stx template.label
  return templates

private def parseTemplateRemovals (stx : TSyntax `term) :
    CommandElabM (Array (String × Option String)) := do
  let rawArgs := stx.raw.getArgs
  let compact := if stx.raw.getKind == `choice then rawArgs[0]! else stx.raw
  if compact.isOfKind ``definitionTemplateRemovals then
    let mut keys := #[]
    for raw in compact[1].getSepArgs do
      let item : TSyntax `definitionTemplateRemovalEntry := ⟨raw⟩
      let args := item.raw.getArgs
      let some label := args[0]? | throwErrorAt item "expected a template label"
      let label : TSyntax `str := ⟨label⟩
      requireOrdinaryLabel label label.getString
      let lang ← if args.size == 1 then
        pure none
      else if args.size == 3 then
        let lang : TSyntax `ident := ⟨args[2]!⟩
        some <$> (liftCoreM <| InfoCodec.decode (α := Language) lang)
      else
        throwErrorAt item "expected `\"label\"` or `\"label\" | lang`"
      let key := (label.getString, lang.map (·.code))
      if keys.contains key then
        throwErrorAt item "duplicate label and lang combination"
      keys := keys.push key
    return keys
  let listStx : TSyntax `term :=
    if stx.raw.getKind == `choice then ⟨rawArgs[1]!⟩ else stx
  let `(term| [$[$pairs:term],*]) := listStx
  | throwErrorAt stx "expected a list of (label, lang) pairs"
  let mut keys := #[]
  for pair in pairs do
    let `(term| ($label:term, $lang:term)) := pair
    | throwErrorAt pair "expected a (label, lang) pair"
    let labelValue ← liftCoreM <| InfoCodec.decode (α := String) label
    requireOrdinaryLabel label labelValue
    let language := (← liftCoreM <| InfoCodec.decode (α := OptionalInput Language) lang).value
    if language.any (·.code.isEmpty) then
      throwErrorAt lang "lang must not be empty"
    let key := (labelValue, language.map (·.code))
    if keys.contains key then
      throwErrorAt pair "duplicate label and lang combination"
    keys := keys.push key
  return keys

private def parseParameterTemplateAdditions (stx : TSyntax `term) : CommandElabM ParameterTemplates := do
  liftCoreM <| InfoCodec.annotate (α := ParameterTemplates) stx
  liftCoreM <| InfoCodec.decode (α := ParameterTemplates) stx

private def parseParameterTemplateRemovals (stx : TSyntax `term) :
    CommandElabM (Array (Option String)) := do
  let rawArgs := stx.raw.getArgs
  let compact := if stx.raw.getKind == `choice then rawArgs[0]! else stx.raw
  if compact.isOfKind ``internationalNameLanguages then
    let mut keys : Array (Option String) := #[]
    for raw in compact[1].getSepArgs do
      let item : TSyntax `internationalNameLanguage := ⟨raw⟩
      let some language := item.raw.getArgs[0]? | throwErrorAt item "expected a language or `default`"
      let lang : TSyntax `ident := ⟨language⟩
      let key ← if lang.getId.eraseMacroScopes == `default then
        pure none
      else
        some <$> (·.code) <$> (liftCoreM <| InfoCodec.decode (α := Language) lang)
      if keys.contains key then
        throwErrorAt item "duplicate parameter_template language"
      keys := keys.push key
    return keys
  let listStx : TSyntax `term :=
    if stx.raw.getKind == `choice then ⟨rawArgs[1]!⟩ else stx
  let `(term| [$[$items:term],*]) := listStx
    | throwErrorAt stx "expected a list of languages"
  let mut keys : Array (Option String) := #[]
  for item in items do
    let key ← match item with
      | `(term| default) => pure none
      | _ =>
        let language := (← liftCoreM <| InfoCodec.decode (α := OptionalInput Language) item).value
        if language.any (·.code.isEmpty) then
          throwErrorAt item "lang must not be empty"
        pure (language.map (·.code))
    if keys.contains key then
      throwErrorAt item "duplicate parameter_template language"
    keys := keys.push key
  return keys

elab "decl_info" target:ident fields:infoFields : command => do
  InputField.annotateFields (Field := DeclField) ``DeclInfo fields
  let declaration ← liftCoreM <| resolveDeclaration target
  let edits ← InputField.parseEdits <| ← InputField.readFields fields
  if ← pageBuild? then
    TypedInfoChange.commit (.decl declaration edits) fields
  else
    TypedInfoChange.check (.decl declaration edits) fields

elab "decl_info" &"names" target:ident "+" entries:term : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  let additions ← parseInternationalNames entries
  checkInternationalEntries .names additions entries
  if ← pageBuild? then
    let previous ← currentNames declaration entries
    TypedInfoChange.commit (.decl declaration #[⟨.names, { entries := previous.entries ++ additions.entries }⟩]) entries
  else
    TypedInfoChange.check (.decl declaration #[⟨.names, additions⟩]) entries

elab "decl_info" &"names" target:ident "-" entries:term : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  let removals ← parseNameLanguages entries
  if removals.eraseDups.length != removals.length then
    throwErrorAt entries "duplicate name language"
  if ← pageBuild? then
    let previous ← currentNames declaration entries
    for key in removals do
      unless previous.entries.any (·.1.code == key) do
        throwErrorAt entries "name with this lang does not exist"
    TypedInfoChange.commit (.decl declaration #[⟨.names,
      { entries := previous.entries.filter fun entry => !removals.contains entry.1.code }⟩]) entries

elab "decl_info" &"tags" target:ident "+" entries:term : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  let additions ← parseInternationalNames entries
  checkInternationalEntries .tags additions entries
  if ← pageBuild? then
    let previous ← currentTags declaration entries
    TypedInfoChange.commit (.decl declaration #[⟨.tags, { entries := previous.entries ++ additions.entries }⟩]) entries
  else
    TypedInfoChange.check (.decl declaration #[⟨.tags, additions⟩]) entries

elab "decl_info" &"tags" target:ident "-" entries:term : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  let removals ← parseInternationalNames entries
  checkInternationalEntries .tags removals entries
  whenPageBuild do
    let previous ← currentTags declaration entries
    let mut remaining := previous.entries
    for entry in removals.entries do
      let some index := remaining.findIdx? (fun item => item.1.code == entry.1.code && item.2 == entry.2)
        | throwErrorAt entries "tag with this lang and value does not exist"
      remaining := (remaining.take index) ++ (remaining.drop (index + 1))
    TypedInfoChange.commit (.decl declaration #[⟨.tags, { entries := remaining }⟩]) entries

elab "decl_info" &"wrapper" target:ident index:num : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  whenPageBuild do
    TypedInfoChange.commit (.decl declaration #[⟨.kind, .wrapper⟩,
      ⟨.wrapperIndex, ⟨some index.getNat⟩⟩]) index

elab "decl_info" &"alias" target:ident ("→" <|> "->") aliasTarget:ident : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  let destination ← liftCoreM <| resolveDeclaration aliasTarget
  whenPageBuild do
    TypedInfoChange.commit (.decl declaration #[⟨.kind, .alias⟩,
       ⟨.aliasTarget, ⟨some ⟨destination⟩⟩⟩]) aliasTarget

-- Non-reserved keywords keep `templates` available as an ordinary field name.
elab "decl_info" &"templates" target:ident "+" entries:term : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  let additions ← parseTemplateAdditions entries
  if ← pageBuild? then
    let previous ← currentDefinitionTemplates declaration target
    for template in additions.entries do
      if previous.entries.any (·.key == template.key) then
        throwErrorAt entries m!"template `{template.label}` with this lang already exists"
    TypedInfoChange.commit (.decl declaration #[⟨.templates,
      { entries := previous.entries ++ additions.entries }⟩]) entries
  else
    TypedInfoChange.check (.decl declaration #[⟨.templates, additions⟩]) entries

elab "decl_info" &"templates" target:ident "-" entries:term : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  let removals ← parseTemplateRemovals entries
  if ← pageBuild? then
    let previous ← currentDefinitionTemplates declaration target
    for key in removals do
      unless previous.entries.any (·.key == key) do
        throwErrorAt entries m!"template `{key.1}` with this lang does not exist"
    let templates := previous.entries.filter fun template => !removals.contains template.key
    TypedInfoChange.commit (.decl declaration #[⟨.templates, { entries := templates }⟩]) entries

elab "decl_info" &"parameter_template" target:ident "+" entries:term : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  let additions ← parseParameterTemplateAdditions entries
  if ← pageBuild? then
    let previous ← currentParameterTemplates declaration target
    for template in additions.entries do
      if previous.entries.any (·.key == template.key) then
        throwErrorAt entries "parameter_template with this lang already exists"
    TypedInfoChange.commit (.decl declaration #[⟨.parameterTemplate,
      { entries := previous.entries ++ additions.entries }⟩]) entries
  else
    TypedInfoChange.check (.decl declaration #[⟨.parameterTemplate, additions⟩]) entries

elab "decl_info" &"parameter_template" target:ident "-" entries:term : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  let removals ← parseParameterTemplateRemovals entries
  if ← pageBuild? then
    let previous ← currentParameterTemplates declaration target
    for key in removals do
      unless previous.entries.any (·.key == key) do
        throwErrorAt entries "parameter_template with this lang does not exist"
    let templates := previous.entries.filter fun template => !removals.contains template.key
    TypedInfoChange.commit (.decl declaration #[⟨.parameterTemplate, { entries := templates }⟩]) entries

private syntax options := "(" sepBy(infoField, ", ") ")"

/-- A supplied option is decoded as α; omission is represented by the field default. -/
private structure SymbolOption (α : Type) where
  value : Option α := none

private instance [InfoCodec α] : InfoCodec (SymbolOption α) where
  decode stx := return ⟨some (← InfoCodec.decode stx)⟩
  annotate := InfoCodec.annotate (α := α)

private structure SymbolOptions where
  mode : SymbolOption DisplayMode := {}
  precedence : SymbolOption (OptionalInput Nat) := {}
deriving InfoCodec

private def applySymbolOptions (template : DefinitionTemplate)
    (options : Option (TSyntax ``options)) (relation : Bool) :
    CommandElabM DefinitionTemplate := do
  let some options := options | return template
  let `(options| ($[$entries:infoField],*)) := options
    | throwErrorAt options "expected symbol options"
  let fields := entries.map (·.raw)
  let input ← `(term| { $[$entries:infoField],* })
  liftCoreM <| InfoCodec.annotate (α := SymbolOptions) input
  for field in fields do
    let name := objectFieldName field
    unless name == "mode" || (!relation && name == "precedence") do
      throwErrorAt (objectFieldRef field) m!"unknown symbol option `{name}`"
  let decoded ← liftCoreM <| InfoCodec.decode (α := SymbolOptions) input
  return { template with
    content := { template.content with
      mode := decoded.mode.value.getD template.mode
      precedence := (decoded.precedence.value.map (·.value)).getD template.content.precedence } }

private def checkSymbolArity (target : TSyntax `ident) (declaration : Name) (expected : Nat) :
    CommandElabM Unit := do
  let facts ← commandValue target <| definitionArgumentFacts (← getEnv) declaration
  let actual := facts.explicit_indices.size
  unless actual == expected do
    throwErrorAt target m!"symbol shorthand requires exactly {expected} explicit parameters; `{declaration}` has {actual}"

private inductive SymbolLayout where
| «prefix»
| «postfix»
| «infix»
| «infixl»
| «infixr»
| «relation»

private def elabDefinitionSymbol (layout : SymbolLayout) (target : TSyntax `ident)
    (symbol : TSyntax `str) (options : Option (TSyntax ``options)) :
    CommandElabM Unit := do
  let declaration ← liftCoreM <| resolveDeclaration target
  let text := symbol.getString
  if text.isEmpty && (match layout with
      | .infix | .infixl | .infixr => false
      | _ => true) then
    throwErrorAt symbol "symbol must not be empty"
  let (label, parts, arity) ←
    match layout with
    | .prefix => pure ("$prefix", #[TemplateAtom.literal (text ++ " "), .argument 0], 1)
    | .postfix => pure ("$postfix", #[TemplateAtom.argument 0, .literal (" " ++ text)], 1)
    | .infix => pure ("$infix", #[TemplateAtom.argument 0, .literal (" " ++ text ++ " "), .argument 1], 2)
    | .infixl => pure ("$infixl", #[TemplateAtom.argument 0, .literal (" " ++ text ++ " "), .argument 1], 2)
    | .infixr => pure ("$infixr", #[TemplateAtom.argument 0, .literal (" " ++ text ++ " "), .argument 1], 2)
    | .relation => pure ("$relation", #[TemplateAtom.argument 0, .literal (" " ++ text ++ " "), .argument 1], 2)
  let relation := match layout with | .relation => true | _ => false
  let kind := if relation then DeclKind.relation else DeclKind.operator
  let content : TemplateContent := {
    mode := .formula
    parts := parts.map TemplatePart.atom
    precedence := if relation then some 50 else none }
  let template : DefinitionTemplate := { label, content }
  let template ← applySymbolOptions template options relation
  checkSymbolArity target declaration arity
  let ref := options.map (·.raw) |>.getD symbol.raw
  if ← pageBuild? then
    let previous ← currentDefinitionTemplates declaration target
    let templates := previous.entries.filter (·.key != template.key)
    let mut edits : Array DeclEdit := #[⟨.kind, kind⟩,
      ⟨.templates, { entries := #[template] ++ templates }⟩]
    if relation then
        edits := edits.push ⟨.calcSymbol, ⟨some text⟩⟩
    TypedInfoChange.commit (.decl declaration edits) ref
  else
    TypedInfoChange.check (.decl declaration #[⟨.kind, kind⟩,
      ⟨.templates, { entries := #[template] }⟩]) ref

elab "decl_info" &"prefix" target:ident symbol:str options:(options)? : command =>
  elabDefinitionSymbol .prefix target symbol options

elab "decl_info" &"postfix" target:ident symbol:str options:(options)? : command =>
  elabDefinitionSymbol .postfix target symbol options

elab "decl_info" &"infix" target:ident symbol:str options:(options)? : command =>
  elabDefinitionSymbol .infix target symbol options

elab "decl_info" &"infixl" target:ident symbol:str options:(options)? : command =>
  elabDefinitionSymbol .infixl target symbol options

elab "decl_info" &"infixr" target:ident symbol:str options:(options)? : command =>
  elabDefinitionSymbol .infixr target symbol options

elab "decl_info" &"relation" target:ident symbol:str options:(options)? : command =>
  elabDefinitionSymbol .relation target symbol options

elab "reset" "decl_info" target:ident : command => do
  let declaration ← liftCoreM <| resolveDeclaration target
  whenPageBuild do
    (TypedInfoChange.resetDecl declaration).commit target

macro "theorem_info" id:ident fields:infoFields : command => do
  let `(infoFields| { $[$entries:infoField],* }) := fields
  | Macro.throwUnsupported
  let kind ← `(infoField| kind := «theorem»)
  let fields := #[kind] ++ entries
  let fields ← `(infoFields| { $[$fields:infoField],* })
  `(command| decl_info $id $fields:infoFields)

elab "#preview" "decl_info" target:ident : command => allowHashCommandLint do
  let declaration ← liftCoreM <| resolveDeclaration target
  let env ← getEnv
  let (value, _) ← commandValue target <| freezeDeclInfo env env.mainModule declaration
  logInfo m!"decl {declaration}: {value.pretty}"

end ProofScript
