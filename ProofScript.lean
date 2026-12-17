import ProofScript.Info.Decl.Commands
import ProofScript.Page.I18n
import ProofScript.Page.Component.Declaration
import ProofScript.Page.Component.References
import ProofScript.Page.Component.Computation
import ProofScript.Page.Component.ProofText
import ProofScript.Page.Component.Title
import ProofScript.Page.Component.LaTeX
import ProofScript.Page.Component.SVG
import ProofScript.Page.Component.Figure
import ProofScript.Page.Component.Code
import ProofScript.Page.Component.Elab
import ProofScript.Builtin.Scripts
import ProofScript.Builtin.Symbols
import ProofScript.Builtin.Types
import ProofScript.Builtin.Wrappers
import ProofScript.Script.Fun

import ProofScript.ProofText.Doc


namespace Test

open Classical in
/-- Test Theorem -/
@[simp] private
#page theorem ProofScript : True := trivial

script_macro testScript "test" => `(tactic| intro)

end Test
