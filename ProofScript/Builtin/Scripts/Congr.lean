import ProofScript.Script.Command
import ProofScript.Info.Script.Commands


script_macro «congr»
"congr" num:(ppSpace num)? => `(tactic| congr $[$num]?)

script_recorder «congr» => do
  with_rollback do
    record_target "$target_before"
    record_context_before
    record_param "num_before" num
  execute
  with_rollback do
    record_target "$target_after"
    record_context_after

script_info «congr» {
  templates := [{
    lang := zh, tag := "同余性",
    content := ""
  }, {
    lang := en, tag := "congr",
    content := ""
  }]
}
