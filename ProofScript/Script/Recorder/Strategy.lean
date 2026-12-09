import ProofScript.Script.Recorder.Runtime
import ProofScript.Utils.Tactic

namespace ProofScript

open Lean Elab Tactic

/-- Resolve script labels in the same remaining-goal order used by Lean's focus tactic.
    A continuation is a named goal role. It is removed from the anonymous branch
    pool, while explicit branch labels may still resolve any visible goal. -/
def resolveStrategyContexts (nodes : List (Option Name)) (continuation : Option Name := none) :
    TacticM (List RecordingStrategyBranch) := do
  let goals ← getGoals
  let continuation ← match continuation with
    | none => pure none
    | some name =>
        let some goal ← resolveGoal? goals name
          | throwError "strategy continuation `{name}` has no matching goal"
        pure (some goal)
  let proofGoals := goals.filter fun goal => continuation != some goal
  let mut remaining ← proofGoals.filterM fun goal => return !(← goal.isAssigned)
  let mut branches : List RecordingStrategyBranch := []
  for node in nodes do
    let goal ←
      if node.isNone then
        match remaining with
        | goal :: _ => pure goal
        | [] => throwError "anonymous strategy branch has no remaining goal"
      else match node with
        | none => unreachable!
        | some label => do
        let some goal ← resolveGoal? remaining label
          | throwError "strategy branch `{label}` has no matching goal; use a full goal tag or `·`"
        pure goal
    remaining := remaining.erase goal
    let tag := (← goal.getTag).eraseMacroScopes
    let usableTag := !tag.isAnonymous && tag != `anonymous &&
      ![`name, `info].contains tag
    let label ← if usableTag && !branches.any (·.label == tag) then
      pure tag
    else do
      let mut index := branches.length
      let mut candidate := Name.mkSimple s!"__strategy_branch_{index}"
      while branches.any (·.label == candidate) do
        index := index + 1
        candidate := Name.mkSimple s!"__strategy_branch_{index}"
      pure candidate
    branches := branches ++ [{ label := label, goal := goal }]
  return branches

/-- Prepare the route after the body returns, even when that body returns early. -/
def withPreparedStrategyBranches (step : RecordingStep) (body : TacticM α)
    (branches : TacticM (List RecordingStrategyBranch)) : TacticM α := do
  let result ← body
  step.prepareBranches (← branches)
  return result

/-- Select the route entry for the goal currently focused by Lean. The route
    stores MVarIds, so anonymous bullets and named cases share one identity. -/
def selectCurrentStrategyBranch : TacticM Unit := do
  let goals ← getGoals
  let mut selected : Option (String × Name) := none
  for goal in goals do
    if selected.isNone then
      selected := ← strategyBranchForGoal goal
  let some (_, label) := selected
    | throwError "current goal is not a branch of the active recording strategy"
  activateStrategyBranch label

/-- Advance routing after a branch body. Select the next visible branch by its
    actual metavariable, or finish the route when only continuation goals remain. -/
def advanceCurrentStrategyCase : TacticM Unit := do
  let goals ← getGoals
  let mut next : Option (String × Name) := none
  for goal in goals do
    if next.isNone then
      next := ← strategyBranchForGoal goal
  advanceStrategyCase next

/-- Internal script completion, after branch routing returns to the parent destination. -/
def finishRecordingStrategy : TacticM Unit := withRollback do
  let pending ← takeRecordingStrategy
  let mut branches : Array RecordedProofBranch := #[]
  let mut branchBindings : Array (Array StepBinding) := #[]
  for index in [:pending.labels.length] do
    let label := pending.labels[index]!
    let (proof, bindings) ← takeBoxWithContracts (pending.childPrefix ++ "_" ++ label.toString)
    branches := branches.push { name := label.toString, proof }
    branchBindings := branchBindings.push bindings
  setRecordingSlotBranches pending.slot branches
  for index in [:pending.labels.length] do
    attachRecordingSlotContracts pending.slot <| branchBindings[index]!.map fun binding =>
      { binding with path := #[.key "$branches", .index index, .key "proof"] ++ binding.path }

end ProofScript
