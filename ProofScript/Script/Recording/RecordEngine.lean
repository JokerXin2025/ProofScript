import ProofScript.Core.RecordedValue
import ProofScript.Utils.Tactic

namespace ProofScript

open Lean Elab Tactic

/-! Return a self-contained value, restoring temporary elaboration even on success. -/
def recordValueFrom (field : String) (action : TacticM RecordedValue) : TacticM RecordedValue := do
  try
    withoutModifyingState' <| Term.withoutErrToSorry <| withoutRecover action
  catch ex =>
    let message ← ex.toMessageData.toString
    throwError "failed to record parameter `{field}`: {message}"

end ProofScript
