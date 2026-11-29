import Lean
import ProofScript.Utils.Json

namespace ProofScript

open Lean
open scoped InfoJson

/-- The native Lean category of a declaration, independent of its ProofScript Info kind. -/
def declarationKind : ConstantInfo → String
  | .axiomInfo _ => "axiom"
  | .defnInfo _ => "definition"
  | .thmInfo _ => "theorem"
  | .opaqueInfo _ => "opaque"
  | .quotInfo _ => "quotient"
  | .inductInfo _ => "inductive"
  | .ctorInfo _ => "constructor"
  | .recInfo _ => "recursor"

/-- Export the native declaration facts needed by the library-level Tooltip index.
    Pretty-printing is supplementary: a declaration remains searchable if its type
    cannot be rendered in the standalone export context. -/
def declarationFacts (target : Name) : CoreM (Option Json) := do
  let some info := (← getEnv).find? target
    | return none
  let mut fields := [("declarationKind", toJson (declarationKind info))]
  try
    let typeText := toString (← Meta.MetaM.run' (Meta.ppExpr info.type))
    if typeText.length ≤ 4096 then
      fields := fields ++ [("declarationType", toJson typeText)]
  catch _ => pure ()
  return some <| Json.mkObj fields

end ProofScript
