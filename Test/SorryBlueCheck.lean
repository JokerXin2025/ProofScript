import ProofScript

open ProofScript

namespace SorryBlueCheck


#page theorem script_with_admit (n : Nat) : n + 0 = n := script
  admit "placeholder"
#print axioms script_with_admit

set_option Elab.async false in
#page theorem script_with_admit_sync (n : Nat) : n + 0 = n := script
  admit "placeholder"
#print axioms script_with_admit_sync

#page theorem script_complete (n : Nat) : n + 0 = n := script
  simp [Nat.add_zero]
#print axioms script_complete

#page theorem native_with_sorry (n : Nat) : n + 0 = n := by sorry
#print axioms native_with_sorry

#page theorem native_complete (n : Nat) : n + 0 = n := by simp
#print axioms native_complete

#page theorem native_uses_sorry (n : Nat) : n + 0 = n := by exact native_with_sorry n
#print axioms native_uses_sorry

#page theorem script_uses_sorry (n : Nat) : n + 0 = n := script
  exact native_with_sorry n
#print axioms script_uses_sorry

end SorryBlueCheck
