import ProofScript.Script.Expression
import ProofScript.Core.ExpressionEncoding

namespace ProofScript

open Lean Elab Tactic

/- The type telescope is opened once so the declaration head and compiled
   value share the same local parameter expressions. The type root is rebuilt
   from that telescope and therefore remains a complete declaration type. -/
def captureDefinitionExpressions (declaration : Name) (type value : Expr) :
    TacticM Json := do
  Meta.forallTelescope type fun parameters resultType => do
    let declarationExpr ← Meta.mkConstWithFreshMVarLevels declaration
    let head := mkAppN declarationExpr parameters
    let body := value.beta parameters
    let type ← Meta.mkForallFVars parameters resultType
    let body ← captureExpression body
    let head ← captureExpression head
    let type ← captureExpression type
    return encodeExpressionDocument do
      let body ← encodeNativeExpression body #[.key "body"]
      let head ← encodeNativeExpression head #[.key "head"]
      let type ← encodeNativeExpression type #[.key "type"]
      return [("body", body), ("head", head), ("type", type)]

end ProofScript
