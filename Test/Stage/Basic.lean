import Test.Stage.Defs


set_option pageBuild true

#page theorem stage_embedded (n : Nat) : n + 0 = n := script
  stage «stage-square»
  simp [Nat.add_zero]

#page theorem stage_embedded_again (n : Nat) : n + 0 = n := script
  stage «stage-square»
  stage «stage-formula»
  simp [Nat.add_zero]

/--
error: unknown stage label 'missing'
---
error: proof unfinished
-/
#guard_msgs in
#page theorem stage_missing (n : Nat) : n + 0 = n := script
  stage «missing»
  simp [Nat.add_zero]

/--
error: label 'page-only' belongs to a #page component, not #stage
---
error: proof unfinished
-/
#guard_msgs in
#page theorem stage_wrong_kind (n : Nat) : n + 0 = n := script
  stage «page-only»
  simp [Nat.add_zero]
