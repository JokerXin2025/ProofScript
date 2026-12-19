import Lean.Elab.ElabRules
import Lean.Parser.Term
import ProofScript.Core.BuildMode
import ProofScript.Core.Language
import ProofScript.Core.ModuleExtensionEntries
import ProofScript.Utils.Linter
import ProofScript.Info.Freeze

open Lean Elab Command
open Lean.Parser.Command (docComment macroArg)


namespace ProofScript

structure Component where
  kind : String
  label : Option Name := none
  lang : Language := .en
  source : Option String := none
  value : Json
deriving Inhabited

instance : ToJson Component where
  toJson component :=
    Json.mkObj <|
      [("kind", toJson component.kind)] ++
      (component.label.map (fun label => ("label", toJson (label.toString (escape := false))))).toList ++
      [("lang", toJson component.lang), ("source", toJson component.source), ("value", component.value)]

/-- Each component is committed immediately to the defining module's .olean. -/
initialize pageComponentExt : SimplePersistentEnvExtension Component Unit ←
  registerSimplePersistentEnvExtension {
    name := `ProofScript.pageComponents
    addEntryFn := fun _ _ => ()
    addImportedFn := fun _ => ()
}

def modulePageComponents (env : Environment) (owner : Name) : Array Component :=
  moduleExtensionEntries pageComponentExt env owner

/-- Stage components are defined like page components but are embedded by proofs, not the page flow. -/
initialize stageComponentExt : SimplePersistentEnvExtension Component Unit ←
  registerSimplePersistentEnvExtension {
    name := `ProofScript.stageComponents
    addEntryFn := fun _ _ => ()
    addImportedFn := fun _ => ()
}

def moduleStageComponents (env : Environment) (owner : Name) : Array Component :=
  moduleExtensionEntries stageComponentExt env owner

/-- Translated components, one per label and language, committed by `add_i18n`. -/
initialize i18nComponentExt : SimplePersistentEnvExtension Component Unit ←
  registerSimplePersistentEnvExtension {
    name := `ProofScript.i18nComponents
    addEntryFn := fun _ _ => ()
    addImportedFn := fun _ => ()
}

def moduleI18nComponents (env : Environment) (owner : Name) : Array Component :=
  moduleExtensionEntries i18nComponentExt env owner

def allI18nComponents (env : Environment) : Array Component := Id.run do
  let mut result := #[]
  for modName in env.header.moduleNames do
    result := result ++ moduleI18nComponents env modName
  result := result ++ moduleI18nComponents env env.mainModule
  return result

/-- The left half of a labelled page or stage component, serialized so that translations can
    rebuild their value with the same left data. -/
structure PageLeft where
  label : Name
  left : Json
deriving Inhabited

initialize pageLeftExt : SimplePersistentEnvExtension PageLeft Unit ←
  registerSimplePersistentEnvExtension {
    name := `ProofScript.pageLefts
    addEntryFn := fun _ _ => ()
    addImportedFn := fun _ => ()
}

def allPageLefts (env : Environment) : Array PageLeft := Id.run do
  let mut result := #[]
  for modName in env.header.moduleNames do
    result := result ++ moduleExtensionEntries pageLeftExt env modName
  result := result ++ moduleExtensionEntries pageLeftExt env env.mainModule
  return result

syntax componentMetaEntry := ident " := " term
syntax componentMeta := "(" sepBy1(componentMetaEntry, ", ") ")"
syntax componentTitle := "(" &"title" " := " str ")"

/-- Annotate metadata keys whose names are fields of `structName`, without validating or consuming them. -/
private def addMetadataKeyInfo {m : Type → Type} [Monad m] [MonadEnv m] [MonadError m]
    [MonadInfoTree m] (structName : Name) (fields : List Name) (stx : Syntax) : m Unit := do
  for entry in stx[1].getSepArgs do
    match entry with
    | `(componentMetaEntry| $key:ident := $_value:term) =>
        Elab.addCompletionInfo (.fieldId key.raw (some key.getId) {} structName)
        let field := key.getId.eraseMacroScopes
        if fields.contains field then Elab.addConstInfo key.raw (structName ++ field)
    | _ => pure ()

private def isAsciiAlpha (c : Char) : Bool := c.toNat < 128 && c.isAlpha
private def isAsciiAlphanum (c : Char) : Bool := c.toNat < 128 && c.isAlphanum

def validComponentLabel (label : String) : Bool :=
  if label.isEmpty then false
  else
    let chars := label.toList
    isAsciiAlpha chars.head! && chars.tail.all fun c => isAsciiAlphanum c || c == '-' || c == '_'

/-- The entries of `componentMeta`, which accepts only `label` and `lang`. A title is given with
    `componentTitle` instead. -/
structure ComponentMetadata where
  label : Option Name := none
  lang : Language := .en

/-- Parse `componentMeta` entries, rejecting unknown and duplicate keys. -/
private def parseMetadataEntries (stx : Syntax) : CoreM ComponentMetadata := do
  let mut label : Option Name := none
  let mut lang : Option Language := none
  for entry in stx[1].getSepArgs do
    match entry with
    | `(componentMetaEntry| $key:ident := $value:term) =>
        match key.getId.eraseMacroScopes.toString with
        | "label" =>
            if label.isSome then throwErrorAt key "duplicate component metadata field 'label'"
            let `(term| $id:ident) := value
              | throwErrorAt value "component label must be an identifier"
            let name := id.getId.eraseMacroScopes
            unless validComponentLabel (name.toString (escape := false)) do
              throwErrorAt value "component label must match [A-Za-z][A-Za-z0-9_-]*"
            label := some name
        | "lang" =>
            if lang.isSome then throwErrorAt key "duplicate component metadata field 'lang'"
            lang := some (← InfoCodec.decode (α := Language) value)
        | other => throwErrorAt key s!"unknown component metadata field '{other}'"
    | _ => throwErrorAt entry "invalid component metadata"
  return { label, lang := lang.getD .en }

/-- The text of an optional `(title := "…")`. The parser guarantees a string literal. -/
def componentTitleText (title? : Option (TSyntax ``componentTitle)) : Option String :=
  title?.bind fun title => (title.raw.getArg 3).isStrLit?

/-- An optional `componentTitle` as a right-half argument. -/
syntax componentTitleOpt := (componentTitle)?

/-- A right-half argument: an optional `componentTitle` followed by a string literal. -/
syntax titledString := (componentTitle)? str

private partial def findComponentTitle (stx : Syntax) : Option Syntax :=
  if stx.isOfKind ``componentTitle then some stx
  else stx.getArgs.findSome? findComponentTitle

/-- The text of the optional `componentTitle` inside a right-half argument. -/
def optionalComponentTitle (stx : Syntax) : Option String :=
  componentTitleText ((findComponentTitle stx).map (⟨·⟩))

/-- The component being committed. `page_component` supplies it to the body, and theorem
    declarations supply it when committing their page data. -/
class PageComponentScope where
  kind : String
  label : Option Name
  lang : Language
  stage : Bool := false
  translation : Bool := false

def withPageComponentScope (kind : String) (stage : Bool) (meta? : Option (TSyntax ``componentMeta))
    (action : PageComponentScope → CommandElabM Unit) : CommandElabM Unit := do
  let metadata ← match meta? with
    | some stx =>
        addMetadataKeyInfo ``Component [`label, `lang] stx.raw
        for entry in stx.raw[1].getSepArgs do
          match entry with
          | `(componentMetaEntry| $key:ident := $value:term) =>
              if key.getId.eraseMacroScopes == `lang then
                liftCoreM <| InfoCodec.annotate (α := Language) value
          | _ => pure ()
        liftCoreM <| parseMetadataEntries stx.raw
    | none => pure {}
  action { kind, label := metadata.label, lang := metadata.lang, stage }

private def runPageBuild [PageComponentScope]
    (action : Unit → Lean.Elab.Command.CommandElabM Unit)
    : Lean.Elab.Command.CommandElabM Unit :=
  -- CommandElabM is a reader: delay constructing the action until the gate
  -- actually runs it, including any initial pure expressions in the block.
  whenPageBuild (fun context => action () context)

/-/ Gate an indented `CommandElabM` sequence behind the page-build mode.

    This is intentionally a `doElem`, so callers can keep editor-only work before
    the gated sequence:

    ```lean
    page_component "figure" &"figure" titleOpt?:(componentTitle)? path:str => do
      when_page_build
        commitPageComponent (toJson value) (keepSource := false)
    ``` -/
macro "when_page_build" sequence:doSeq : doElem =>
  `(doElem| runPageBuild (fun () => do $sequence:doSeq))

/-- Commits the component described by the enclosing `PageComponentScope`, carrying its kind, label
    and language. `source?` overrides the source text taken from the reference syntax.
    `#stage` components go to `stageComponentExt`, outside the page flow. Requests are
    committed together with the component so failed elaboration cannot leave orphan requests. Label
    uniqueness is checked for the whole library by `ProofScript.labelWarnings`. -/
def commitPageComponent [scope : PageComponentScope] (value : Json)
    (requests : InfoRequests := {}) (keepSource : Bool := true) (source? : Option String := none) :
    CommandElabM Unit := whenPageBuild do
  let ref ← getRef
  let source := source? <|> (if keepSource then (ref.getSubstring? (withLeading := false) (withTrailing := false)).map toString else none)
  let component : Component := {
    kind := scope.kind,
    label := scope.label,
    lang := scope.lang,
    source,
    value
  }
  let updated := infoRequestExt.addEntry (← getEnv) requests
  if scope.translation then
    setEnv <| i18nComponentExt.addEntry updated component
  else if scope.stage then
    setEnv <| stageComponentExt.addEntry updated component
  else
    setEnv <| pageComponentExt.addEntry updated component

/-- Records the left half of a labelled component, so that `add_i18n` can rebuild translations
    with the same left data. -/
def commitPageLeft [scope : PageComponentScope] [ToJson α] (left : α) : CommandElabM Unit :=
  whenPageBuild do
    if let some label := scope.label then
      setEnv <| pageLeftExt.addEntry (← getEnv) { label, left := toJson left }

/-- Left block: `left Type := term`. Omitting it gives the component no left data. -/
syntax pageComponentLeft := &"left" term:max " := " term

/-- Build block: `build := term`. It sees `left` and the right-half argument, and commits with
    `commitPageComponent`; translations reuse it with the same scope mechanism. -/
syntax pageComponentBuild := &"build" " := " term

private def pageComponentBuildName (kind : String) : Name :=
  Name.str `ProofScript.PageBuild kind

/-/ Define a page component with a left and a right half, separated by `:`.

    `page_component "kind" leftArgs* : rightArg where left T := term  build := term`

    It defines `#page` and `#stage` with the arguments `leftArgs* rightArg`, and `add_i18n` with
    the keyword of the left arguments, a label and `lang => rightArg` entries. The left half is
    parsed by `left` once per `#page`/`#stage`. The build term reads `left` and the right argument,
    and is reused by translations with the stored left data, so each translation replaces the
    whole value. -/
macro doc?:(docComment)? "page_component" kind:str
    args:(macroArg)* " : " right:macroArg leftDef?:(pageComponentLeft)? buildDef:pageComponentBuild : command => do
  let kindName := kind.getString
  let some rightNameStx := right.raw[0].getArgs[0]?
    | Macro.throwErrorAt right "page_component right argument needs a name"
  let rightId : TSyntax `ident := ⟨rightNameStx⟩
  let rightStx : TSyntax `stx := ⟨right.raw[1]⟩
  let catIdent := right.raw[1][0]
  unless catIdent.isIdent do
    Macro.throwErrorAt right "page_component right argument needs a category name"
  let catTerm ← `(TSyntax $(quote catIdent.getId))
  let keywordText := s!"&\"{kindName}\""
  let some keyword := args.find? (fun arg => arg.raw.reprint.map (·.trimAscii.toString) == some keywordText)
    | Macro.throwErrorAt kind s!"page_component needs the keyword {keywordText} among its left arguments"
  let (leftTy, leftBody, leftName) : TSyntax `term × TSyntax `term × Ident ← match leftDef? with
    | some left => pure (⟨left.raw[1]⟩, ⟨left.raw[3]⟩, mkIdent `left)
    | none => do pure (← `(Unit), ← `(pure ()), mkIdent `_left)
  let buildBody : TSyntax `term := ⟨buildDef.raw[2]⟩
  let buildName := mkIdent (pageComponentBuildName kindName)
  let commitTranslations := mkIdent `ProofScript.commitI18nComponents
  let category := mkIdent `command
  let buildCmd ← `(command|
    def $buildName:ident [PageComponentScope] ($leftName:ident : $leftTy) (bodyStx : Syntax) :
        Lean.Elab.Command.CommandElabM Unit :=
      let $rightId:ident : $catTerm := ⟨bodyStx⟩
      $buildBody)
  let pageCmd ← `(command|
    $[$doc?:docComment]? elab "#page" meta?:(componentMeta)? $args:macroArg* $right:macroArg : $category:ident => do
      Lean.Elab.Command.allowHashCommandLint do
        withPageComponentScope $(quote kindName) false meta? fun scope => do
          letI : PageComponentScope := scope
          ($leftBody : Lean.Elab.Command.CommandElabM $leftTy) >>= fun $leftName:ident => do
            $buildName:ident $leftName:ident $rightId:ident
            commitPageLeft $leftName:ident)
  let stageCmd ← `(command|
    elab "#stage" meta?:(componentMeta)? $args:macroArg* $right:macroArg : $category:ident => do
      Lean.Elab.Command.allowHashCommandLint do
        withPageComponentScope $(quote kindName) true meta? fun scope => do
          letI : PageComponentScope := scope
          ($leftBody : Lean.Elab.Command.CommandElabM $leftTy) >>= fun $leftName:ident => do
            $buildName:ident $leftName:ident $rightId:ident
            commitPageLeft $leftName:ident)
  let i18nCmd ← `(command|
    elab "add_i18n " $keyword:macroArg label:ident "[" items:sepByIndentSemicolon(term " => " $rightStx:stx) "]" : $category:ident => do
      $commitTranslations:ident (α := $leftTy) $(quote kindName) label items.raw.getSepArgs
        fun scope left bodyStx => do
          letI : PageComponentScope := scope
          $buildName:ident left bodyStx)
  return ⟨mkNullNode #[buildCmd.raw, pageCmd.raw, stageCmd.raw, i18nCmd.raw]⟩


end ProofScript
