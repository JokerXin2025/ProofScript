import ProofScript.Script.Command
import ProofScript.Info.Script.Commands
import ProofScript.Page.I18n

open Lean ProofScript


/-- Embed the stage component with the given label. The proof state is unchanged. -/
script_elab «stage» (kind := metadata)
"stage " label:ident => do
  let name := label.getId.eraseMacroScopes
  if (allStageComponents (← getEnv)).any (·.label == some name) then return
  let text := name.toString (escape := false)
  if (allPageComponents (← getEnv)).any (·.label == some name) then
    throwErrorAt label s!"label '{text}' belongs to a #page component, not #stage"
  throwErrorAt label s!"unknown stage label '{text}'"

script_recorder «stage» => do
  with_rollback do
    record_target "$target_before"
    record_context_before
    record_value "label" (label.getId.eraseMacroScopes.toString (escape := false))
  execute
  with_rollback do
    record_target "$target_after"
    record_context_after

script_info «stage» {
  renderer := «stage»
}
