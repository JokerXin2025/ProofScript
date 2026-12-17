import ProofScript.Core.Codec

open Lean

namespace ProofScript

inductive DisplayMode where
| text
| formula
deriving BEq, ToJson, InfoCodec, Inhabited

/-- Typed template fragments; body selection never depends on counting @ signs. -/
inductive TemplateAtom where
| literal (content : String)
 | argument (index : Nat) (max_precedence : Bool := false) (precedence : Option Nat := none)
 | binder (index layer : Nat)
 | body (index depth : Nat) (max_precedence : Bool := false) (precedence : Option Nat := none)
deriving BEq, ToJson

inductive TemplatePart where
| atom (value : TemplateAtom)
| modeSwitch (parts : Array TemplateAtom)
deriving BEq, ToJson

structure TemplateContent where
  mode : DisplayMode := .formula
  precedence : Option Nat := none
  auto_arity : Bool := true
  /-- Number of leading raw arguments consumed by the template; `raw n` gives `n + 1`, and 0 means none. -/
  absorbed_arguments : Nat := 0
  parts : Array TemplatePart := #[]
deriving BEq, ToJson, Inhabited

declare_syntax_cat templateArgPrec (behavior := both)
syntax:0 &"arg" noWs ":" num "(" num ")" : templateArgPrec

declare_syntax_cat templateBodyPrec (behavior := both)
syntax:0 &"body" noWs ":" num "(" num "," num ")" : templateBodyPrec

declare_syntax_cat templateParamRef (behavior := both)
syntax:0 &"self" : templateParamRef
syntax:0 &"type" : templateParamRef

syntax templatePriority := ":" num

declare_syntax_cat templateAtom
syntax str : templateAtom
syntax templateParamRef : templateAtom
syntax "arg(" num ")" : templateAtom
syntax "arg!(" num ")" : templateAtom
syntax templateArgPrec : templateAtom
syntax "binder(" num "," num ")" : templateAtom
syntax "body(" num "," num ")" : templateAtom
syntax "body!(" num "," num ")" : templateAtom
syntax templateBodyPrec : templateAtom

declare_syntax_cat templateTextPart
syntax templateAtom : templateTextPart
syntax (name := templateInlineMath) &"$" templateAtom+ &"$" : templateTextPart
syntax templateRaw := &"raw" (num)?
syntax (name := templateText) "template%" (templatePriority)? (templateRaw)? "{" templateTextPart* "}" : term
syntax (name := templateFormula) "template%" (templatePriority)? (templateRaw)? "${" templateTextPart* "}$" : term

private def decodeTemplateAtom : TSyntax `templateAtom → CoreM TemplateAtom
| `(templateAtom| $text:str) => do
    if text.getString.contains '$' then
      throwErrorAt text "use $ ... $ outside strings for inline math; literal dollar signs are not supported"
    return .literal text.getString
| `(templateAtom| arg:$priority:num ($index:num)) => do
    if priority.getNat > Parser.maxPrec then throwErrorAt priority "precedence exceeds Lean's parser maximum"
    return .argument index.getNat false (some priority.getNat)
| `(templateAtom| arg($index:num)) =>
    return .argument index.getNat
| `(templateAtom| arg!($index:num)) =>
    return .argument index.getNat true
| `(templateAtom| $arg:templateArgPrec) => do
    let priority : TSyntax `num := ⟨arg.raw[2]⟩
    let index : TSyntax `num := ⟨arg.raw[4]⟩
    if priority.getNat > Parser.maxPrec then throwErrorAt priority "precedence exceeds Lean's parser maximum"
    return .argument index.getNat false (some priority.getNat)
| `(templateAtom| binder($index:num, $layer:num)) => do
    if layer.getNat == 0 then
      throwErrorAt layer "binder layers start at 1"
    return .binder index.getNat layer.getNat
| `(templateAtom| $body:templateBodyPrec) => do
    let priority : TSyntax `num := ⟨body.raw[2]⟩
    let index : TSyntax `num := ⟨body.raw[4]⟩
    let depth : TSyntax `num := ⟨body.raw[6]⟩
    if priority.getNat > Parser.maxPrec then throwErrorAt priority "precedence exceeds Lean's parser maximum"
    return .body index.getNat depth.getNat false (some priority.getNat)
| `(templateAtom| body($index:num, $depth:num)) =>
    return .body index.getNat depth.getNat
| `(templateAtom| body!($index:num, $depth:num)) =>
    return .body index.getNat depth.getNat true
| stx@`(templateAtom| $_:templateParamRef) =>
    throwErrorAt stx "self and type are only valid in parameter templates"
| stx =>
    throwErrorAt stx "expected a template fragment"

private def templateRawCount? (raw : Syntax) : Option Syntax :=
  raw.getArgs[0]? >>= fun rawNode => rawNode[1].getArgs[0]?

instance : InfoCodec TemplateContent where
  decode stx := do
    unless stx.raw.isOfKind ``templateText || stx.raw.isOfKind ``templateFormula do
      throwErrorAt stx "expected a template% literal"
    let mode := if stx.raw.isOfKind ``templateText then DisplayMode.text else .formula
    let precedence ← match stx.raw[1].getArgs[0]? with
      | none => pure none
      | some priority =>
        match priority[1].isNatLit? with
        | some value => pure (some value)
        | none => throwErrorAt priority "expected a numeric template precedence"
    if precedence.any (· > Parser.maxPrec) then
      throwErrorAt stx.raw[1] "precedence exceeds Lean's parser maximum"
    let absorbed ← match templateRawCount? stx.raw[2] with
      | none => pure 0
      | some count =>
        match count.isNatLit? with
        | some value => pure (value + 1)
        | none => throwErrorAt count "expected a natural number argument index"
    let mut result := #[]
    for raw in stx.raw[4].getArgs do
      let part : TSyntax `templateTextPart := ⟨raw⟩
      match part with
      | `(templateTextPart| $atom:templateAtom) =>
        result := result.push (.atom (← decodeTemplateAtom atom))
      | _ =>
        unless part.raw.isOfKind ``templateInlineMath do
          throwErrorAt part "expected a template fragment or mode switch"
        let atoms ← part.raw[1].getArgs.mapM fun atom => decodeTemplateAtom ⟨atom⟩
        result := result.push (.modeSwitch atoms)
    let auto_arity := stx.raw[2].getArgs.isEmpty
    return { mode, precedence, auto_arity, absorbed_arguments := absorbed, parts := result }

def TemplateContent.atoms (content : TemplateContent) : Array TemplateAtom :=
  content.parts.flatMap fun part =>
    match part with
    | .atom value => #[value]
    | .modeSwitch values => values

def DisplayMode.flip : DisplayMode → DisplayMode
| .text => .formula
| .formula => .text

private def TemplateAtom.display : TemplateAtom → String
| .literal text => text
| .argument index max precedence => precedence.map (fun value => s!"arg:{value}({index})") |>.getD s!"arg{if max then "!" else ""}({index})"
| .binder index layer => s!"binder({index}, {layer})"
| .body index depth max precedence => precedence.map (fun value => s!"body:{value}({index}, {depth})") |>.getD s!"body{if max then "!" else ""}({index}, {depth})"

/-- Inspection-only spelling, never parsed by a renderer. -/
def TemplateContent.display (content : TemplateContent) : String :=
  String.join <| content.parts.toList.map fun part =>
    match part with
    | .atom value => value.display
    | .modeSwitch values => "$" ++ String.join (values.toList.map TemplateAtom.display) ++ "$"

inductive DefinitionTemplateInstruction where
| literal (content : String)
| argument (index : Nat) (mode : DisplayMode) (max_precedence : Bool := false) (precedence : Option Nat := none)
| binder (index depth : Nat) (mode : DisplayMode)
| body (index depth : Nat) (mode : DisplayMode) (max_precedence : Bool := false) (precedence : Option Nat := none)
| modeSwitch (mode : DisplayMode) (instructions : Array DefinitionTemplateInstruction)
deriving BEq

private partial def instructionJson : DefinitionTemplateInstruction → Json
| .literal content => json% { kind: "literal", content: $content }
| .argument index mode max precedence => json% { kind: "argument", index: $index, mode: $mode,
    max_precedence: $max, precedence: $precedence }
| .binder index depth mode => json% { kind: "binder", index: $index, depth: $depth, mode: $mode }
| .body index depth mode max precedence => json% { kind: "body", index: $index, depth: $depth, mode: $mode,
    max_precedence: $max, precedence: $precedence }
| .modeSwitch mode instructions => json% { kind: "mode_switch", mode: $mode,
    instructions: $(instructions.map instructionJson) }

instance : ToJson DefinitionTemplateInstruction := ⟨instructionJson⟩

def DefinitionTemplateInstruction.flatten (instructions : Array DefinitionTemplateInstruction) :
    Array DefinitionTemplateInstruction :=
  instructions.flatMap fun instruction =>
    match instruction with
    | .modeSwitch _ children => children
    | other => #[other]

inductive ParameterTemplateAtom where
| literal (content : String)
| selfVar
| selfType
| argument (index : Nat)
deriving BEq, ToJson

inductive ParameterTemplatePart where
| atom (value : ParameterTemplateAtom)
| modeSwitch (parts : Array ParameterTemplateAtom)
deriving BEq, ToJson

structure ParameterTemplateContent where
  mode : DisplayMode := .formula
  auto_arity : Bool := true
  parts : Array ParameterTemplatePart := #[]
deriving BEq, ToJson, Inhabited

private def decodeParameterTemplateAtom : TSyntax `templateAtom → CoreM ParameterTemplateAtom
| `(templateAtom| $text:str) => do
    if text.getString.contains '$' then
      throwErrorAt text "use $ ... $ outside strings for inline math; literal dollar signs are not supported"
    return .literal text.getString
| `(templateAtom| $ref:templateParamRef) => do
    match ref with
    | `(templateParamRef| self) => return .selfVar
    | `(templateParamRef| type) => return .selfType
    | _ => throwErrorAt ref "expected self or type"
| `(templateAtom| arg($index:num)) =>
    return .argument index.getNat
| stx@`(templateAtom| arg:$_:num ($_:num))
| stx@`(templateAtom| arg!($_:num))
| stx@`(templateAtom| $_:templateArgPrec)
| stx@`(templateAtom| binder($_:num, $_:num))
| stx@`(templateAtom| $_:templateBodyPrec)
| stx@`(templateAtom| body($_:num, $_:num))
| stx@`(templateAtom| body!($_:num, $_:num)) =>
    throwErrorAt stx "parameter templates support self, type and arg(n) only"
| stx =>
    throwErrorAt stx "expected a parameter template fragment"

instance : InfoCodec ParameterTemplateContent where
  decode stx := do
    unless stx.raw.isOfKind ``templateText || stx.raw.isOfKind ``templateFormula do
      throwErrorAt stx "expected a template% literal"
    let mode := if stx.raw.isOfKind ``templateText then DisplayMode.text else .formula
    if stx.raw[1].getArgs[0]?.isSome then
      throwErrorAt stx.raw[1] "parameter templates do not take a precedence"
    if (templateRawCount? stx.raw[2]).isSome then
      throwErrorAt stx.raw[2] "parameter templates do not take a raw argument count"
    let mut result := #[]
    for raw in stx.raw[4].getArgs do
      let part : TSyntax `templateTextPart := ⟨raw⟩
      match part with
      | `(templateTextPart| $atom:templateAtom) =>
        result := result.push (.atom (← decodeParameterTemplateAtom atom))
      | _ =>
        unless part.raw.isOfKind ``templateInlineMath do
          throwErrorAt part "expected a template fragment or mode switch"
        let atoms ← part.raw[1].getArgs.mapM fun atom => decodeParameterTemplateAtom ⟨atom⟩
        result := result.push (.modeSwitch atoms)
    return { mode, auto_arity := stx.raw[2].getArgs.isEmpty, parts := result }

def ParameterTemplateContent.atoms (content : ParameterTemplateContent) : Array ParameterTemplateAtom :=
  content.parts.flatMap fun part =>
    match part with
    | .atom value => #[value]
    | .modeSwitch values => values

private def ParameterTemplateAtom.display : ParameterTemplateAtom → String
| .literal text => text
| .selfVar => "self"
| .selfType => "type"
| .argument index => s!"arg({index})"

/-- Inspection-only spelling, never parsed by a renderer. -/
def ParameterTemplateContent.display (content : ParameterTemplateContent) : String :=
  String.join <| content.parts.toList.map fun part =>
    match part with
    | .atom value => value.display
    | .modeSwitch values => "$" ++ String.join (values.toList.map ParameterTemplateAtom.display) ++ "$"

inductive ParameterTemplateInstruction where
| literal (content : String)
| selfVar (mode : DisplayMode)
| selfType (mode : DisplayMode)
| argument (index : Nat) (mode : DisplayMode)
| modeSwitch (mode : DisplayMode) (instructions : Array ParameterTemplateInstruction)
deriving BEq

private partial def parameterInstructionJson : ParameterTemplateInstruction → Json
| .literal content => json% { kind: "literal", content: $content }
| .selfVar mode => json% { kind: "self", mode: $mode }
| .selfType mode => json% { kind: "type", mode: $mode }
| .argument index mode => json% { kind: "argument", index: $index, mode: $mode }
| .modeSwitch mode instructions => json% { kind: "mode_switch", mode: $mode,
    instructions: $(instructions.map parameterInstructionJson) }

instance : ToJson ParameterTemplateInstruction := ⟨parameterInstructionJson⟩

def ParameterTemplateInstruction.flatten (instructions : Array ParameterTemplateInstruction) :
    Array ParameterTemplateInstruction :=
  instructions.flatMap fun instruction =>
    match instruction with
    | .modeSwitch _ children => children
    | other => #[other]

end ProofScript
