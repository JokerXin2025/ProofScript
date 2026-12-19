import ProofScript.Page.I18n
import ProofScript.Output.Path
import ProofScript.Page.Component.Basic

open Lean Elab Command


#page elab {

namespace ProofScript

private structure SVGComponent where
  title? : Option String := none
  svg : Json
deriving ToJson

private def checkSVGMarkup (ref : Syntax) (markup : String) : CommandElabM Unit :=
  unless markup.trimAscii.toString.startsWith "<" do
    throwErrorAt ref "#page svg requires SVG markup"

/-- A standalone SVG figure. Its optional title and its markup are translatable. -/
page_component "svg" &"svg" : body:titledString
  build := do
    let code : TSyntax `str := ⟨body.raw.getArg 1⟩
    when_page_build do
      checkSVGMarkup code.raw code.getString
      let content := code.getString
      let svg := textResourceDescriptor "svg" "svg" "image/svg+xml" content
      let value : SVGComponent := { title? := optionalComponentTitle body.raw, svg }
      let (env, _) := recordTextResource (← getEnv) "svg" "svg" "image/svg+xml" content
      setEnv env
      commitPageComponent (toJson value)

end ProofScript

}
