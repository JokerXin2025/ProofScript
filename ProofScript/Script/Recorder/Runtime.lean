import ProofScript.Script.Recorder.Recorder
import ProofScript.Script.Recorder.State
import ProofScript.Script.Expression
import ProofScript.Utils.Tactic
import ProofScript.Utils.Syntax

open Lean Meta Elab Tactic

namespace ProofScript

/-- Capture a local context using the same parameter/condition split as a
    theorem statement. Local names are intentionally not retained. -/
def captureTheoremContext (target : Option MVarId := none) : TacticM RecordedTheoremContext := do
  match target.or (← getGoals).head? with
  | none => return { parameters := #[], conditions := #[] }
  | some goal => goal.withContext do
    let mut parameters := #[]
    let mut conditions := #[]
    for decl in (← getLCtx) do
      if decl.isImplementationDetail then continue
      let type ← captureExpression decl.type
      if (← Meta.isProp decl.type) || decl.binderInfo == .instImplicit then
        conditions := conditions.push type
      else
        parameters := parameters.push {
          variableExpr := ← captureExpression decl.toExpr
          typeExpr := type
          isInstance := decl.binderInfo == .instImplicit }
    return { parameters, conditions }

/-- Capture the statement represented by a completed declaration type.

    Native theorem elaboration has already introduced all declaration binders
    into the type. Rebuild a temporary goal for the final conclusion so the
    existing context/expression capture code can be reused without capturing
    the helper or the original pre-elaboration syntax. -/
def captureTheoremStatementFromType (type : Expr) : TermElabM Unit := do
  Meta.forallTelescopeReducing type fun _ conclusion => do
    let goal ← Meta.mkFreshExprMVar conclusion
    let _ ← Tactic.run goal.mvarId! do
      let context ← captureTheoremContext
      let conclusion ← captureExpression (← getMainGoalExpr)
      setRecordingStatement {
        parameters := context.parameters, conditions := context.conditions,
        conclusion }
    pure ()

register_option proofScript.recording.strategyNodes : String := {
  defValue := ""
  descr := "internal strategy branch information for generated script recorders"
}

/-- The branch labels attached to the current recorded strategy invocation.
    Generated recorder entries install this value before evaluating their body, so
    handwritten recorders do not need to expose the synthetic `_strategy_cases`
    parser argument. Empty labels are kept distinct from `Name.anonymous`: they
    represent an anonymous branch rather than a named goal. -/
def decodeRecordingStrategyNodes (encoded : String) : List (Option Name) :=
  (if encoded.isEmpty then [""] else encoded.splitOn "\n").map fun label =>
    if label.isEmpty then none else some label.toName

def recordingStrategyNodes : TacticM (List (Option Name)) := do
  let encoded := (← getOptions).get `proofScript.recording.strategyNodes ""
  pure (decodeRecordingStrategyNodes encoded)

/-- Scope the hidden branch information while evaluating a generated recorder body. -/
def withRecordingStrategyNodes (encoded : String)
    (action : TacticM α) : TacticM α :=
  withOptions (·.set `proofScript.recording.strategyNodes encoded) action

/-- The predecessor captured when a recorder body is declared. -/
class RecorderPredecessor where
  run : TacticM Unit

/-- Reuse argument nodes without reparsing, preserving the original source positions. -/
def recorderPredecessorCall (call : Syntax) (sourceName targetName : String)
    (targetKind : Name) (isRecorder isStrategy : Bool) : TacticM Syntax := do
  let some tokenIdx := call.getArgs.findIdx? fun arg =>
      arg.isAtom && arg.getAtomVal == sourceName
    | throwError "cannot find recorder keyword `{sourceName}`"
  let args := call.getArgs.set! tokenIdx (mkAtomFrom call.getArgs[tokenIdx]! targetName)
  if !isRecorder && isStrategy && args.size < 2 then
    throwError "strategy recorder is missing its branch payload"
  let args := if !isRecorder && isStrategy then args.extract 0 (args.size - 2) else args
  return changeNodeKind call targetKind args

/-- Pin the actual selected contract before the recorder runs; rollback includes all nested bindings. -/
def withRecordingRule (ruleId : Name) (action : TacticM α) : TacticM α := withRollback do
  let some registration := (scriptTacticRegistrations (← getEnv)).find? (·.ruleId == ruleId)
    | throwError "unknown script recording rule `{ruleId}`"
  let previous ← selectedRecordingContract
  selectRecordingContract (some (.ofRegistration registration))
  try
    action
  finally
    selectRecordingContract previous

def getRecordingRule : TacticM Name := do
  match ← selectedRecordingContract with
  | some contract => return contract.ruleId
  | none => throwError "recording tactic must be invoked through a script recorder"

/-- A scoped recording destination. Its storage position is deliberately private. -/
class RecordingStep where
  private mk ::
  private slot : RecordingSlot

def RecordingStep.ensureOpen (step : RecordingStep) : TacticM Unit :=
  unless ← recordingSlotIsOpen step.slot do
    throwError "recording step is closed"

/-- Manage one recording destination without implicitly executing a tactic. -/
def withRecordingStep (action : RecordingStep → TacticM α) : TacticM α := withRollback do
  let slot ← reserveRecordingSlot (← currentRecordingTag) (← mkFreshId) (← getRecordingRule)
  let step := RecordingStep.mk slot
  let result ← action step
  step.ensureOpen
  unless ← initialRecorderExecuted slot do
    throwError "script recorder completed without executing its initial version (missing `execute`)"
  closeRecordingSlot slot
  return result

def RecordingStep.markInitialExecuted (step : RecordingStep) : TacticM Unit := do
  step.ensureOpen
  markInitialRecorder step.slot

/-- Commit a value without collecting references. -/
def RecordingStep.recordValue (step : RecordingStep) (field : String) (value : RecordedValue)
    : TacticM Unit := withRollback do
  step.ensureOpen
  mergeRecordingSlotFields step.slot [(field, value)]

def RecordingStep.recordContext (step : RecordingStep) (position : ContextPosition)
    (context : RecordedTheoremContext) : TacticM Unit := withRollback do
  step.ensureOpen
  let current ← getRecordingSlotItem step.slot
  setRecordingSlotItem step.slot {
    current with
      contextBefore := match position with
        | .before => some context
        | .after => current.contextBefore
      contextAfter := match position with
        | .before => current.contextAfter
        | .after => some context }

/-- Route subsequent script proofs to child recordings and reserve stable completion data. -/
def RecordingStep.prepareBranches (step : RecordingStep)
    (branches : List RecordingStrategyBranch) : TacticM Unit :=
  withRollback do
    step.ensureOpen
    if branches.isEmpty then throwError "recording strategy must have at least one branch"
    let childPrefix := step.slot.box ++ "_strategy_" ++ step.slot.token.toString
    registerRecordingStrategy { slot := step.slot, childPrefix, labels := branches.map (·.label) }
    for branch in branches do
      ensureBox (childPrefix ++ "_" ++ branch.label.toString)
    beginStrategyBranches childPrefix branches

end ProofScript
