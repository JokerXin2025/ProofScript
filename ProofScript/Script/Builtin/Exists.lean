import ProofScript.Script.Command
import ProofScript.Info.Script.Commands


script_macro «exists»
"exists " data:term => `(tactic| focus
  first
  | guard_target =~ (∃ _, _)
  | fail "`exists` can only be used with `∃` target"
  refine ⟨$data, ?_⟩
  try trivial
)

script_recorder «exists» => do
  with_rollback do
    record_target "$target_before"
    record_context_before
    record_param "data_before" data
  execute
  with_rollback do
    record_target "$target_after"
    record_context_after

script_info «exists» {
  templates := [{
    lang := zh, tag := "选取对象",
    content := ""
  }, {
    lang := en, tag := "choose",
    content := ""
  }]
}

script_macro «existsWith»
"exists " data:term "with" cond:term => `(tactic| focus
  first
  | guard_target =~ (∃ _, _ ∧ _)
  | fail "`exists` can only be used with `∃` target"
  refine ⟨$data, $cond, ?_⟩
  try trivial
)

script_recorder «existsWith» => do
  with_rollback do
    record_target "$target_before"
    record_context_before
    record_param "data_before" data
    record_param "cond_before" cond
  execute
  with_rollback do
    record_target "$target_after"
    record_context_after

script_info «existsWith» {
  templates := [{
    lang := zh, tag := "选取对象",
    content := ""
  }, {
    lang := en, tag := "choose",
    content := ""
  }]
}
