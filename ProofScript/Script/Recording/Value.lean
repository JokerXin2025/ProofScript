/-
    ProofScript.Script.Recording.Value
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import ProofScript.Core.RecordedValue

open Lean

namespace ProofScript

/-- An explicitly selected goal, or no goal selected by the caller. -/
abbrev RecordContext := Option MVarId

/-- Record an already elaborated ordinary value. -/
class RecordValue (α : Type) where
  record : α → Lean.Elab.Tactic.TacticM RecordedValue

/- Record a syntax-level script parameter in a selected goal context. -/
class RecordParameter (α : Type) where
  record : α → RecordContext → Lean.Elab.Tactic.TacticM RecordedValue

section
variable {α : Type}

namespace ValueRecorder

scoped instance : RecordValue RecordedValue where
  record value := pure value

scoped instance : RecordValue Json where
  record value := pure <| .plain value

scoped instance : RecordValue String where
  record value := pure <| .plain (toJson value)

scoped instance : RecordValue Bool where
  record value := pure <| .plain (toJson (if value then "true" else "false"))

scoped instance : RecordValue Nat where
  record value := pure <| .plain (toJson value)

scoped instance : RecordValue Int where
  record value := pure <| .plain (toJson value)

end ValueRecorder

instance [RecordValue α] : RecordValue (Array α) where
  record values := return .array <| ← values.mapM RecordValue.record

instance [RecordValue α] : RecordValue (List α) where
  record values := return .array <| ← values.toArray.mapM RecordValue.record

instance [RecordValue α] : RecordValue (Option α) where
  record value := match value with
  | none       => return .plain (toJson "null")
  | some item  => RecordValue.record item

end

end ProofScript
