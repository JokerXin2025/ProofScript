import ProofScript.Script.Command
import ProofScript.Info.Script.Commands


/-- Describe the proof in natural language. -/
script_macro «admit»
"admit" reason:str => `(tactic| sorry)

script_recorder «admit» (base := init) => do
  with_rollback do
    record_param "reason" reason
  execute

script_info «admit» { renderer := «admit» }

-- this macro supports `:= admit ""`
macro "admit" reason:str : term => `(term| script admit $reason)
