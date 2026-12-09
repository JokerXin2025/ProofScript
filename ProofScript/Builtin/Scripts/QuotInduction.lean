import ProofScript.Script.Command
import ProofScript.Info.Script.Commands


#guard_msgs (drop info) in
#check Quot.inductionOn
script_macro «quotInduction»
"quot_induction " q:term "with" a:ident => `(tactic|
  refine Quot.inductionOn $q (fun $a => ?_)
)

script_recorder «quotInduction» => do
  with_rollback do
    record_target "$target_before"
    record_context_before
    record_param "q_before" q
  execute
  with_rollback do
    record_target "$target_after"
    record_context_after
    record_param "q_after" q
    record_param "a_after" a

script_info «quotInduction» {
  templates := [{
    lang := zh, tag := "商归纳",
    content := ""
  }, {
    lang := en, tag := "quot-induct",
    content := ""
  }]
}
