import ProofScript.Script.Command
import ProofScript.Info.Script.Commands


script_macro «rfl»
"rfl" => `(tactic| rfl)

script_recorder «rfl» => do
  with_rollback do
    record_goal "$goal_before"
    record_context "$context_before"
  execute init
  -- finished

script_info «rfl» {
  templates := [{
    lang := zh, tag := "自反性",
    content := "由关系的自反性可知 ${$goal_before}"
  }, {
    lang := en, tag := "refl",
    content := ""
  }]
}

script_macro «rfl'»
"rfl'" => `(tactic| rfl')

script_macro «eqRefl»
"eq_refl" => `(tactic| eq_refl)

script_macro «applyRfl»
"apply_rfl" => `(tactic| apply_rfl)

script_macro «acRfl»
"ac_rfl" => `(tactic| ac_rfl)
