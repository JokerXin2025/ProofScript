import ProofScript.Script.Command
import ProofScript.Info.Script.Commands


script_macro «remark» (kind := metadata)
"remark" text:str => `(tactic| skip)

script_recorder «remark» => do
  with_rollback do
    record_target "$target_before"
    record_context_before
    record_param "text_before" text
  execute
  with_rollback do
    record_target "$target_after"
    record_context_after

script_info «remark» {
  renderer := «remark»
}
