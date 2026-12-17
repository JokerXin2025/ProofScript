import Test.SharedDeclInfo
import ProofScript

/-!
  Body-only lambda gallery. `fun'` elaborates like `fun` but marks the lambda, so
  PS4HTML renders only its body. Build with `lake build Test:ps4html`.
-/

set_option pageBuild true

open ProofScript

namespace PageBodyOnlyLambda

-- A single marked binder: only the body `x + 1` is displayed.
#page theorem single_binder (f : Nat → Nat) (h : f = fun' x : Nat => x + 1) :
    f 0 = 1 := by
  simp [h]

-- Every layer of a marked chain is hidden, so both binders disappear.
#page theorem multiple_binders (f : Nat → Nat → Nat) (h : f = fun' a b : Nat => a + b) :
    f 1 2 = 3 := by
  simp [h]

-- An unmarked outer lambda stops at the marked inner lambda, which still renders
-- as its body.
#page theorem nested_marked (g : Nat → Nat → Nat)
    (h : g = fun a : Nat => fun' b : Nat => a + b) :
    g 1 2 = 3 := by
  simp [h]

end PageBodyOnlyLambda
