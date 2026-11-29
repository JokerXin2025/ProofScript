/-
    ProofScript.Script.Context
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import ProofScript.Script.Model
import ProofScript.Script.Expression

open Lean Elab Tactic

namespace ProofScript

private initialize capturedStatementExt : EnvExtension (Option RecordedTheoremStatement) ←
  registerEnvExtension (pure none) (asyncMode := .sync)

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
      modifyEnv fun env => capturedStatementExt.setState env (some {
        parameters := context.parameters, conditions := context.conditions,
        conclusion })
    pure ()

def capturedTheoremStatement? : TermElabM (Option RecordedTheoremStatement) := do
  return capturedStatementExt.getState (← getEnv)

def clearCapturedTheoremStatement : TermElabM Unit := do
  modifyEnv fun env => capturedStatementExt.setState env none

end ProofScript
