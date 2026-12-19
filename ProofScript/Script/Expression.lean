/-
    ProofScript.Script.Expression
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import ProofScript.Utils.Tactic
import ProofScript.Info.Decl.Facts

open Lean Elab Tactic


namespace ProofScript

/-- Describe a variable's type for naming. Proofs are classified before structural
    function types; declaration heads are retained without unfolding definitions. -/
private def namingType (type : Expr) : TacticM String := do
  let type ← instantiateMVars type
  if ← Meta.isProp type then return "proof"
  return match type.getAppFn' with
    | .const name _ => s!"decl:{name}"
    | .sort level => if level == .zero then "sort:Prop" else "sort:Type"
    | .forallE .. => "function"
    | _ => "unknown"

private def withConstantDetails (data : MData) (name : Name) : TacticM MData := do
  let some info := (← getEnv).find? name | return data
  let mut data := data
  try
    let typeText := toString (← Meta.ppExpr info.type)
    if typeText.length ≤ 4096 then
      data := data.setString `ProofScript.declarationType typeText
  catch _ => pure ()
  return data

/-- Add variable naming and occurrence details along the original expression.
    `boundVars` contains temporary locals in outermost-first order, used only to
    interpret binder types and let values during queries. Recorded bodies retain
    their original bound variables. Existing outer metadata takes precedence. -/
private partial def annotateExpression (expr : Expr)
    (boundVars : Array Expr := #[])
    : TacticM Expr := do
  if let .mdata data body := expr then
    return .mdata data (← annotateExpression body boundVars)
  let mut data : MData := {}
  if let .fvar id := expr then
    let declaration ← id.getDecl
    data := (data.setName `ProofScript.userName declaration.userName)
      |>.setString `ProofScript.type (← namingType declaration.type)
    try
      let typeText := toString (← Meta.ppExpr declaration.type)
      if typeText.length ≤ 4096 then
        data := data.setString `ProofScript.variableType typeText
    catch _ => pure ()
  if let .const name _ := expr then
    data ← withConstantDetails data name
  let expr ← match expr with
    | .app fn arg =>
      pure <| expr.updateApp! (← annotateExpression fn boundVars)
        (← annotateExpression arg boundVars)
    | .lam name type body info
    | .forallE name type body info =>
      let localType := type.instantiateRev boundVars
      data := data.setString `ProofScript.type (← namingType localType)
      try
        let typeText := toString (← Meta.ppExpr localType)
        if typeText.length ≤ 4096 then
          data := data.setString `ProofScript.variableType typeText
      catch _ => pure ()
      let type ← annotateExpression type boundVars
      let body ← Meta.withLocalDecl name info localType fun boundVar =>
        annotateExpression body (boundVars.push boundVar)
      pure <| if expr.isLambda then expr.updateLambdaE! type body
        else expr.updateForallE! type body
    | .letE name type value body nondep =>
      let localType := type.instantiateRev boundVars
      let localValue := value.instantiateRev boundVars
      data := data.setString `ProofScript.type (← namingType localType)
      try
        let typeText := toString (← Meta.ppExpr localType)
        if typeText.length ≤ 4096 then
          data := data.setString `ProofScript.variableType typeText
      catch _ => pure ()
      let type ← annotateExpression type boundVars
      let value ← annotateExpression value boundVars
      let body ← Meta.withLetDecl name localType localValue (nondep := nondep) fun boundVar =>
        annotateExpression body (boundVars.push boundVar)
      pure <| expr.updateLetE! type value body
    | .proj _ _ body =>
      pure <| expr.updateProj! (← annotateExpression body boundVars)
    | _ => pure expr
  return if data.isEmpty then expr else .mdata data expr

/--
Capture a native expression using the default expression reader. Assigned expression
and universe metavariables are instantiated before annotations are collected.

- `ProofScript.userName`: A free variable's user-facing name.
- `ProofScript.type`: A naming type descriptor on free variables and on lambda,
  forall and let binders. Values are `proof`, `decl:<name>`, `sort:Prop`,
  `sort:Type`, `function` or `unknown`; binder annotations describe the bound
  variable's type, not the type of the whole binding expression.
- `ProofScript.variableType`: pretty-printed variable/binder type, when available.
- `ProofScript.declarationType`: the declared type text on constant nodes.

These annotations are always collected when available and use native `MData`.
Export always includes scalar metadata, including annotations supplied by a caller.
Temporary Lean state is restored on both success and failure. Callers may also
preserve an already annotated native expression without invoking this reader.
-/
def captureExpression (expr : Expr) : TacticM Expr := do
  withoutModifyingState' <| Term.withoutErrToSorry <| withoutRecover do
      let expr ← instantiateMVars expr
      annotateExpression expr

/-- Elaborate a Lean term and capture it as a proof-script expression. -/
def elabExpression (stx : Syntax) : Lean.Elab.Command.CommandElabM Expr :=
  Elab.Command.runTermElabM fun _ => do
    let expr ← Term.elabTermAndSynthesize stx none
    let type ← Meta.inferType expr
    let holder ← Meta.mkFreshExprMVar (some type)
    let _ ← Tactic.run holder.mvarId! do
      let captured ← captureExpression expr
      (← getMainGoal).assign captured
      replaceMainGoal []
    instantiateMVars holder

end ProofScript
