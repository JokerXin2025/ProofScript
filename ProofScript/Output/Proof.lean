/-
    ProofScript.Output.Proof
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import ProofScript.Output.Dependencies
import ProofScript.Script.Recording.State
import ProofScript.Core.RecordedValueEncoding

open Lean

namespace ProofScript

/-- Actual invocation positions come only from structured proof data. Plain
    metadata cannot manufacture a child invocation or a binding obligation. -/
private partial def structuredStepPaths (steps : Array RecordedProofStep) (parent : JsonPath) :
    Array JsonPath := Id.run do
  let mut paths := #[]
  for index in [:steps.size] do
    let step := steps[index]!
    let path := parent.push (.index index)
    paths := paths.push path
    for branchIndex in [:step.branches.size] do
      paths := paths ++ structuredStepPaths step.branches[branchIndex]!.proof
        (path ++ #[.key "$branches", .index branchIndex, .key "proof"])
  return paths

/-- Assemble one graph owner from separately encoded, typed fields. -/
private def encodeDocument := encodeExpressionDocument

private def encodeStatement (statement : RecordedTheoremStatement)
    (path : JsonPath) : EncodingM Json := do
  let conclusion ← encodeNativeExpression statement.conclusion (path.push (.key "conclusion"))
  let conditions ← statement.conditions.zipIdx.mapM fun (condition, index) =>
    encodeNativeExpression condition (path ++ #[.key "conditions", .index index])
  let parameters ← statement.parameters.zipIdx.mapM fun (parameter, index) => do
    let root := path ++ #[.key "parameters", .index index]
    let type ← encodeNativeExpression parameter.typeExpr (root.push (.key "type"))
    let variableRef ← encodeNativeExpression parameter.variableExpr (root.push (.key "variable"))
    return Json.mkObj [("variable", variableRef), ("type", type),
      ("instance", toJson parameter.isInstance)]
  return Json.mkObj [("parameters", .arr parameters), ("conditions", .arr conditions),
    ("conclusion", conclusion)]

private def encodeContext (context : RecordedTheoremContext)
    (path : JsonPath) : EncodingM Json := do
  let conditions ← context.conditions.zipIdx.mapM fun (condition, index) =>
    encodeNativeExpression condition (path ++ #[.key "conditions", .index index])
  let parameters ← context.parameters.zipIdx.mapM fun (parameter, index) => do
    let root := path ++ #[.key "parameters", .index index]
    let type ← encodeNativeExpression parameter.typeExpr (root.push (.key "type"))
    let variableRef ← encodeNativeExpression parameter.variableExpr (root.push (.key "variable"))
    return Json.mkObj [("variable", variableRef), ("type", type),
      ("instance", toJson parameter.isInstance)]
  return Json.mkObj [("parameters", .arr parameters), ("conditions", .arr conditions)]

private partial def encodeProofSteps (steps : Array RecordedProofStep)
    (path : JsonPath) : EncodingM Json := do
  let items ← steps.zipIdx.mapM fun (step, index) => do
    let root := path.push (.index index)
    -- Interleave structural branches with recorder fields by key so expression
    -- IDs and root paths retain the owner's original lexical traversal order.
    let entries : List (String × Option RecordedValue) :=
      step.fields.map fun (name, value) => (name, some value)
    let entries := if step.contextBefore.isSome then
      ("$context_before", none) :: entries else entries
    let entries := if step.contextAfter.isSome then
      ("$context_after", none) :: entries else entries
    let entries := if step.branches.isEmpty then entries else ("$branches", none) :: entries
    let sorted := entries.toArray.qsort fun a b => a.1 < b.1
    let fields ← sorted.mapM fun (name, value) => do
      let encoded ← match name, value with
        | _, some value => encodeValue value (root.push (.key name))
        | "$context_before", none =>
            encodeContext (step.contextBefore.getD { parameters := #[], conditions := #[] })
              (root.push (.key "$context_before"))
        | "$context_after", none =>
            encodeContext (step.contextAfter.getD { parameters := #[], conditions := #[] })
              (root.push (.key "$context_after"))
        | "$branches", none => do
            let branches ← step.branches.zipIdx.mapM fun (branch, branchIndex) => do
              let proof ← encodeProofSteps branch.proof
                (root ++ #[.key "$branches", .index branchIndex, .key "proof"])
              return Json.mkObj [("name", toJson branch.name), ("proof", proof)]
            pure (.arr branches)
        | _, none => pure Json.null
      return (name, encoded)
    return Json.mkObj <| ("$ruleId", toJson step.ruleId.toString) :: fields.toList
  return .arr items

/-- Proof and statement share a graph, but neither is a RecordedValue. -/
def encodeProofDocument (owner : Name) (code : String)
    (statement : RecordedTheoremStatement) (proof : Option (Array RecordedProofStep)) : Json :=
  encodeDocument do
    let mut fields := [("code", toJson code), ("module", toJson owner.toString)]
    if let some steps := proof then
      fields := fields ++ [("proof", ← encodeProofSteps steps #[.key "proof"])]
    fields := fields ++ [("statement", ← encodeStatement statement #[.key "statement"])]
    return fields

/-- Finish the recording without changing its state. The returned value owns all
    data needed by the file writer; a missing or empty root is an error. -/
def recordedProofJson {m : Type → Type} [Monad m] [Lean.MonadEnv m]
    [MonadLiftT IO m] (boxName : String) (code : String)
    (owner : Name) (artifactKey : Option ArtifactKey := none) (path : String := "") :
    m (Json × Artifact) := do
  unless (← getRecordingState).openSteps.isEmpty do
    return ← liftM (throw (IO.userError "[ProofScript] Cannot export an unfinished recording step.") : IO (Json × Artifact))
  unless (← getRecordingState).pendingStrategies.isEmpty &&
      (← getRecordingState).strategyBranches.isEmpty do
    return ← liftM (throw (IO.userError "[ProofScript] Cannot export an unfinished recording strategy.") : IO (Json × Artifact))
  let boxes := (← getRecordingState).boxes
  let some (_, proof) := boxes.find? (fun (name, _) => name == boxName)
    | liftM (throw (IO.userError s!"[ProofScript] Box '{boxName}' has not been initialized.") : IO (Json × Artifact))
  if proof.isEmpty then
    return ← liftM (throw (IO.userError s!"[ProofScript] Box '{boxName}' is empty.") : IO (Json × Artifact))
  let state ← getRecordingState
  let stepPaths := structuredStepPaths proof #[.key "proof"]
  let statement ← requireRecordingStatement
  let document := encodeProofDocument owner code statement (some proof)
  let proof ← match document.getObjValAs? (Array Json) "proof" with
    | .ok proof => pure proof
    | .error message => liftM (throw (IO.userError message) : IO (Array Json))
  let expressions ← match document.getObjVal? "expressions" with
    | .ok expressions => pure expressions
    | .error message => liftM (throw (IO.userError message) : IO Json)
  let expressionRoots ← match document.getObjValAs? (Array JsonPath) "expressionRoots" with
    | .ok roots => pure roots
    | .error message => liftM (throw (IO.userError message) : IO (Array JsonPath))
  if state.contractBindings.any (·.box != boxName) then
    return ← liftM (throw (IO.userError "[ProofScript] Cannot export unassembled child recording contracts.") : IO (Json × Artifact))
  let bindings := (state.contractBindings.filter (·.box == boxName)).map fun entry =>
    { entry.binding with path := #[.key "proof", .index entry.index] ++ entry.binding.path }
  if let .error message := validateStepBindings proof bindings stepPaths then
    return ← liftM (throw (IO.userError message) : IO (Json × Artifact))
  let dependencies ← match recordedDependencies (← getEnv) expressions document bindings expressionRoots with
    | .ok dependencies => pure dependencies
    | .error message => liftM (throw (IO.userError message) : IO (Array Name))
  let key := artifactKey.getD { owner, kind := .proof, name := boxName.toName }
  -- The declaration command commits its artifact and document together after
  -- it has checked the full theorem and registered semantic proof facts.
  let artifact : Artifact := {
    key, path, dependencies, bindings, contentDigest := document.sha256
    declaration := if (← getEnv).contains key.name then some key.name else none }
  return (document, artifact)

/-- Native tactic proofs retain their statement graph but have no recorded steps. -/
def codeOnlyProofJson (owner : Name) (code : String)
    (statement : RecordedTheoremStatement) :=
  encodeProofDocument owner code statement none

end ProofScript
