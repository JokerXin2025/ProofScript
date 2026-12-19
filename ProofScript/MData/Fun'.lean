/-
    ProofScript.MData.Fun'
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import Lean

open Lean Elab Term

namespace ProofScript

/-- Metadata key for a lambda whose binders are hidden when it is rendered on its own. -/
def bodyOnlyKey : Name := `ProofScript.bodyOnly

/-- Mark every layer of a lambda chain, so the whole `fun x y => b` renders as its body. -/
private partial def markBodyOnly : Expr → Expr
  | .lam name type body info =>
    .mdata (({} : MData).setBool bodyOnlyKey true) (.lam name type (markBodyOnly body) info)
  | expr => expr

/-- Elaborate like `fun`, but mark the lambda so that PS4HTML renders only its body. -/
syntax (name := funBodyOnly) "fun'" Lean.Parser.Term.basicFun : term

@[term_elab funBodyOnly]
def elabFunBodyOnly : TermElab := fun stx expectedType? => do
  let `(fun' $binders:basicFun) := stx | throwUnsupportedSyntax
  let expr ← elabTermAndSynthesize (← `(term| fun $binders:basicFun)) expectedType?
  return markBodyOnly (← instantiateMVars expr)

/-- Reuse the precheck of `fun` so that `notation` and `macro` can quote `fun'`. -/
@[quot_precheck ProofScript.funBodyOnly]
def precheckFunBodyOnly : Quotation.Precheck
  | `(fun' $binders:basicFun) => do Quotation.precheck (← `(term| fun $binders:basicFun))
  | _ => throwUnsupportedSyntax

end ProofScript
