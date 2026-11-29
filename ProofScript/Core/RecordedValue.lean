/-
    ProofScript.Core.RecordedValue
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import Lean

open Lean

namespace ProofScript

/--
A value stored in one recorder field.

- `plain`: A plain JSON value, preserved literally even when it resembles an
  expression reference.
- `expression`: A Lean expression, including any `Expr.mdata` annotations
  supplied by its reader or recorder.
- `array`: An array of recorded values.

Recorded values do not collect literature references.
-/
inductive RecordedValue where
| plain (_ : Json)
| expression (_ : Expr)
| array (_ : Array RecordedValue)
deriving Inhabited

end ProofScript
