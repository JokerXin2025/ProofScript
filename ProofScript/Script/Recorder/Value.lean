/-
    ProofScript.Script.Recorder.Value
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import ProofScript.Core.EncodingM
import ProofScript.Script.Expression

open Lean Elab Tactic

namespace ProofScript

/-- A plain JSON value, a Lean expression, or an array of them. -/
inductive RecordedValue where
| plain : Json → RecordedValue
| expr : Expr → RecordedValue
| array : Array RecordedValue → RecordedValue
deriving Inhabited

partial def RecordedValue.toJson : RecordedValue → EncodingM Json
| .plain val =>
    return json% { kind: "plain", value: $val }
| .expr val =>
    return json% { kind: "expr", value: $(← encodeExpr val) }
| .array vals =>
    return json% { kind: "array", value: $(← vals.mapM RecordedValue.toJson) }

/-- A theorem parameter is not a recorder field: its expressions are encoded
    directly into the proof owner's expression graph. -/
structure RecordedTheoremParameter where
  variableExpr : Expr
  typeExpr : Expr
  isInstance : Bool

structure RecordedTheoremContext where
  parameters : Array RecordedTheoremParameter
  conditions : Array Expr
  deriving Inhabited

structure RecordedTheoremStatement where
  parameters : Array RecordedTheoremParameter
  conditions : Array Expr
  conclusion : Expr

mutual

/-- A proof step owns its fields and its child strategy proofs. -/
structure RecordedProofStep where
  ruleId : Name
  fields : List (String × RecordedValue) := []
  contextBefore : Option RecordedTheoremContext := none
  contextAfter : Option RecordedTheoremContext := none
  branches : Array RecordedProofBranch := #[]
deriving Inhabited

/-- A strategy branch owns a named sequence of child proof steps. -/
structure RecordedProofBranch where
  name : String
  proof : Array RecordedProofStep
deriving Inhabited

end

/-- An explicitly selected goal, or no goal selected by the caller. -/
abbrev RecordContext := Option MVarId

end ProofScript
