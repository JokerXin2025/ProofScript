import ProofScript.Script.Script
import ProofScript.Output.Path
import ProofScript.Output.Proof
import ProofScript.Page.Core
import ProofScript.Output.DeclarationFacts
import ProofScript.Core.BuildMode
import ProofScript.Verso.Capture
import ProofScript.Page.Component.Basic

open Lean Parser Elab Command Tactic


-- #page elab {

namespace ProofScript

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


/-! Native page declarations are expanded into three commands: a small
    preparation command, the actual native `theorem` command, and a page
    post-processing command.  The preparation command preserves the
    environment that existed before the native declaration, since the
    post-processing command runs after Lean has added the theorem.  Entries
    are keyed by the written declaration name, which both commands receive
    unchanged. -/
private initialize nativePageBeforeExt : EnvExtension (NameMap (Name × Environment)) ←
  registerEnvExtension (pure {}) (asyncMode := .sync)

private structure PageDeclarationTarget where
  kind      : RecordedDeclarationKind
  modifiers : TSyntax ``Lean.Parser.Command.declModifiers
  declId    : TSyntax ``Lean.Parser.Command.declId
  declSig   : TSyntax ``Lean.Parser.Command.declSig
  declVal   : TSyntax ``Lean.Parser.Command.declVal

private partial def hasScriptAtom (stx : Syntax) : Bool :=
  (stx.isAtom && stx.getAtomVal == "script") || stx.getArgs.any hasScriptAtom

/-! The page declaration parser keeps the complete native declaration syntax
    together.  Only an explicit `:= script ...` body uses the helper and
    recorder path; every other declaration is handed to Lean's native
    declaration elaborator. -/
private def isScriptBody (value : TSyntax ``Lean.Parser.Command.declVal) : Bool :=
  value.raw.isOfKind ``Lean.Parser.Command.declValSimple && hasScriptAtom value.raw[1]

/-! The `theorem`/`lemma` keyword reaches the elaborators as a token node. -/
private def pageKind (kind : Syntax) : RecordedDeclarationKind :=
  if kind.isOfKind `token.lemma then .«lemma» else .«theorem»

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

private def pageSourceCode (source : Syntax) : String :=
  ((source.getSubstring? (withLeading := false) (withTrailing := false)).map toString).getD ""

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

open scoped InfoJson in
private structure TheoremComponent where
  declaration : Name
  proof : Json
  sorryAx : Bool
deriving ToJson

private def commitTheoremPageData (before : Environment) (declaration : Name)
    (kind : RecordedDeclarationKind) (ref source : Syntax) (document : Json) (artifact : Artifact)
    (semantic : String) (stagedReferences : List RefInfo)
    (proofSource : Option Name) :
    CommandElabM Unit := do
  let citations := stagedReferences.filter (!·.isDependency)
  let dependencies ← withRef ref <| liftTermElabM <|
    registerDeclarationFacts before declaration kind citations proofSource
  let moduleName ← getMainModule
  let proofRef := proofOutputPath moduleName declaration
  let axioms ← collectAxioms (proofSource.getD declaration)
  let component : TheoremComponent := {
    declaration
    proof := resourceJson proofRef document.pretty "application/vnd.proofscript.proof+json"
    sorryAx := axioms.contains ``sorryAx }
  let requests : InfoRequests := {
    decls := artifact.dependencies.push declaration
    scripts := artifact.bindings.map (·.contract.ruleId) }
  let (resourceEnv, _) := recordTextResource (← getEnv) "verso" "json" Verso.mediaType semantic
  let env ← ofExcept <| registerProofArtifact resourceEnv artifact
  let env ← ofExcept <| registerProofDocument env artifact document
  setEnv env
  letI : PageComponentScope := { kind := toString kind, label := none, lang := .en }
  withRef source <| commitPageComponent (toJson component) requests
  for reference in stagedReferences do stageTheoremRef reference
  for dependency in dependencies do stageTheoremRef dependency

/-- Capture actual proof locals before any tactic can rename or clear them. -/
elab "_record_theorem_statement" : tactic => withMainContext do
  let context ← captureTheoremContext
  setRecordingStatement {
    parameters := context.parameters, conditions := context.conditions,
    conclusion := ← captureExpression (← (← getMainGoal).getType) }

private def proofArtifactKey (moduleName declaration : Name) : ArtifactKey :=
  { owner := moduleName, kind := .proof, name := declaration }

private def proofArtifactPath (moduleName declaration : Name) : String :=
  (proofOutputPath moduleName declaration).toString

/-- Native proofs have no recorded steps, so their artifact comes from the code and statement alone. -/
private def codeOnlyProofArtifact (declaration : Name) (code : String) :
    CommandElabM (Json × Artifact) := do
  let moduleName ← getMainModule
  let document := codeOnlyProofJson moduleName code (← requireRecordingStatement)
  let expressions ← ofExcept <| document.getObjVal? "expressions"
  let dependencies ← ofExcept <| recordedDependencies (← getEnv) expressions document #[]
  let artifact : Artifact := {
    key := proofArtifactKey moduleName declaration, path := proofArtifactPath moduleName declaration,
    dependencies, declaration := some declaration, contentDigest := document.sha256 }
  return (document, artifact)

private def attachSemanticCode (source : Syntax) (declaration : Name) (name : TSyntax `ident)
    (code : String) (document : Json) (artifact : Artifact) :
    CommandElabM (Json × Artifact × String) := do
  let semantic ← Verso.capture source declaration name code
  let document := document.setObjVal! "semanticCode"
    (textResourceDescriptor "verso" "json" Verso.mediaType semantic)
  return (document, { artifact with contentDigest := document.sha256 }, semantic)

private def elabDeclaration (kind : RecordedDeclarationKind) (name : TSyntax `ident)
    (helperDeclId : TSyntax ``Lean.Parser.Command.declId)
    (binders : TSyntaxArray [`ident, `Lean.Parser.Term.hole, `Lean.Parser.Term.bracketedBinder])
    (declaration : Name) (source : Syntax) (type proof : TSyntax `term) : CommandElabM Unit := do
  let saved ← get
  let pageBuild ← pageBuild?
  modify fun state => { state with messages := {} }
  try
    let statements? ← match proof with
      | `(term| script $statements:scriptStmts) => pure (some statements)
      | _ => pure none
    let helperName := resolveHelperName (pageDeclIdIdent helperDeclId) (← getCurrNamespace)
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
        let code := pageSourceCode source
        let (document, artifact) ← match statements? with
          | none => withRecordingSession do
              let capture ← `(tactic| _record_theorem_statement)
              let body ← match proof with
                | `(term| by $sequence:tacticSeq) => pure sequence.raw
                | _ => pure (← `(tactic| exact $proof)).raw
              let wrapped : TSyntax ``tacticSeq := ⟨buildTacticSeq #[capture.raw, body]⟩
              check (← `(term| by $wrapped:tacticSeq))
              codeOnlyProofArtifact declaration code
          | some statements => withRecordingSession do
              let label := name.getId.toString
              pushRecordingTag label
              ensureBox label
              let tactics ← collectRecordTactics (scriptStmtsToArray statements)
              let capture ← `(tactic| _record_theorem_statement)
              let sequence : TSyntax ``tacticSeq := ⟨buildTacticSeq (#[capture.raw] ++ tactics)⟩
              check (← `(term| by $sequence:tacticSeq))
              let (document, artifact) ← recordedProofJson label code moduleName
                (artifactKey := some (proofArtifactKey moduleName declaration))
                (path := proofArtifactPath moduleName declaration)
              pure (document, { artifact with declaration := some declaration })
        pure (some (← attachSemanticCode source declaration name code document artifact))
    let messages := (← get).messages
    if messages.hasErrors then throwAbortCommand
    if let some (document, artifact, semantic) := prepared? then
       commitTheoremPageData before declaration kind name source document artifact semantic
          stagedReferences (some helperName)
    modify fun state => { state with messages := saved.messages ++ state.messages }
  catch error =>
    let failed := (← get).messages
    set saved
    if error.isRuntime then throw error
    -- A failed helper's own errors are kept so the script's failing step is visible.
    -- The following native theorem then reports that its proof is unfinished.
    if failed.hasErrors then modify fun state => { state with messages := state.messages ++ failed }
    -- A semantic capture error has no preceding helper diagnostics and must fail.
    if pageBuild && !failed.hasErrors && !Lean.Elab.isAbortException error then throw error

private def elabLegacyPageDeclaration (target : PageDeclarationTarget)
    (source : Syntax) (helperDeclId : TSyntax ``Lean.Parser.Command.declId) :
    CommandElabM Unit := do
  let declaration ← resolvePageDeclarationName target.modifiers target.declId
  let name := pageDeclIdIdent target.declId
  let (binders, type) := expandDeclSig target.declSig.raw
  let binders := ⟨binders.getArgs.toList.map (⟨·⟩)⟩
  let type : TSyntax `term := ⟨type⟩
  let proof : TSyntax `term := ⟨target.declVal.raw[1]⟩
  allowHashCommandLint <| elabDeclaration target.kind name helperDeclId binders
    declaration source type proof

private def elabNativePageDeclarationCore (target : PageDeclarationTarget)
    (declaration : Name) (before : Environment) (source : Syntax) : CommandElabM Unit := do
  let name := pageDeclIdIdent target.declId
  let some (.thmInfo theoremInfo) := (← getEnv).find? declaration
    | throwErrorAt target.declId "native #page declaration did not produce a theorem"
  unless ← pageBuild? do return
  let code := pageSourceCode source
  let ((document, artifact), stagedReferences) ← withIsolatedTheoremRefs do
    withRecordingSession do
      liftTermElabM <| captureTheoremStatementFromType theoremInfo.type
      codeOnlyProofArtifact declaration code
  let (document, artifact, semantic) ←
    attachSemanticCode source declaration name code document artifact
  commitTheoremPageData before declaration target.kind target.declId source document artifact semantic
    stagedReferences none

private def elabNativePageDeclaration (target : PageDeclarationTarget)
    (declaration : Name) (before : Environment) (source : Syntax) : CommandElabM Unit := do
  let saved ← get
  if (← commandMessages).hasErrors then
    setEnv before
    return
  try
    elabNativePageDeclarationCore target declaration before source
  catch error =>
    let messages := ← commandMessages
    set { saved with messages }
    setEnv before
    throw error

elab "script_page_impl " kind:("theorem" <|> "lemma") source:term helper:declId
    modifiers:declModifiers name:declId sig:declSig value:declVal : command => do
  let target : PageDeclarationTarget :=
    { kind := pageKind kind.raw, modifiers, declId := name, declSig := sig, declVal := value }
  elabLegacyPageDeclaration target source.raw helper

elab "native_page_prepare " modifiers:declModifiers name:declId : command => do
  allowHashCommandLint do
    let declaration ← resolvePageDeclarationName modifiers name
    let before ← getEnv
    modifyEnv fun env => nativePageBeforeExt.modifyState env
      (·.insert (pageDeclIdIdent name).getId (declaration, before))

elab "native_page_postprocess " kind:("theorem" <|> "lemma") source:term modifiers:declModifiers
    name:declId sig:declSig value:declVal : command => do
  let key := (pageDeclIdIdent name).getId
  let some (declaration, before) := (nativePageBeforeExt.getState (← getEnv)).find? key
    | throwErrorAt name "native #page declaration has no preparation state"
  modifyEnv fun env => nativePageBeforeExt.modifyState env (·.erase key)
  let target : PageDeclarationTarget :=
    { kind := pageKind kind.raw, modifiers, declId := name, declSig := sig, declVal := value }
  elabNativePageDeclaration target declaration before source.raw

elab "scriptProof% " helper:ident " := " _proof:term : term <= expectedType => do
  let helperName := resolveHelperName helper (← getCurrNamespace)
  unless ((← getEnv).find? helperName).any (fun info => match info with
      | .defnInfo _ => true
      | _ => false) do
    throwError "proof unfinished"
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


/-! Mirrors `expandDeclId` for the names a page declaration declares.  Checking
    here reports a clash once at the declaration name, before the expanded
    commands run. -/
private def pageDeclarationFullName (currentNamespace declName : Name) : Name :=
  if declName.components.headD .anonymous == `_root_ then
    declName.components.tail.foldl Name.append Name.anonymous
  else currentNamespace ++ declName

/- Expose the native theorem through macro expansion so Lean's language server
   retains its declaration snapshots and goals-accomplished marker. -/
macro modifiers:declModifiers "#page" kind:("theorem" <|> "lemma")
    name:declId sig:declSig value:declVal : command => do
  let fullName := pageDeclarationFullName (← Macro.getCurrNamespace) (pageDeclIdIdent name).getId
  if ← Macro.hasDecl fullName then
    Macro.throwErrorAt name.raw "declaration name is already in use"
  let source : TSyntax `term := ⟨← getRef⟩
  let kindToken : TSyntax [`token.theorem, `token.lemma] := ⟨kind.raw⟩
  let info := SourceInfo.fromRef (← getRef) (canonical := true)
  let declarationInfo := pageDeclarationSourceInfo name
  if !isScriptBody value then
    let prepare ← `(command| native_page_prepare $modifiers:declModifiers $name:declId)
    let implementation ← `(command| $modifiers:declModifiers theorem $name:declId
      $sig:declSig $value:declVal)
    let postprocess ← `(command| native_page_postprocess $kindToken $source:term
      $modifiers:declModifiers $name:declId $sig:declSig $value:declVal)
    let prepare := prepare.raw.setInfo info
    let implementation := implementation.raw.setInfo declarationInfo
      |>.modifyArg 1 (·.setInfo declarationInfo)
    let postprocess := postprocess.raw.setInfo info
    return ⟨mkNullNode #[prepare, implementation, postprocess]⟩
  let nameIdent := pageDeclIdIdent name
  let helper := mkIdent <| ← Macro.addMacroScope (nameIdent.getId.appendBefore "scriptcheck_")
  let helperDeclId := pageHelperDeclId name helper
  let implementation ← `(command| script_page_impl $kindToken $source:term $helperDeclId:declId
    $modifiers:declModifiers $name:declId $sig:declSig $value:declVal)
  let proof : TSyntax `term := ⟨value.raw[1]⟩
  let declaration ← `(command| $modifiers:declModifiers theorem $name:declId
    $sig:declSig := scriptProof% $helper:ident := $proof:term)
  let implementation := implementation.raw.setInfo info
  let declaration := declaration.raw.setInfo declarationInfo
    |>.modifyArg 1 (·.setInfo declarationInfo)
  return ⟨mkNullNode #[implementation, declaration]⟩

end ProofScript

-- }
