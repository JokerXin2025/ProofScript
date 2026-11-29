import ProofScript.Script.Recording.Strategy
import ProofScript.Script.Recording.Parameter

open Lean Elab Tactic


/-!
Recorder blocks provide a lexical scope for ordinary `TacticM` code:

```lean
script_recorder myTactic => do
  record_goal "$goal_before"
  record_context "$context_before"
  record_param "h" h
  record_value "name" "my_tctic"
  execute
  record_goal "$goal_after"
  record_context "$context_after"
```

For a strategy registration, the same `script_recorder myTactic => do ...`
body automatically prepares branch recording destinations after it succeeds.
The continuation is obtained from the registered declaration.

The statements are term/do syntax for recorder definitions, not native tactics.
Helpers taking `[RecordingStep]` use the scope at their call site; an action
constructed earlier retains the context it was constructed with.

`script_recorder` uses the registration's `strategy` flag to insert the
appropriate recording block automatically for a plain `do` body.
-/

namespace ProofScript

/-- Run a recorder's `do` block, restoring tactic state if it fails. -/
macro "with_rollback" " do" sequence:doSeq : doElem =>
  `(doElem| Lean.Elab.Tactic.withRollback do $sequence:doSeq)

private def recordRecordedValue [step : RecordingStep]
    (field : String) (action : TacticM RecordedValue)
    : TacticM Unit := withRollback do
  step.ensureOpen
  let recorded ← recordValueFrom field action
  step.recordValue field recorded

private def recordValue {α : Type} [step : RecordingStep] [RecordValue α]
    (field : String) (value : α) : TacticM Unit :=
  recordRecordedValue field (RecordValue.record value)

private def recordParameter {α : Type} [step : RecordingStep] [RecordParameter α]
    (field : String) (value : α) (context : RecordContext := none) : TacticM Unit :=
  recordRecordedValue field (RecordParameter.record value context)

private def recordParameterTypeValue [step : RecordingStep]
    (field : String) (value : TSyntax `term) (context : RecordContext := none) : TacticM Unit :=
  recordRecordedValue field (recordParameterType field value context)

private def recordGoal (target : Option MVarId := none)
    : TacticM RecordedValue := do
  match target.or (← getGoals).head? with
  | none => return .plain (toJson "completed")
  | some goal => goal.withContext <| recordExpression (← goal.getType)

private def recordContextFields [step : RecordingStep] (field : String)
    (target : Option MVarId := none) : TacticM Unit := withRollback do
  step.ensureOpen
  let suffix ← match field with
    | "$context_before" => pure "before"
    | "$context_after" => pure "after"
    | _ => throwError "record_context expects `$context_before` or `$context_after`"
  let context ← captureTheoremContext target
  step.recordContext (suffix == "before") context

private def executeRecorderPredecessor [RecorderPredecessor] : TacticM Unit :=
  RecorderPredecessor.run

/-- Record the current value of a script parameter in a named goal. -/
macro "record_param "
    field:term:arg
    value:term:arg
    atomic("(" &"goal" " := ") goal:term ")"
: doElem => `(doElem| (open scoped ProofScript.ParamRecorder in
  recordParameter $field $value (some (← resolveGoal! (← getGoals) $goal))
))

/-- Record the current value of a script parameter in the main context. -/
macro "record_param "
    field:term:arg
    value:term:arg
: doElem => `(doElem| (open scoped ProofScript.ParamRecorder in
  recordParameter $field $value
))

/-- Record the elaborated type of a script parameter in the main context. -/
macro "record_param_type "
    field:term:arg
    value:term:arg
    atomic("(" &"goal" " := ") goal:term ")"
: doElem => `(doElem| recordParameterTypeValue $field $value (some (← resolveGoal! (← getGoals) $goal)))

/-- Record the elaborated type of a script parameter in the main context. -/
macro "record_param_type "
    field:term:arg
    value:term:arg
: doElem => `(doElem| recordParameterTypeValue $field $value)

/-- Record a static value. -/
macro "record_value "
    field:term:arg
    value:term:arg
: doElem => `(doElem| (open scoped ProofScript.ValueRecorder in
  recordValue $field $value
))

/-- Record a named goal. -/
macro "record_goal "
    field:term:arg
    atomic("(" &"goal" " := ") goal:term ")"
: doElem => `(doElem| (open scoped ProofScript.ValueRecorder in
  recordValue $field (← recordGoal (some (← resolveGoal! (← getGoals) $goal)))
))

/-- Record the main goal. No remaining goal is represented by `completed`. -/
macro "record_goal "
    field:term:arg
: doElem => `(doElem| (open scoped ProofScript.ValueRecorder in
  recordValue $field (← recordGoal)
))

/-- Record the visible local context of a named goal. -/
macro "record_context "
    field:term:arg
    atomic("(" &"goal" " := ") goal:term ")"
: doElem => `(doElem| recordContextFields $field (some (← resolveGoal! (← getGoals) $goal)))

/-- Record the main goal's context columns, or empty arrays when none remains. -/
macro "record_context "
    field:term:arg
: doElem => `(doElem| recordContextFields $field)

/-- Execute the predecessor implementation selected for the current recorder. -/
macro "execute" : doElem => `(doElem| executeRecorderPredecessor)

/-- Select the initial recorder (resolved when the enclosing recorder is declared). -/
macro "execute" &"init" : doElem => `(doElem| executeRecorderPredecessor)

/-- Select a previously labeled recorder (resolved when the enclosing recorder is declared). -/
macro "execute" "(" &"label" " := " _label:str ")" : doElem =>
  `(doElem| executeRecorderPredecessor)

end ProofScript
