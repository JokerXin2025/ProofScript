import ProofScript.Script.Command
import ProofScript.Info.Script.Commands


script_macro «by»
"by " tac:tactic _decr:(str)? => `(tactic| $tac)

script_recorder «by» => do
  record_value "decr" (_decr.map (·.getString) |>.getD "")
  execute

script_info «by» {
  templates := [{
    lang := zh, tag := "未知",
    content := "${decr}"
  }, {
    lang := en, tag := "unknown",
    content := "${decr}"
  }]
}
