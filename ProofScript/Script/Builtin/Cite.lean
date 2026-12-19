import ProofScript.Script.Command
import ProofScript.Info.Script.Commands
import ProofScript.Core.References

open Lean Meta Elab
open ProofScript


/-- Manually cite a theorem. -/
script_elab «cite» (kind := metadata)
"cite " thm:ident => do
  let name ← realizeGlobalConstNoOverloadWithInfo thm
  unless ← isProp (← getConstInfo name).type do
    throwErrorAt thm "`{thm}` should be a theorem"
  stageTheoremRef ⟨name, false⟩

script_recorder «cite» => do
  with_rollback do
    record_target "$target_before"
    record_context_before
    record_param "thm_before" thm
  execute
  with_rollback do
    record_target "$target_after"
    record_context_after

script_info «cite» {
  display := false
}
