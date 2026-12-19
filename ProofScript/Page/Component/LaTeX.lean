import ProofScript.Page.Core
import ProofScript.Output.Path
import ProofScript.Page.I18n
import ProofScript.Page.Component.Basic

open Lean


#page elab {

namespace ProofScript

private structure LatexSource where
  lang : String := "latex"
  code : String
deriving ToJson

private structure LatexComponent where
  title? : Option String := none
  svg : Json
  source : LatexSource
deriving ToJson

-- dvisvgm normally unions the declared TikZ picture box with the extent of
-- the raw SVG emitted by pgf.  For TikZ-CD diagrams the two are computed
-- differently, which leaves a large empty strip on the right of the diagram
-- and makes the rendered figure look left-shifted.  Locking the bounding box
-- to the declared picture box keeps the SVG tight around the diagram.
private def latexPreamble := r#"\documentclass[border=2pt,varwidth]{standalone}
\def\pgfsysdriver{pgfsys-dvisvgm.def}
\usepackage{amsmath,amssymb,bm,mathrsfs}
\usepackage{tikz,tikz-cd,graphicx,booktabs,array,longtable,tabularx,multirow,mathrsfs}
\usepackage[fontset=fandol]{ctex}
\usetikzlibrary{cd}
\usepackage{etoolbox}
\makeatletter
\patchcmd{\pgfsys@typesetpicturebox}
  {\special{dvisvgm:bbox \pgf@sys@tonumber\pgf@picmaxx\space\pgf@sys@tonumber\pgf@picmaxy}}
  {\special{dvisvgm:bbox \pgf@sys@tonumber\pgf@picmaxx\space\pgf@sys@tonumber\pgf@picmaxy}%
   \special{dvisvgm:bbox lock}}
  {}{\typeout{ProofScript: dvisvgm bbox lock patch not applied}}
\patchcmd{\pgfsys@typesetpicturebox}
  {\fi\box#1}
  {\fi\box#1\ifpgf@sys@svg@inpicture\else\special{dvisvgm:bbox unlock}\fi}
  {}{\typeout{ProofScript: dvisvgm bbox unlock patch not applied}}
\makeatother
"#

private def cleanSvg (raw : String) : String :=
  let lines := raw.splitOn "\n"
  let afterStart := lines.dropWhile fun line => !(line.startsWith "<svg")
  String.intercalate "\n" <|
    match afterStart.findIdx? fun line => line.startsWith "</svg>" with
    | some index => afterStart.take (index + 1)
    | none => afterStart

private def processError (name : String) (output : IO.Process.Output) : String :=
  let details :=
    if output.stderr.trimAscii.isEmpty then output.stdout
    else output.stderr
  s!"{name} failed with exit code {output.exitCode}:\n{details}"

open IO.FS in
def compileLatexToSvg (source : String) : IO String :=
  withTempDir fun dir => do
    writeFile (dir / "component.tex") <|
      latexPreamble ++ "\\begin{document}\n" ++ source ++ "\n\\end{document}\n"
    let latex ← IO.Process.output {
      cmd := "latex"
      args := #["-interaction=nonstopmode", "-halt-on-error", "component.tex"]
      cwd := some dir
    }
    unless latex.exitCode == 0 do
      throw <| IO.userError (processError "latex" latex)
    let dvisvgm ← IO.Process.output {
      cmd := "dvisvgm"
      args := #["--no-fonts", "--exact", "-o", "component.svg", "component.dvi"]
      cwd := some dir
    }
    unless dvisvgm.exitCode == 0 do
      throw <| IO.userError (processError "dvisvgm" dvisvgm)
    cleanSvg <$> readFile (dir / "component.svg")

/-- A standalone LaTeX diagram compiled to SVG. Its optional title and its source are translatable. -/
page_component "latex" &"latex" : body:titledString
  build := do
    let code : TSyntax `str := ⟨body.raw.getArg 1⟩
    when_page_build
      let content ← Lean.Elab.Command.liftIO <| compileLatexToSvg code.getString
      let svg := textResourceDescriptor "svg" "svg" "image/svg+xml" content
      let value : LatexComponent := {
        title? := optionalComponentTitle body.raw, svg, source := { code := code.getString.trimAscii.toString } }
      let (env, _) := recordTextResource (← getEnv) "svg" "svg" "image/svg+xml" content
      setEnv env
      commitPageComponent (toJson value) (keepSource := false)

}
