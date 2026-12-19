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
| argument (index : Nat) (precedence : Option Nat := none)
| binder (index layer : Nat)
| body (index depth : Nat) (precedence : Option Nat := none)
deriving BEq, ToJson

inductive TemplatePart where
| atom (value : TemplateAtom)
| modeSwitch (parts : Array TemplateAtom)
deriving BEq, ToJson

structure TemplateContent where
  mode : DisplayMode := .formula
  /-- Node precedence in 1–125. Text templates have none; the freezer fixes them at 100. -/
  precedence : Option Nat := none
  auto_arity : Bool := true
  /-- Number of leading arguments consumed by the template, counted in the template's own numbering;
      an absorb count `n` gives `n + 1`, and 0 means none. -/
  absorbed_arguments : Nat := 0
  parts : Array TemplatePart := #[]
deriving BEq, ToJson, Inhabited

declare_syntax_cat templateArgPrec (behavior := both)
syntax:0 &"arg" noWs ":" num "(" num ")" : templateArgPrec

declare_syntax_cat templateBodyPrec (behavior := both)
syntax:0 &"body" noWs ":" num "(" num "," num ")" : templateBodyPrec

declare_syntax_cat templateParamRef (behavior := both)
syntax:0 &"var" : templateParamRef
syntax:0 &"type" : templateParamRef

syntax templatePriority := ":" num

declare_syntax_cat templateAtom
syntax str : templateAtom
syntax templateParamRef : templateAtom
syntax "arg(" num ")" : templateAtom
syntax templateArgPrec : templateAtom
syntax "binder(" num "," num ")" : templateAtom
syntax "body(" num "," num ")" : templateAtom
syntax templateBodyPrec : templateAtom

declare_syntax_cat templateTextPart
syntax templateAtom : templateTextPart
syntax (name := templateInlineMath) &"$" templateAtom+ &"$" : templateTextPart
syntax templateRaw := &"raw"
syntax templateAbsorb := num
syntax (name := templateText) "template%" (templateRaw)? (templateAbsorb)? "{" templateTextPart* "}" : term
syntax (name := templateTextPriority) "template%" templatePriority (templateRaw)? (templateAbsorb)? "{" templateTextPart* "}" : term
syntax (name := templateFormula) "template%" (templatePriority)? (templateRaw)? (templateAbsorb)? "${" templateTextPart* "}$" : term

/-- Text templates have no precedence field, so their remaining fields sit one position earlier. -/
private def templateFields (stx : Syntax) : Option Syntax × Syntax × Syntax × Syntax :=
  if stx.isOfKind ``templateText then (none, stx[1], stx[2], stx[4])
  else (some stx[1], stx[2], stx[3], stx[5])

private def decodeTemplateAtom : TSyntax `templateAtom → CoreM TemplateAtom
| `(templateAtom| $text:str) => do
    if text.getString.contains '$' then
      throwErrorAt text "use $ ... $ outside strings for inline math; literal dollar signs are not supported"
    return .literal text.getString
| `(templateAtom| arg:$priority:num ($index:num)) => do
    if priority.getNat > 125 then throwErrorAt priority "precedence exceeds 125"
    return .argument index.getNat (some priority.getNat)
| `(templateAtom| arg($index:num)) =>
    return .argument index.getNat
| `(templateAtom| $arg:templateArgPrec) => do
    let priority : TSyntax `num := ⟨arg.raw[2]⟩
    let index : TSyntax `num := ⟨arg.raw[4]⟩
    if priority.getNat > 125 then throwErrorAt priority "precedence exceeds 125"
    return .argument index.getNat (some priority.getNat)
| `(templateAtom| binder($index:num, $layer:num)) => do
    if layer.getNat == 0 then
      throwErrorAt layer "binder layers start at 1"
    return .binder index.getNat layer.getNat
| `(templateAtom| $body:templateBodyPrec) => do
    let priority : TSyntax `num := ⟨body.raw[2]⟩
    let index : TSyntax `num := ⟨body.raw[4]⟩
    let depth : TSyntax `num := ⟨body.raw[6]⟩
    if priority.getNat > 125 then throwErrorAt priority "precedence exceeds 125"
    return .body index.getNat depth.getNat (some priority.getNat)
| `(templateAtom| body($index:num, $depth:num)) =>
    return .body index.getNat depth.getNat
| stx@`(templateAtom| $_:templateParamRef) =>
    throwErrorAt stx "var and type are only valid in parameter templates"
| stx =>
    throwErrorAt stx "expected a template fragment"

private def templateAbsorbCount? (absorb : Syntax) : Option Syntax :=
  absorb.getArgs[0]? >>= fun node => node.getArgs[0]?

private def rejectTextPrecedence (stx : Syntax) : CoreM Unit := do
  if stx.isOfKind ``templateTextPriority then
    throwErrorAt stx[1] "text templates do not take a precedence; their node precedence is fixed at 100"

private def slotPrecedence? : TemplateAtom → Option Nat
| .argument _ precedence | .body _ _ precedence => precedence
| _ => none

private def rejectTextSlot (stx : TSyntax `templateAtom) (segmentMode : DisplayMode) (atom : TemplateAtom) :
    CoreM Unit := do
  if segmentMode == .text && (slotPrecedence? atom).isSome then
    throwErrorAt stx "text segments have a fixed slot of 0; write arg(i) or body(i, d) here"

instance : InfoCodec TemplateContent where
  decode stx := do
    rejectTextPrecedence stx.raw
    unless stx.raw.isOfKind ``templateText || stx.raw.isOfKind ``templateFormula do
      throwErrorAt stx "expected a template% literal"
    let mode := if stx.raw.isOfKind ``templateText then DisplayMode.text else .formula
    let (priorityOpt, rawFlag, absorb, partsStx) := templateFields stx.raw
    let precedence ← match priorityOpt.bind (·.getArgs[0]?) with
      | none => pure none
      | some priority =>
        match priority[1].isNatLit? with
        | some value => pure (some value)
        | none => throwErrorAt priority "expected a numeric template precedence"
    if precedence.any (fun value => value == 0 || value > 125) then
      throwErrorAt stx.raw[1] "precedence must be between 1 and 125"
    if mode == .formula && precedence.isNone then
      throwErrorAt stx "formula templates require an explicit precedence in 1 to 125, written as template%:N"
    let absorbed ← match templateAbsorbCount? absorb with
      | none => pure 0
      | some count =>
        match count.isNatLit? with
        | some value => pure (value + 1)
        | none => throwErrorAt count "expected a natural number argument index"
    let mut result := #[]
    for item in partsStx.getArgs do
      let part : TSyntax `templateTextPart := ⟨item⟩
      match part with
      | `(templateTextPart| $atom:templateAtom) =>
        let decoded ← decodeTemplateAtom atom
        rejectTextSlot atom mode decoded
        result := result.push (.atom decoded)
      | _ =>
        unless part.raw.isOfKind ``templateInlineMath do
          throwErrorAt part "expected a template fragment or mode switch"
        let switched := if mode == .text then DisplayMode.formula else .text
        let atoms ← part.raw[1].getArgs.mapM fun atom => do
          let decoded ← decodeTemplateAtom ⟨atom⟩
          rejectTextSlot ⟨atom⟩ switched decoded
          pure decoded
        result := result.push (.modeSwitch atoms)
    let auto_arity := rawFlag.getArgs.isEmpty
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
| .argument index precedence => precedence.map (fun value => s!"arg:{value}({index})") |>.getD s!"arg({index})"
| .binder index layer => s!"binder({index}, {layer})"
| .body index depth precedence => precedence.map (fun value => s!"body:{value}({index}, {depth})") |>.getD s!"body({index}, {depth})"

/-- Inspection-only spelling, never parsed by a renderer. -/
def TemplateContent.display (content : TemplateContent) : String :=
  String.join <| content.parts.toList.map fun part =>
    match part with
    | .atom value => value.display
    | .modeSwitch values => "$" ++ String.join (values.toList.map TemplateAtom.display) ++ "$"

inductive DefinitionTemplateInstruction where
| literal (content : String)
| argument (index : Nat) (mode : DisplayMode) (precedence : Nat)
| binder (index depth : Nat) (mode : DisplayMode)
| body (index depth : Nat) (mode : DisplayMode) (precedence : Nat)
| modeSwitch (mode : DisplayMode) (instructions : Array DefinitionTemplateInstruction)
deriving BEq

private partial def instructionJson : DefinitionTemplateInstruction → Json
| .literal content => json% { kind: "literal", content: $content }
| .argument index mode precedence => json% { kind: "argument", index: $index, mode: $mode,
    precedence: $precedence }
| .binder index depth mode => json% { kind: "binder", index: $index, depth: $depth, mode: $mode }
| .body index depth mode precedence => json% { kind: "body", index: $index, depth: $depth, mode: $mode,
    precedence: $precedence }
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
| varRef
| typeRef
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
    | `(templateParamRef| var) => return .varRef
    | `(templateParamRef| type) => return .typeRef
    | _ => throwErrorAt ref "expected var or type"
| `(templateAtom| arg($index:num)) =>
    return .argument index.getNat
| stx@`(templateAtom| arg:$_:num ($_:num))
| stx@`(templateAtom| $_:templateArgPrec)
| stx@`(templateAtom| binder($_:num, $_:num))
| stx@`(templateAtom| $_:templateBodyPrec)
| stx@`(templateAtom| body($_:num, $_:num)) =>
    throwErrorAt stx "parameter templates support var, type and arg(n) only"
| stx =>
    throwErrorAt stx "expected a parameter template fragment"

instance : InfoCodec ParameterTemplateContent where
  decode stx := do
    rejectTextPrecedence stx.raw
    unless stx.raw.isOfKind ``templateText || stx.raw.isOfKind ``templateFormula do
      throwErrorAt stx "expected a template% literal"
    let mode := if stx.raw.isOfKind ``templateText then DisplayMode.text else .formula
    let (priorityOpt, rawFlag, absorb, partsStx) := templateFields stx.raw
    if priorityOpt.any (·.getArgs[0]?.isSome) then
      throwErrorAt stx.raw[1] "parameter templates do not take a precedence"
    if (templateAbsorbCount? absorb).isSome then
      throwErrorAt absorb "parameter templates do not take an absorb count"
    let mut result := #[]
    for item in partsStx.getArgs do
      let part : TSyntax `templateTextPart := ⟨item⟩
      match part with
      | `(templateTextPart| $atom:templateAtom) =>
        result := result.push (.atom (← decodeParameterTemplateAtom atom))
      | _ =>
        unless part.raw.isOfKind ``templateInlineMath do
          throwErrorAt part "expected a template fragment or mode switch"
        let atoms ← part.raw[1].getArgs.mapM fun atom => decodeParameterTemplateAtom ⟨atom⟩
        result := result.push (.modeSwitch atoms)
    return { mode, auto_arity := rawFlag.getArgs.isEmpty, parts := result }

def ParameterTemplateContent.atoms (content : ParameterTemplateContent) : Array ParameterTemplateAtom :=
  content.parts.flatMap fun part =>
    match part with
    | .atom value => #[value]
    | .modeSwitch values => values

private def ParameterTemplateAtom.display : ParameterTemplateAtom → String
| .literal text => text
| .varRef => "var"
| .typeRef => "type"
| .argument index => s!"arg({index})"

/-- Inspection-only spelling, never parsed by a renderer. -/
def ParameterTemplateContent.display (content : ParameterTemplateContent) : String :=
  String.join <| content.parts.toList.map fun part =>
    match part with
    | .atom value => value.display
    | .modeSwitch values => "$" ++ String.join (values.toList.map ParameterTemplateAtom.display) ++ "$"

inductive ParameterTemplateInstruction where
| literal (content : String)
| varRef (mode : DisplayMode)
| typeRef (mode : DisplayMode)
| argument (index : Nat) (mode : DisplayMode)
| modeSwitch (mode : DisplayMode) (instructions : Array ParameterTemplateInstruction)
deriving BEq

private partial def parameterInstructionJson : ParameterTemplateInstruction → Json
| .literal content => json% { kind: "literal", content: $content }
| .varRef mode => json% { kind: "var", mode: $mode }
| .typeRef mode => json% { kind: "type", mode: $mode }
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
