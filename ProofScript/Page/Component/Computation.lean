import ProofScript.Page.I18n
import ProofScript.Output.Path
import ProofScript.Core.EncodingM
import ProofScript.Core.ModuleExtensionEntries
import ProofScript.Script.Expression
import ProofScript.Page.Component.Basic

open Lean System
open Lean.Elab.Command (CommandElabM liftCoreM liftIO liftTermElabM)

open Lean Elab Tactic ProofScript in section

/-- Read computation provenance in the declaration's current context. The function
    and implementation retain native expressions independently of proof sessions
    and execution bundles. -/
def captureComputationFunction (declaration : Name)
    (implementation : Expr) : TacticM (Expr × Expr) := do
  try
    withoutModifyingState' <| Term.withoutErrToSorry <| withoutRecover do
      let expression ← captureExpression (← mkConstWithLevelParams declaration)
      let implementation ← captureExpression implementation
      return (expression, implementation)
  catch ex =>
    let message ← ex.toMessageData.toString
    throwError "failed to capture computation function `{declaration}`: {message}"

/-- Export one complete function owner without querying Lean. Both expressions
    share its node table. -/
def encodeComputationFunction (declaration : Name) (type : String)
    (expression implementation : Expr) : Except String Json :=
  return withEncodedExprs do
    let expression ← encodeExpr expression
    let implementation ← encodeExpr implementation
    return [("declaration", toJson declaration.toString),
      ("type", toJson type), ("expression", expression),
      ("implementation", implementation)]

end

namespace ProofScript.Computation

private def success (value : Json) := json% { ok: true, value: $value }

private def failure (code message : String) := json% {
  ok: false,
  "error": { code: $code, message: $message }
}

/-- Executes a typed pure function through a JSON string wrapper. -/
def invokeJson [FromJson α] [ToJson β]
    (f : α → Except String β) (input : String) : String :=
  let result := do
    let json ← Json.parse input |>.mapError fun error => failure "invalid-json" error
    let request ← fromJson? json |>.mapError fun error => failure "invalid-input" error
    let response ← f request |>.mapError fun error => failure "computation-error" error
    return success (toJson response)
  Json.compress <| match result with
    | .ok response => response
    | .error error => error


structure EntryType where
  input : String
  output : String
  errorMode : String
deriving ToJson

structure PendingEntry where
  bundleId : String
  entry : String
  wrapper : String
  module : String
  functionType : EntryType
deriving ToJson

def pendingEntryPath (moduleName declaration : String) : FilePath :=
  let modulePath := String.intercalate "/" <| moduleName.splitOn "."
  let declarationPath := String.intercalate "/" <| declaration.splitOn "."
  outputRoot / "computations" / "pending" /
    FilePath.mk modulePath / s!"{declarationPath}.json"

initialize pendingEntryExt : SimplePersistentEnvExtension PendingEntry Unit ←
  registerSimplePersistentEnvExtension {
    name := `ProofScript.pendingComputations
    addEntryFn := fun _ _ => ()
    addImportedFn := fun _ => () }

def modulePendingEntries (env : Environment) (owner : Name) : Array PendingEntry :=
  moduleExtensionEntries pendingEntryExt env owner

def recordPendingEntry (env : Environment) (entry : PendingEntry) : Environment × FilePath := Id.run do
  let reference := pendingEntryPath entry.module entry.entry
  return (pendingEntryExt.addEntry env entry, reference)


end ProofScript.Computation


namespace ProofScript


/-- Frozen provenance for the Lean declaration backing an interactive computation.
    Complete JSON export goes through `encode`, which exports its independent expression graph. -/
structure ComputationFunction where
  declaration : Name
  type : String
  expression : Expr
  implementation : Expr

/-- Encode frozen provenance without consulting the declaration again. -/
def ComputationFunction.encode (function : ComputationFunction) : Except String Json :=
  encodeComputationFunction function.declaration function.type
    function.expression function.implementation

structure ComputationExecution where
  backend : String := "wasm"
  status : String := "pending"
  bundleId : String
  entry : String
  wrapper : String
  manifest : String
deriving ToJson

/--
Page-level contract for an interactive computation.

`payload` is interpreted by the named renderer. ProofScript additionally exports a
structured Lean expression as provenance and an intermediate artifact; it is not a
browser execution ABI. Renderers should select an execution backend by `renderer`.
-/
structure ComputationComponent where
  title? : Option String := none
  renderer : String
  function : ComputationFunction
  execution : ComputationExecution
  payload : Json

def ComputationComponent.encode (component : ComputationComponent) : Except String Json := do
  let function ← component.function.encode
  return Json.mkObj <|
    Json.opt "title" component.title? ++ [
      ("renderer", toJson component.renderer), ("function", function),
      ("execution", toJson component.execution), ("payload", component.payload)]

/-- The left half of a computation: its declaration names the requested Info, and its component is
    the encoded value without the title. -/
structure ComputationLeft where
  declaration : Name
  component : Json
deriving Inhabited, ToJson, FromJson

private structure FunctionShape where
  input : Expr
  output : Expr
  errorMode : String

private def functionShape (stx : Syntax) (info : ConstantInfo) : CommandElabM FunctionShape :=
  liftTermElabM do
    unless info.levelParams.isEmpty do
      throwErrorAt stx "#page computation does not yet support universe-polymorphic entry functions"
    let type ← Meta.whnf info.type
    let .forallE _ input result binderInfo := type
      | throwErrorAt stx "#page computation requires a function with exactly one explicit argument"
    unless binderInfo == .default do
      throwErrorAt stx "#page computation requires an explicit input argument"
    if result.hasLooseBVars then
      throwErrorAt stx "#page computation does not support dependent output types"
    let result ← Meta.whnf result
    match result with
    | .forallE .. =>
        throwErrorAt stx "#page computation requires a function with exactly one explicit argument"
    | _ => pure ()
    let (output, errorMode) ←
      match result with
      | .app (.app (.const ``Except _) errorType) output =>
          unless ← Meta.isDefEq errorType (mkConst ``String ) do
            throwErrorAt stx "#page computation requires Except String as its error type"
          pure (output, "except")
      | output => pure (output, "pure")
    discard <| Meta.synthInstance (← Meta.mkAppM ``FromJson #[input])
    discard <| Meta.synthInstance (← Meta.mkAppM ``ToJson #[output])
    return { input, output, errorMode }

private def wrapperName (declaration : Name) : Name :=
  declaration.getPrefix ++ Name.str .anonymous s!"__proofScript_{declaration.getString!}"

private def addWrapper (declaration : Name) (shape : FunctionShape)
    : CommandElabM Name := do
  let name := wrapperName declaration
  let functionIdent := mkIdent declaration
  let term ← if shape.errorMode == "except" then
    `(fun input : String =>
        Computation.invokeJson $functionIdent input)
  else
    `(fun input : String =>
        Computation.invokeJson
          (fun request => Except.ok ($functionIdent request)) input)
  let wrapperType := .forallE `input (mkConst ``String) (mkConst ``String) .default
  let value ← liftTermElabM do
    let value ← Lean.Elab.Term.elabTerm term (some wrapperType)
    Lean.Elab.Term.synthesizeSyntheticMVarsNoPostponing
    instantiateMVars value
  let env ← getEnv
  if env.contains name then
    let existing := env.constants.find! name
    let existingValue ← match existing with
      | .defnInfo info => pure info.value
      | .opaqueInfo info => pure info.value
      | _ => throwError s!"generated computation wrapper name '{name}' is already used"
    let compatible ← liftTermElabM do
      Meta.isDefEq existing.type wrapperType <&&> Meta.isDefEq existingValue value
    unless compatible do
      throwError s!"generated computation wrapper name '{name}' collides with an existing declaration"
  else
    liftCoreM <| addAndCompile <| .defnDecl {
      name
      levelParams := []
      type := wrapperType
      value
      hints := .opaque
      safety := .safe
    }
  return name

private def parseJsonAt (stx : Syntax) (source : String) : CommandElabM Json :=
  match Json.parse source with
  | .ok value => pure value
  | .error message => throwErrorAt stx s!"invalid #page computation payload JSON: {message}"

private def resolveComputationDeclaration (stx : Syntax) (name : Name) : CommandElabM Name := do
  let env ← getEnv
  let candidates := ((← getCurrNamespace) ++ name) :: (← getOpenDecls).filterMap fun
    | .simple ns _ => some (ns ++ name)
    | .explicit ns alias => if alias == name then some ns else none
  let candidates := candidates ++ [name]
  let some resolved := candidates.find? env.contains
    | throwErrorAt stx s!"unknown Lean declaration '{name}'"
  return resolved

/-- The left half of a computation: resolves and checks the function, records its pending entry
    and returns the encoded component without its title. -/
private def computationLeft (rendererStx : TSyntax `str)
                            (functionStx : TSyntax `ident)
                            (payloadStx : TSyntax `str)
                            : CommandElabM ComputationLeft := do
  let declaration ← resolveComputationDeclaration functionStx.raw functionStx.getId
  Elab.addConstInfo functionStx.raw declaration
  let env ← getEnv
  let info := env.constants.find! declaration
  let implementation ← match info with
    | .defnInfo value => pure value.value
    | .opaqueInfo value => pure value.value
    | _ => throwErrorAt functionStx s!"#page computation requires a definition with an implementation; '{declaration}' is not executable"
  let type ← liftTermElabM do
    return toString (← Meta.ppExpr info.type)
  let (expression, implementation) ← liftTermElabM do
    let action := captureComputationFunction declaration implementation
    (action { elaborator := .anonymous }).run' { goals := [] }
  let payload ← parseJsonAt payloadStx.raw payloadStx.getString
  let shape ← functionShape functionStx.raw info
  let wrapper ← addWrapper declaration shape
  let moduleName ← getMainModule
  let bundleId := moduleName.toString
  let inputType ← liftTermElabM <| toString <$> Meta.ppExpr shape.input
  let outputType ← liftTermElabM <| toString <$> Meta.ppExpr shape.output
  let pending : Computation.PendingEntry := {
    bundleId
    entry := declaration.toString
    wrapper := wrapper.toString
    module := moduleName.toString
    functionType := { input := inputType, output := outputType, errorMode := shape.errorMode }
  }
  let manifest := Computation.pendingEntryPath pending.module pending.entry
  let value : ComputationComponent := {
    renderer := rendererStx.getString
    function := {
      declaration, type, expression, implementation }
    execution := {
      bundleId
      entry := declaration.toString
      wrapper := wrapper.toString
      manifest := manifest.toString
    }
    payload
  }
  let encoded ← ofExcept <| value.encode
  -- If validation fails, neither the pending task nor its component reaches the environment.
  let (env, _) := Computation.recordPendingEntry (← getEnv) pending
  setEnv env
  return { declaration, component := encoded }

/--
Adds an interactive computation backed by a Lean declaration.

The final JSON string is a renderer-specific manifest. Keeping execution
behind a named renderer avoids treating Lean compiler internals as a stable web ABI.
-/
syntax computationFieldValue := str <|> ident
syntax computationField := ident " := " computationFieldValue

private def annotateComputationFields (fields : Array (TSyntax ``computationField))
    : CommandElabM Unit := do
  for field in fields do
    match field with
    | `(computationField| $key:ident := $_value:computationFieldValue) =>
        match key.getId with
        | `renderer => Elab.addConstInfo key.raw ``ComputationComponent.renderer
        | `function => Elab.addConstInfo key.raw ``ComputationComponent.function
        | `payload => Elab.addConstInfo key.raw ``ComputationComponent.payload
        | _ => pure ()
    | _ => pure ()

private def annotateComputationFunction (fields : Array (TSyntax ``computationField))
    : CommandElabM Unit := do
  -- Skipped page payloads remain unchecked, while existing function names
  -- still participate in editor navigation and reference highlighting.
  for field in fields do
    match field with
    | `(computationField| $key:ident := $value:computationFieldValue) =>
        if key.getId == `function then
          if let `(computationFieldValue| $functionStx:ident) := value then
            try
              let declaration ← resolveComputationDeclaration functionStx.raw functionStx.getId
              Elab.addConstInfo functionStx.raw declaration
            catch error =>
              if error.isInterrupt || error.isMaxHeartbeat || error.isMaxRecDepth then
                throw error
    | _ => pure ()

private def parseComputationFields (fields : Array (TSyntax ``computationField)) :
    CommandElabM (TSyntax `str × TSyntax `ident × TSyntax `str) := do
  let mut renderer : Option (TSyntax `str) := none
  let mut function : Option (TSyntax `ident) := none
  let mut payload : Option (TSyntax `str) := none
  let mut assigned : List String := []
  for field in fields do
    match field with
    | `(computationField| $key:ident := $value:computationFieldValue) =>
        let name := key.getId.toString
        unless ["renderer", "function", "payload"].contains name do
          throwErrorAt key m!"unknown #page computation field `{name}`"
        if assigned.contains name then
          throwErrorAt key m!"duplicate #page computation field `{name}`"
        assigned := name :: assigned
        if name == "function" then
          match value with
          | `(computationFieldValue| $item:ident) => function := some item
          | _ => throwErrorAt value "invalid value for #page computation field `function`"
        else
          match value with
          | `(computationFieldValue| $item:str) =>
              if name == "renderer" then renderer := some item else payload := some item
          | _ => throwErrorAt value m!"invalid value for #page computation field `{name}`"
    | _ => throwErrorAt field "invalid #page computation field"
  let some rendererStx := renderer | throwError "#page computation requires renderer"
  let some functionStx := function | throwError "#page computation requires function"
  let some payloadStx := payload | throwError "#page computation requires payload"
  return (rendererStx, functionStx, payloadStx)

/-- A computation over a Lean function. Its optional title is translatable; the function, renderer
    and payload are fixed by the page. -/
page_component "computation" &"computation" "{" fields:computationField,* "}" : titleOpt?:componentTitleOpt
  left ComputationLeft := do
    annotateComputationFields fields
    unless ← pageBuild? do
      annotateComputationFunction fields
      return default
    let (rendererStx, functionStx, payloadStx) ← parseComputationFields fields
    computationLeft rendererStx functionStx payloadStx
  build := do
    when_page_build
      let value := match optionalComponentTitle titleOpt?.raw with
        | some title => left.component.setObjVal! "title" (toJson title)
        | none => left.component
      commitPageComponent value ({ decls := #[left.declaration] } : InfoRequests)

end ProofScript
