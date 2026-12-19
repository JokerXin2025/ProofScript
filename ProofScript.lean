import ProofScript.Info.Decl.Commands
import ProofScript.Page.I18n
import ProofScript.Page.Component.Computation
import ProofScript.Page.Component.Expr
import ProofScript.Page.Component.Figure
import ProofScript.Page.Component.LaTeX
import ProofScript.Page.Component.SVG
import ProofScript.Page.Component.Theorem
import ProofScript.Script.Builtin
import ProofScript.Info.Decl.Builtin
import ProofScript.MData.Fun'


namespace Test

open Classical in
/-- Test Theorem -/
@[simp] private
#page theorem ProofScript : True := trivial

script_macro testScript "test" => `(tactic| intro)

end Test
