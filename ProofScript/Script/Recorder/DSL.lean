import ProofScript.Script.Recorder.Strategy
import ProofScript.Script.Recorder.Recorder

open Lean Elab Tactic


/-!
# ProofScript Recorder DSL

Here we define the `script_recorder` macro and its DSL syntax like this:

```lean
script_recorder myTactic => do
  record_target "$target_before"
  record_context_before
  record_param "h" h
  record_value "name" "my_tctic"
  execute
  record_target "$target_after"
  record_context_after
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

section
variable {α : Type} [step : RecordingStep]

private def recordRecordedValue (field : String)
    (action : TacticM RecordedValue) : TacticM Unit := withRollback do
  step.ensureOpen
  let recorded ← try
    withoutModifyingState' <| Term.withoutErrToSorry <| withoutRecover action
  catch ex =>
    let message ← ex.toMessageData.toString
    throwError "failed to record parameter `{field}`: {message}"
  step.recordValue field recorded

private def recordValue [RecordValue α] (field : String)
    (value : α) : TacticM Unit :=
  recordRecordedValue field <| RecordValue.record value

private def recordParam [RecordParameter α] (field : String)
    (value : α) (goal? : RecordContext := none) : TacticM Unit :=
  recordRecordedValue field <| RecordParameter.record value goal?

private def recordParamType [RecordParameterType α] (field : String)
    (value : α) (goal? : RecordContext := none) : TacticM Unit :=
  recordRecordedValue field <| RecordParameterType.record value goal?

private def recordTarget (field : String)
    (goal : Option MVarId := none) : TacticM Unit :=
  recordRecordedValue field do
    match goal.or (← getGoals).head? with
    | none => return .plain (toJson "completed")
    | some goal => goal.withContext <| RecordValue.record (← goal.getType)

private def recordContext (position : ContextPosition)
    (goal? : RecordContext := none) : TacticM Unit := withRollback do
  step.ensureOpen
  step.recordContext position <| ← captureTheoremContext goal?

private def executeRecorderPredecessor [RecorderPredecessor] : TacticM Unit :=
  RecorderPredecessor.run

end

/-- Record a static value. -/
macro "record_value "
    field:term:arg
    value:term:arg
: doElem => `(doElem| recordValue $field $value)

/-- Record the current value of a script parameter in the main goal. -/
macro "record_param "
    field:term:arg
    value:term:arg
: doElem => `(doElem| recordParam $field $value)

/-- Record the current value of a script parameter in the given goal. -/
macro "record_param "
    field:term:arg
    value:term:arg
    atomic("(" &"goal" " := ") goal:term ")"
: doElem => `(doElem|
  recordParam $field $value (some (← resolveGoal! (← getGoals) $goal))
)

/-- Record the elaborated type of a script parameter in the main goal. -/
macro "record_param_type "
    field:term:arg
    value:term:arg
: doElem => `(doElem| recordParamType $field $value)

/-- Record the elaborated type of a script parameter in the given goal. -/
macro "record_param_type "
    field:term:arg
    value:term:arg
    atomic("(" &"goal" " := ") goal:term ")"
: doElem => `(doElem|
  recordParamType $field $value (some (← resolveGoal! (← getGoals) $goal))
)

/-- Record the main target. No remaining goal is represented by `completed`. -/
macro "record_target "
    field:term:arg
: doElem => `(doElem| recordTarget $field)

/-- Record the target of the given goal. -/
macro "record_target "
    field:term:arg
    atomic("(" &"goal" " := ") goal:term ")"
: doElem => `(doElem|
  recordTarget $field (some (← resolveGoal! (← getGoals) $goal))
)

/-- Record the main goal's local context as `$context_before`. -/
macro "record_context_before"
: doElem => `(doElem| recordContext .before)

/-- Record the given goal's local context as `$context_before`. -/
macro "record_context_before "
    atomic("(" &"goal" " := ") goal:term ")"
: doElem => `(doElem|
  recordContext .before (some (← resolveGoal! (← getGoals) $goal))
)

/-- Record the main goal's local context as `$context_after`. -/
macro "record_context_after"
: doElem => `(doElem| recordContext .after)

/-- Record the given goal's local context as `$context_after`. -/
macro "record_context_after "
    atomic("(" &"goal" " := ") goal:term ")"
: doElem => `(doElem|
  recordContext .after (some (← resolveGoal! (← getGoals) $goal))
)

/-- Execute the predecessor recorder. -/
macro "execute" : doElem => `(doElem| executeRecorderPredecessor)

end ProofScript
