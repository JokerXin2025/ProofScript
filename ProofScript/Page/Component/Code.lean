import ProofScript.Page.I18n

open Lean Elab Command
open ProofScript

namespace ProofScript

/-- The optional `["language"]` before the content of `#page code`. -/
syntax codeLanguage := "[" str "]"

private structure CodeComponent where
  language : Option String := none
  content : String
deriving ToJson

structure CodeLeft where
  language : Option String := none
deriving ToJson, FromJson

private def stripIndent (source : String) : String :=
  let lines := source.splitOn "\n"
  let lines := if lines.head?.any (·.trimAscii.isEmpty) then lines.drop 1 else lines
  let lines := if lines.getLast?.any (·.trimAscii.isEmpty) then lines.dropLast else lines
  let indents := lines.filterMap fun line =>
    if line.trimAscii.isEmpty then none
    else some <| line.toList.takeWhile (· == ' ') |>.length
  let indent := indents.foldl Nat.min (indents.head?.getD 0)
  String.intercalate "\n" <| lines.map fun line => String.ofList (line.toList.drop indent)

/-- An empty language name means no language. -/
private def codeLanguageName (language : TSyntax ``codeLanguage) : Option String :=
  let name := ((language.raw.getArg 1).isStrLit?.getD "").trimAscii.toString
  if name.isEmpty then none else some name

/-- A standalone code block. The optional `["language"]` names the language shown on its label. -/
page_component "code" &"code" language?:(codeLanguage)? : source:str
  left CodeLeft := do
    return { language := language?.bind codeLanguageName }
  build := do
    when_page_build
      commitPageComponent
        (toJson ({ language := left.language, content := stripIndent source.getString } : CodeComponent))
        (keepSource := false)

end ProofScript
