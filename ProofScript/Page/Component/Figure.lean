import ProofScript.Page.I18n
import ProofScript.Page.Component.Basic

open Lean Elab Command


#page elab {

namespace ProofScript

private structure FigureComponent where
  title? : Option String := none
  path : String
  extension : String
deriving ToJson

structure FigureLeft where
  path : String
  extension : String
deriving ToJson, FromJson

/-- Validate a relative figure resource path and return it with its extension. -/
private def figureResource (ref : Syntax) (pathValue : String) : CommandElabM (String × String) := do
  let filePath := System.FilePath.mk pathValue
  if filePath.isAbsolute then
    throwErrorAt ref "#page figure requires a relative resource path"
  let some extension := filePath.extension
    | throwErrorAt ref "#page figure resource path must include a file extension"
  return (pathValue, extension)

/-- A figure whose path is fixed by the page; its optional title is translatable. -/
page_component "figure" &"figure" path:str : titleOpt?:componentTitleOpt
  left FigureLeft := do
    let (pathValue, extension) ← figureResource path.raw path.getString
    return { path := pathValue, extension }
  build := do
    let value : FigureComponent := {
      title? := optionalComponentTitle titleOpt?.raw, path := left.path, extension := left.extension }
    when_page_build
      commitPageComponent (toJson value) (keepSource := false)

}
