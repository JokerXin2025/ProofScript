import ProofScript.Core.References
import ProofScript.Page.Core

open Lean Elab Command
open ProofScript


/-- The references staged by the page's proofs, committed as one internal component. -/
elab "#page" &"references" : command => do
  Lean.Elab.Command.allowHashCommandLint do
    withPageComponentScope "references" false none fun scope => letI : PageComponentScope := scope; do
      when_page_build
        let references := (← getTheoremRefs).toArray
        let requests : InfoRequests := { decls := references.map (·.name) }
        commitPageComponent (toJson references) requests (keepSource := false)
        clearTheoremRefs
