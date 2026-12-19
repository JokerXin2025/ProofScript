import ProofScript.Core.ProofText
import ProofScript.Core.EncodingM
import ProofScript.Script.Expression
import ProofScript.Page.Component.Basic


#page elab {

namespace ProofScript

open Lean
open ProofText

def encodeElabTerm (term : ElabTerm) : EncodingM ElabTerm := do
  match term.expr with
  | none => return term
  | some expr =>
      let ref ← encodeExpr expr
      return { term with ref := some ref }

private def elabComponentJson (term : ElabTerm) : Json :=
  withEncodedExprs do
    let encoded ← encodeElabTerm term
    return [("source", toJson encoded.source), ("expr", toJson encoded.ref)]

open Elab.Command in
/-- A standalone Lean expression, rendered as a display formula. It has no translatable text,
    so it takes no `label` or `lang` metadata. -/
elab "#page" &"expr" "{" body:term "}" : command => do
  allowHashCommandLint do
    let expr ← elabExpression body.raw
    let source := ((body.raw.getSubstring? (withLeading := false) (withTrailing := false)).map toString).getD ""
    withPageComponentScope "expr" false none fun scope => letI : PageComponentScope := scope; do
      when_page_build
        let term : ElabTerm := { source, expr := some expr }
        commitPageComponent (elabComponentJson term) { decls := elabConstants expr }

end ProofScript

}
