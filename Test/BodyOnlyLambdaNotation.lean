import ProofScript

/-!
  Regression test: `fun'` must pass quotation precheck, so it can be used inside `notation`,
  and the expanded lambda must keep the body-only metadata on its outermost layer.
-/

open ProofScript Lean Elab Term

namespace BodyOnlyLambdaNotation

notation "applyTwice" f => fun' x ↦ f (f x)

notation "applyTwiceArrow" f => fun' x : Nat => f (f x)

/-- info: true -/
#guard_msgs in
#eval show Command.CommandElabM Bool from Command.liftTermElabM do
  let e ← elabTerm (← `(applyTwice Nat.succ)) none
  match e with
  | .mdata d _ => return d.getBool bodyOnlyKey
  | _ => return false

/-- info: true -/
#guard_msgs in
#eval show Command.CommandElabM Bool from Command.liftTermElabM do
  let e ← elabTerm (← `(applyTwiceArrow Nat.succ)) none
  match e with
  | .mdata d _ => return d.getBool bodyOnlyKey
  | _ => return false

example : (applyTwice Nat.succ) 0 = 2 := rfl

example : (applyTwiceArrow Nat.succ) 0 = 2 := rfl

end BodyOnlyLambdaNotation
