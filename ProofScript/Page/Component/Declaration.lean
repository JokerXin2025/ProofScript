import ProofScript.Script.Script
import ProofScript.Output.Path
import ProofScript.Output.Proof
import ProofScript.Page.State
import ProofScript.Page.Component.Core
import ProofScript.Output.DeclarationFacts
import ProofScript.Core.BuildMode
import ProofScript.Verso.Capture

open Lean Parser Elab Command Tactic

namespace ProofScript


/- The type telescope is opened once so the declaration head and compiled
   value share the same local parameter expressions. The type root is rebuilt
   from that telescope and therefore remains a complete declaration type. -/
def captureDefinitionExpressions (declaration : Name) (type value : Expr) :
    TacticM Json := do
  Meta.forallTelescope type fun parameters resultType => do
    let declarationExpr ← Meta.mkConstWithFreshMVarLevels declaration
    let head := mkAppN declarationExpr parameters
    let body := value.beta parameters
    let type ← Meta.mkForallFVars parameters resultType
    let body ← captureExpression body
    let head ← captureExpression head
    let type ← captureExpression type
    return withEncodedExprs do
      let body ← encodeExpr body
      let head ← encodeExpr head
      let type ← encodeExpr type
      return [("body", body), ("head", head), ("type", type)]

/-! The theorem body may elaborate inside the declaration's namespace prefix.
    Reattach the helper's relative name to the part of the current namespace
    that is outside that prefix. -/
private def resolveHelperName (helper : TSyntax `ident) (currentNamespace : Name) : Name :=
  let helperId := helper.getId
  let helperComponents := helperId.eraseMacroScopes.components
  let helperPrefix := helperComponents.dropLast
  let namespaceComponents := currentNamespace.eraseMacroScopes.components
  let maximum := Nat.min helperPrefix.length namespaceComponents.length
  let overlap := (List.range (maximum + 1)).foldl (init := 0) fun best size =>
    if helperPrefix.take size |>.isSuffixOf namespaceComponents then size else best
  let base := (namespaceComponents.take (namespaceComponents.length - overlap)).foldl
    Name.append Name.anonymous
  base ++ helperId


/-- Only direct `sorry` diagnostics from the helper should affect the native theorem's IDE marker. -/
private initialize sorryProofsExt : EnvExtension NameSet ←
  registerEnvExtension (pure {}) (asyncMode := .sync)

/-! Native page declarations are expanded into three commands: a small
    preparation command, the actual native `theorem` command, and a page
    post-processing command.  The preparation command preserves the
    environment that existed before the native declaration, since the
    post-processing command runs after Lean has added the theorem. -/
private initialize nativePageBeforeExt : EnvExtension (NameMap (Name × Environment)) ←
  registerEnvExtension (pure {}) (asyncMode := .sync)

/-! The page declaration parser keeps the complete native declaration syntax
    together.  Only an explicit `:= script ...` body uses the helper and
    recorder path; every other declaration is handed to Lean's native
    declaration elaborator. -/
private inductive PageDeclarationBodyKind where
  | simple
  | script
  | native
  deriving BEq

private structure PageDeclarationTarget where
  kind      : RecordedDeclarationKind
  modifiers : TSyntax ``Lean.Parser.Command.declModifiers
  declId    : TSyntax ``Lean.Parser.Command.declId
  declSig   : TSyntax ``Lean.Parser.Command.declSig
  declVal   : TSyntax ``Lean.Parser.Command.declVal
  bodyKind  : PageDeclarationBodyKind

private structure PageDefinitionTarget where
  definitionForm : ProofScript.DefinitionForm
  modifiers : TSyntax ``Lean.Parser.Command.declModifiers
  declId    : TSyntax ``Lean.Parser.Command.declId
  declSig   : TSyntax ``Lean.Parser.Command.optDeclSig
  declVal   : TSyntax ``Lean.Parser.Command.declVal

private def mkPageDefinitionTarget (definitionForm : ProofScript.DefinitionForm)
    (modifiers : TSyntax ``Lean.Parser.Command.declModifiers)
    (declId : TSyntax ``Lean.Parser.Command.declId)
    (declSig : TSyntax ``Lean.Parser.Command.optDeclSig)
    (declVal : TSyntax ``Lean.Parser.Command.declVal) : PageDefinitionTarget :=
  { definitionForm, modifiers, declId, declSig, declVal }

private partial def hasScriptAtom (stx : Syntax) : Bool :=
  (stx.isAtom && stx.getAtomVal == "script") || stx.getArgs.any hasScriptAtom

private partial def hasWhereAtom (stx : Syntax) : Bool :=
  (stx.isAtom && stx.getAtomVal == "where") || stx.getArgs.any hasWhereAtom

private def pageDeclarationBodyKind (value : TSyntax ``Lean.Parser.Command.declVal) :
    PageDeclarationBodyKind :=
  if value.raw.isOfKind ``Lean.Parser.Command.declValSimple then
    if hasScriptAtom value.raw[1] then .script
    else if hasWhereAtom value.raw then .native
    else .simple
  else
    .native

private def mkPageDeclarationTarget (kind : RecordedDeclarationKind)
    (modifiers : TSyntax ``Lean.Parser.Command.declModifiers)
    (declId : TSyntax ``Lean.Parser.Command.declId)
    (declSig : TSyntax ``Lean.Parser.Command.declSig)
    (declVal : TSyntax ``Lean.Parser.Command.declVal) : PageDeclarationTarget :=
  { kind, modifiers, declId, declSig, declVal,
    bodyKind := pageDeclarationBodyKind declVal }

private def pageDeclIdIdent (declId : TSyntax ``Lean.Parser.Command.declId) : TSyntax `ident :=
  ⟨declId.raw[0]⟩

/-! The native theorem's `ref` is also the anchor used by Lean's
    `goalsAccomplished` diagnostic.  Anchor it to the declaration identifier,
    rather than the whole generated command, so a multiline proof does not
    move the blue check away from the `#page theorem` line. -/
private def pageDeclarationSourceInfo
    (declId : TSyntax ``Lean.Parser.Command.declId) : SourceInfo :=
  SourceInfo.fromRef (pageDeclIdIdent declId).raw (canonical := true)

private def pageHelperDeclId (declId : TSyntax ``Lean.Parser.Command.declId)
    (helper : TSyntax `ident) : TSyntax ``Lean.Parser.Command.declId :=
  if declId.raw.isIdent then
    ⟨Syntax.node declId.raw.getHeadInfo ``Lean.Parser.Command.declId #[helper.raw, mkNullNode #[]]⟩
  else
    ⟨declId.raw.setArg 0 helper.raw⟩

private def pageDeclSigParts (declSig : TSyntax ``Lean.Parser.Command.declSig) :
    Syntax × Syntax :=
  Lean.Elab.expandDeclSig declSig.raw

private def pageSimpleBinders (declSig : TSyntax ``Lean.Parser.Command.declSig) :
    TSyntaxArray [`ident, `Lean.Parser.Term.hole, `Lean.Parser.Term.bracketedBinder] :=
  let (binders, _) := pageDeclSigParts declSig
  ⟨binders.getArgs.toList.map (⟨·⟩)⟩

private def pageSourceCode (source : Syntax) : CommandElabM String := do
  return String.Pos.Raw.extract (← getFileMap).source
    (source.getPos?.getD 0) (source.getTailPos?.getD (source.getPos?.getD 0))

private def resolvePageDeclarationName
    (modifiers : TSyntax ``Lean.Parser.Command.declModifiers)
    (declId : TSyntax ``Lean.Parser.Command.declId) : CommandElabM Name :=
  withoutModifyingEnv <| runTermElabM fun _ => do
    let modifiers ← elabModifiers modifiers
    return (← Term.expandDeclId (← getCurrNamespace) (← Term.getLevelNames)
      declId.raw modifiers).declName

private def commandMessages : CommandElabM MessageLog := do
  let state ← get
  let snapshotMessages := state.snapshotTasks.foldl
    (· ++ ·.get.getAll.foldl (· ++ ·.diagnostics.msgLog) .empty) .empty
  return state.messages ++ snapshotMessages

private def commitTheoremPageData (before : Environment) (declaration : Name)
    (kind : RecordedDeclarationKind) (ref : Syntax) (document : Json) (artifact : Artifact)
    (semantic : String) (stagedReferences : List RefInfo) (proofSource : Option Name) :
    CommandElabM Unit := do
  let citations := stagedReferences.filter (!·.isDependency)
  let dependencies ← withRef ref <| liftTermElabM <|
    registerDeclarationFacts before declaration kind citations proofSource
  let moduleName ← getMainModule
  let proofRef := proofOutputPath moduleName declaration
  let sorryAx ← match proofSource with
    | some source => do
        let axioms ← collectAxioms source
        pure (axioms.contains ``sorryAx)
    | none => do
        let axioms ← collectAxioms declaration
        pure (axioms.contains ``sorryAx)
  let component : Component := {
    kind := toString kind, declaration := some declaration
    value := json% {
      proof: $(resourceJson proofRef document.pretty "application/vnd.proofscript.proof+json"),
      sorryAx: $sorryAx } }
  let requests : InfoRequests := {
    decls := artifact.dependencies.push declaration
    scripts := artifact.bindings.map (·.contract.ruleId) }
  let (resourceEnv, _) := recordTextResource (← getEnv) "verso" "json" Verso.mediaType semantic
  let env ← match registerProofArtifact resourceEnv artifact with
    | .ok env => pure env
    | .error message => throwError message
  let env ← match registerProofDocument env artifact document with
    | .ok env => pure env
    | .error message => throwError message
  match addComponent env component requests with
  | .ok updated => setEnv updated
  | .error message => throwErrorAt ref message
  for reference in stagedReferences do stageTheoremRef reference
  for dependency in dependencies do stageTheoremRef dependency

/-- Capture actual proof locals before any tactic can rename or clear them. -/
elab "_record_theorem_statement" : tactic => withMainContext do
  let context ← captureTheoremContext
  setRecordingStatement {
    parameters := context.parameters, conditions := context.conditions,
    conclusion := ← captureExpression (← (← getMainGoal).getType) }

private def elabDeclaration (kind : RecordedDeclarationKind) (name helper : TSyntax `ident)
    (helperDeclId : TSyntax ``Lean.Parser.Command.declId)
    (binders : TSyntaxArray [`ident, `Lean.Parser.Term.hole, `Lean.Parser.Term.bracketedBinder])
    (declaration : Name) (source : Syntax) (type proof : TSyntax `term) : CommandElabM Unit := do
  let saved ← get
  let pageBuild ← pageBuild?
  modify fun state => { state with messages := {} }
  try
    let statements? ← match proof with
      | `(term| script $statements:scriptStmts) => pure (some statements)
      | `(term| by $_sequence:tacticSeq) => pure none
      | _ => pure none
    let helperName := resolveHelperName helper (← getCurrNamespace)
    let before ← getEnv
    if before.contains declaration || before.contains helperName then
      throwErrorAt name "declaration name is already in use"
    let check (body : TSyntax `term) : CommandElabM Unit := do
      -- `abbrev` keeps the checked proof as a definition while avoiding the
      -- `defProp` warning for this generated proposition-valued helper.
      elabCommand (← `(command| abbrev $helperDeclId $binders* : $type := $body))
      if (← get).messages.hasErrors then throwAbortCommand
      let some (.defnInfo definition) := (← getEnv).find? helperName
        | throwAbortCommand
      unless ← liftTermElabM <| Meta.isProp definition.type do throwAbortCommand
    let (prepared?, stagedReferences) ← withIsolatedTheoremRefs do
      if !pageBuild then do
        check proof
        pure (none : Option (Json × Artifact × String))
      else do
        let moduleName ← getMainModule
        let code ← pageSourceCode source
        let key : ArtifactKey := { owner := moduleName, kind := .proof, name := declaration }
        let path := (proofOutputPath moduleName declaration).toString
        let (document, artifact) ← match statements? with
          | none => withRecordingSession do
              let capture ← `(tactic| _record_theorem_statement)
              let body ← match proof with
                | `(term| by $sequence:tacticSeq) => pure sequence.raw
                | _ => pure (← `(tactic| exact $proof)).raw
              let wrapped : TSyntax ``tacticSeq := ⟨buildTacticSeq #[capture.raw, body]⟩
              check (← `(term| by $wrapped:tacticSeq))
              let document := codeOnlyProofJson moduleName code (← requireRecordingStatement)
              let expressions ← ofExcept <| document.getObjVal? "expressions"
              let dependencies ← ofExcept <| recordedDependencies (← getEnv) expressions document #[]
              let artifact : Artifact := {
                key, path, dependencies, declaration := some declaration, contentDigest := document.sha256 }
              pure (document, artifact)
          | some statements => withRecordingSession do
              let label := name.getId.toString
              pushRecordingTag label
              ensureBox label
              let tactics ← collectRecordTactics (scriptStmtsToArray statements)
              let capture ← `(tactic| _record_theorem_statement)
              let sequence : TSyntax ``tacticSeq := ⟨buildTacticSeq (#[capture.raw] ++ tactics)⟩
              check (← `(term| by $sequence:tacticSeq))
              let (document, artifact) ← recordedProofJson label code moduleName
                (artifactKey := some key) (path := path)
              pure (document, { artifact with declaration := some declaration })
        let semantic ← Verso.capture source declaration name code
        let document := document.setObjVal! "semanticCode"
          (textResourceDescriptor "verso" "json" Verso.mediaType semantic)
        pure (some (document, { artifact with contentDigest := document.sha256 }, semantic))
    let messages := (← get).messages
    if messages.hasErrors then throwAbortCommand
    if messages.reportedPlusUnreported.any (fun message => message.data.hasTag (· == `hasSorry)) then
      modifyEnv fun env => sorryProofsExt.modifyState env (·.insert helperName)
    if let some (document, artifact, semantic) := prepared? then
       commitTheoremPageData before declaration kind name document artifact semantic
          stagedReferences (some helperName)
    modify fun state => { state with messages := saved.messages ++ state.messages }
  catch error =>
    let failed := (← get).messages
    set saved
    if error.isRuntime then throw error
    -- A normal failed helper leaves diagnosis to the following native theorem.
    -- A semantic capture error has no preceding helper diagnostics and must fail.
    if pageBuild && !failed.hasErrors && !Lean.Elab.isAbortException error then throw error
    -- The native proof reports one error at the user's declaration, without leaking helper diagnostics.

private def elabLegacyPageDeclaration (target : PageDeclarationTarget)
    (source : Syntax) (helperDeclId : TSyntax ``Lean.Parser.Command.declId) :
    CommandElabM Unit := do
  let declaration ← resolvePageDeclarationName target.modifiers target.declId
  let name := pageDeclIdIdent target.declId
  let (_, type) := pageDeclSigParts target.declSig
  let binders := pageSimpleBinders target.declSig
  let type : TSyntax `term := ⟨type⟩
  let proof : TSyntax `term := ⟨target.declVal.raw[1]⟩
  allowHashCommandLint <| elabDeclaration target.kind name (pageDeclIdIdent helperDeclId)
    helperDeclId binders declaration source type proof

private def elabNativePageDeclarationCore (target : PageDeclarationTarget)
    (declaration : Name) (before : Environment) (source : Syntax) : CommandElabM Unit := do
  let name := pageDeclIdIdent target.declId
  let some (.thmInfo theoremInfo) := (← getEnv).find? declaration
    | throwErrorAt target.declId "native #page declaration did not produce a theorem"
  let code ← pageSourceCode source
  let moduleName ← getMainModule
  let key : ArtifactKey := { owner := moduleName, kind := .proof, name := declaration }
  let path := (proofOutputPath moduleName declaration).toString
  let (prepared, stagedReferences) ← withIsolatedTheoremRefs do
    withRecordingSession do
      liftTermElabM <| captureTheoremStatementFromType theoremInfo.type
      let document := codeOnlyProofJson moduleName code (← requireRecordingStatement)
      let expressions ← ofExcept <| document.getObjVal? "expressions"
      let dependencies ← ofExcept <| recordedDependencies (← getEnv) expressions document #[]
      let artifact : Artifact := {
        key, path, dependencies, declaration := some declaration, contentDigest := document.sha256 }
      pure (document, artifact)
  let (document, artifact) := prepared
  let semantic ← Verso.capture source declaration name code
  let document := document.setObjVal! "semanticCode"
    (textResourceDescriptor "verso" "json" Verso.mediaType semantic)
  commitTheoremPageData before declaration target.kind target.declId document
    { artifact with contentDigest := document.sha256 } semantic stagedReferences none

private def elabNativePageDeclaration (target : PageDeclarationTarget)
    (declaration : Name) (before : Environment) (source : Syntax) : CommandElabM Unit := do
  let saved ← get
  let savedEnv ← getEnv
  try
    elabNativePageDeclarationCore target declaration before source
  catch error =>
    let messages := ← commandMessages
    set { saved with messages }
    setEnv savedEnv
    throw error

elab "script_theorem_impl " source:term helper:declId modifiers:declModifiers name:declId sig:declSig
     value:declVal : command => do
  let target := mkPageDeclarationTarget .«theorem» modifiers name sig value
  elabLegacyPageDeclaration target source.raw helper

elab "script_lemma_impl " source:term helper:declId modifiers:declModifiers name:declId sig:declSig
     value:declVal : command => do
  let target := mkPageDeclarationTarget .«lemma» modifiers name sig value
  elabLegacyPageDeclaration target source.raw helper

elab "native_page_prepare " key:ident modifiers:declModifiers name:declId : command => do
  allowHashCommandLint do
    let declaration ← resolvePageDeclarationName modifiers name
    let before ← getEnv
    modifyEnv fun env => nativePageBeforeExt.modifyState env
      (·.insert key.getId (declaration, before))

elab "native_page_postprocess_theorem " key:ident source:term modifiers:declModifiers
     name:declId sig:declSig value:declVal : command => do
  let some (declaration, before) := (nativePageBeforeExt.getState (← getEnv)).find? key.getId
    | throwErrorAt name "native #page declaration has no preparation state"
  modifyEnv fun env => nativePageBeforeExt.modifyState env (·.erase key.getId)
  let target := mkPageDeclarationTarget .«theorem» modifiers name sig value
  elabNativePageDeclaration target declaration before source.raw

elab "native_page_postprocess_lemma " key:ident source:term modifiers:declModifiers name:declId sig:declSig
     value:declVal : command => do
  let some (declaration, before) := (nativePageBeforeExt.getState (← getEnv)).find? key.getId
    | throwErrorAt name "native #page declaration has no preparation state"
  modifyEnv fun env => nativePageBeforeExt.modifyState env (·.erase key.getId)
  let target := mkPageDeclarationTarget .«lemma» modifiers name sig value
  elabNativePageDeclaration target declaration before source.raw

private def elabNativePageDefinitionCore (target : PageDefinitionTarget)
    (declaration : Name) (before : Environment) (source : Syntax) : CommandElabM Unit := do
  unless !before.contains declaration do
    throwErrorAt target.declId "native #page definition declaration already existed"
  let some info := (← getEnv).find? declaration
    | throwErrorAt target.declId "native #page definition did not produce a definition"
  let (definitionType, definitionValue) ← match info with
    | .defnInfo info => pure (info.type, info.value)
    | .opaqueInfo info => pure (info.type, info.value)
    | _ => throwErrorAt target.declId "native #page definition did not produce a definition"
  let code ← pageSourceCode source
  let expressions ← liftTermElabM do
    let action := captureDefinitionExpressions declaration definitionType definitionValue
    (action { elaborator := .anonymous }).run' { goals := [] }
  let name := pageDeclIdIdent target.declId
  let semantic ← Verso.capture source declaration name code
  let value := expressions
    |>.setObjVal! "definitionProtocol" (toJson (1 : Nat))
    |>.setObjVal! "declaration" (toJson declaration)
    |>.setObjVal! "form" (toJson target.definitionForm)
    |>.setObjVal! "code" (toJson code)
    |>.setObjVal! "semanticCode"
      (textResourceDescriptor "verso" "json" Verso.mediaType semantic)
  let component : Component := {
    kind := "definition", declaration := some declaration, value }
  let requests : InfoRequests := { decls := #[declaration] }
  let (resourceEnv, _) := recordTextResource (← getEnv) "verso" "json"
    Verso.mediaType semantic
  match addComponent resourceEnv component requests with
  | .ok env => setEnv env
  | .error message => throwErrorAt target.declId message

private def elabNativePageDefinition (target : PageDefinitionTarget)
    (declaration : Name) (before : Environment) (source : Syntax) : CommandElabM Unit := do
  let saved ← get
  let savedEnv ← getEnv
  try
    elabNativePageDefinitionCore target declaration before source
  catch error =>
    let messages := ← commandMessages
    set { saved with messages }
    setEnv savedEnv
    throw error

elab "native_page_prepare_definition " key:ident modifiers:declModifiers name:declId : command => do
  allowHashCommandLint do
    let declaration ← resolvePageDeclarationName modifiers name
    let before ← getEnv
    modifyEnv fun env => nativePageBeforeExt.modifyState env
      (·.insert key.getId (declaration, before))

elab "native_page_postprocess_def " key:ident source:term modifiers:declModifiers
     name:declId sig:optDeclSig value:declVal : command => do
  let some (declaration, before) := (nativePageBeforeExt.getState (← getEnv)).find? key.getId
    | throwErrorAt name "native #page definition has no preparation state"
  modifyEnv fun env => nativePageBeforeExt.modifyState env (·.erase key.getId)
  let target := mkPageDefinitionTarget ProofScript.DefinitionForm.«def» modifiers name sig value
  elabNativePageDefinition target declaration before source.raw

elab "native_page_postprocess_abbrev " key:ident source:term modifiers:declModifiers
     name:declId sig:optDeclSig value:declVal : command => do
  let some (declaration, before) := (nativePageBeforeExt.getState (← getEnv)).find? key.getId
    | throwErrorAt name "native #page definition has no preparation state"
  modifyEnv fun env => nativePageBeforeExt.modifyState env (·.erase key.getId)
  let target := mkPageDefinitionTarget ProofScript.DefinitionForm.abbrev modifiers name sig value
  elabNativePageDefinition target declaration before source.raw

elab "scriptProof% " helper:ident " := " _proof:term : term <= expectedType => do
  let helperName := resolveHelperName helper (← getCurrNamespace)
  unless ((← getEnv).find? helperName).any (fun info => match info with
      | .defnInfo _ => true
      | _ => false) do
    throwError "proof unfinished"
  if (sorryProofsExt.getState (← getEnv)).contains helperName then
    logAt (← getRef) (.tagged `hasSorry m!"declaration uses 'sorry'")
      (severity := .information) (isSilent := true)
  let context ← getLCtx
  let mut value ← Meta.mkConstWithFreshMVarLevels helperName
  let mut used : FVarIdSet := {}
  while !(← Meta.isDefEq (← Meta.inferType value) expectedType) do
    let .forallE binderName binderType _ _ ← Meta.whnf (← Meta.inferType value)
      | throwError "proof unfinished"
    let findArgument (byName : Bool) := context.findDeclM? fun localDecl => do
      if used.contains localDecl.fvarId || (byName && localDecl.userName != binderName) then return none
      if ← Meta.isDefEq localDecl.type binderType then return some localDecl
      return none
    let argument? ← findArgument true
    let some argument ← if argument?.isSome then pure argument? else findArgument false
      | throwError "proof unfinished"
    used := used.insert argument.fvarId
    value := mkApp value argument.toExpr
  return value


/- Expose the native theorem through macro expansion so Lean's language server
   retains its declaration snapshots and goals-accomplished marker. -/
macro modifiers:declModifiers "#page" "theorem"
     name:declId sig:declSig value:declVal : command => do
  let target := mkPageDeclarationTarget .«theorem» modifiers name sig value
  let source : TSyntax `term := ⟨← getRef⟩
  if target.bodyKind != .script then
    let nameIdent := pageDeclIdIdent name
    let key := mkIdent <| ← Macro.addMacroScope (nameIdent.getId.appendBefore "pageNative_")
    let prepare ← `(command| native_page_prepare $key:ident $modifiers:declModifiers $name:declId)
    let implementation ← `(command| $modifiers:declModifiers theorem $name:declId
      $sig:declSig $value:declVal)
    let postprocess ← `(command| native_page_postprocess_theorem $key:ident $source:term $modifiers:declModifiers
      $name:declId $sig:declSig $value:declVal)
    let info := SourceInfo.fromRef (← getRef) (canonical := true)
    let declarationInfo := pageDeclarationSourceInfo name
    let prepare := prepare.raw.setInfo info
    let implementation := implementation.raw.setInfo declarationInfo
      |>.modifyArg 1 (·.setInfo declarationInfo)
    let postprocess := postprocess.raw.setInfo info
    return ⟨mkNullNode #[prepare, implementation, postprocess]⟩
  let nameIdent := pageDeclIdIdent name
  let helper := mkIdent <| ← Macro.addMacroScope (nameIdent.getId.appendBefore "scriptcheck_")
  let helperDeclId := pageHelperDeclId name helper
  let implementation ← `(command| script_theorem_impl $source:term $helperDeclId:declId
    $modifiers:declModifiers $name:declId $sig:declSig $value:declVal)
  let proof : TSyntax `term := ⟨value.raw[1]⟩
  let declaration ← `(command| $modifiers:declModifiers theorem $name:declId
    $sig:declSig := scriptProof% $helper:ident := $proof:term)
  let info := SourceInfo.fromRef (← getRef) (canonical := true)
  let declarationInfo := pageDeclarationSourceInfo name
  let implementation := implementation.raw.setInfo info
  let declaration := declaration.raw.setInfo declarationInfo
    |>.modifyArg 1 (·.setInfo declarationInfo)
  return ⟨mkNullNode #[implementation, declaration]⟩

macro modifiers:declModifiers "#page" "lemma"
    name:declId sig:declSig value:declVal : command => do
  let target := mkPageDeclarationTarget .«lemma» modifiers name sig value
  let source : TSyntax `term := ⟨← getRef⟩
  if target.bodyKind != .script then
    let nameIdent := pageDeclIdIdent name
    let key := mkIdent <| ← Macro.addMacroScope (nameIdent.getId.appendBefore "pageNative_")
    let prepare ← `(command| native_page_prepare $key:ident $modifiers:declModifiers $name:declId)
    let implementation ← `(command| $modifiers:declModifiers theorem $name:declId
      $sig:declSig $value:declVal)
    let postprocess ← `(command| native_page_postprocess_lemma $key:ident $source:term $modifiers:declModifiers
      $name:declId $sig:declSig $value:declVal)
    let info := SourceInfo.fromRef (← getRef) (canonical := true)
    let declarationInfo := pageDeclarationSourceInfo name
    let prepare := prepare.raw.setInfo info
    let implementation := implementation.raw.setInfo declarationInfo
      |>.modifyArg 1 (·.setInfo declarationInfo)
    let postprocess := postprocess.raw.setInfo info
    return ⟨mkNullNode #[prepare, implementation, postprocess]⟩
  let nameIdent := pageDeclIdIdent name
  let helper := mkIdent <| ← Macro.addMacroScope (nameIdent.getId.appendBefore "scriptcheck_")
  let helperDeclId := pageHelperDeclId name helper
  let implementation ← `(command| script_lemma_impl $source:term $helperDeclId:declId
    $modifiers:declModifiers $name:declId $sig:declSig $value:declVal)
  let proof : TSyntax `term := ⟨value.raw[1]⟩
  let declaration ← `(command| $modifiers:declModifiers theorem $name:declId
    $sig:declSig := scriptProof% $helper:ident := $proof:term)
  let info := SourceInfo.fromRef (← getRef) (canonical := true)
  let declarationInfo := pageDeclarationSourceInfo name
  let implementation := implementation.raw.setInfo info
  let declaration := declaration.raw.setInfo declarationInfo
    |>.modifyArg 1 (·.setInfo declarationInfo)
  return ⟨mkNullNode #[implementation, declaration]⟩

macro modifiers:declModifiers "#page" "def"
    name:declId sig:optDeclSig value:declVal derivingStx:optDefDeriving : command => do
  let nameIdent := pageDeclIdIdent name
  let source : TSyntax `term := ⟨← getRef⟩
  let key := mkIdent <| ← Macro.addMacroScope (nameIdent.getId.appendBefore "pageDefinition_")
  let prepare ← `(command| native_page_prepare_definition $key:ident
    $modifiers:declModifiers $name:declId)
  let implementation ← `(command| $modifiers:declModifiers def $name:declId
    $sig:optDeclSig $value:declVal)
  let implementation := implementation.raw.setArg 1
    ((implementation.raw[1]).setArg 4 derivingStx.raw)
  let postprocess ← `(command| native_page_postprocess_def $key:ident $source:term
    $modifiers:declModifiers $name:declId $sig:optDeclSig $value:declVal)
  let info := SourceInfo.fromRef (← getRef) (canonical := true)
  let prepare := prepare.raw.setInfo info
  let implementation := implementation.setInfo info |>.modifyArg 1 (·.setInfo info)
  let postprocess := postprocess.raw.setInfo info
  return ⟨mkNullNode #[prepare, implementation, postprocess]⟩

macro modifiers:declModifiers "#page" "abbrev"
    name:declId sig:optDeclSig value:declVal : command => do
  let nameIdent := pageDeclIdIdent name
  let source : TSyntax `term := ⟨← getRef⟩
  let key := mkIdent <| ← Macro.addMacroScope (nameIdent.getId.appendBefore "pageDefinition_")
  let prepare ← `(command| native_page_prepare_definition $key:ident
    $modifiers:declModifiers $name:declId)
  let implementation ← `(command| $modifiers:declModifiers abbrev $name:declId
    $sig:optDeclSig $value:declVal)
  let postprocess ← `(command| native_page_postprocess_abbrev $key:ident $source:term
    $modifiers:declModifiers $name:declId $sig:optDeclSig $value:declVal)
  let info := SourceInfo.fromRef (← getRef) (canonical := true)
  let prepare := prepare.raw.setInfo info
  let implementation := implementation.raw.setInfo info |>.modifyArg 1 (·.setInfo info)
  let postprocess := postprocess.raw.setInfo info
  return ⟨mkNullNode #[prepare, implementation, postprocess]⟩

end ProofScript
