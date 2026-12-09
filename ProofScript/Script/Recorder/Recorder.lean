import ProofScript.Script.Recorder.Value

open Lean Parser Elab Tactic


namespace ProofScript

/-- Select which side of a recorded proof step owns a theorem context. -/
inductive ContextPosition where
  | before
  | after

/-- Record an already elaborated ordinary value. -/
class RecordValue (α : Type) where
  record : α → Lean.Elab.Tactic.TacticM RecordedValue

/- Record a syntax-level script parameter in a selected goal context. -/
class RecordParameter (α : Type) where
  record : α → RecordContext → Lean.Elab.Tactic.TacticM RecordedValue

/-- Record the elaborated type of a syntax-level script parameter. -/
class RecordParameterType (α : Type) where
  record : α → RecordContext → Lean.Elab.Tactic.TacticM RecordedValue

section
variable {α : Type}

instance : RecordValue RecordedValue where
  record value := return value

instance : RecordValue Json where
  record value := return .plain value

instance : RecordValue String where
  record value := return .plain <| toJson value

instance : RecordValue Bool where
  record value := return .plain <| toJson (if value then "true" else "false")

instance : RecordValue Nat where
  record value := return .plain <| toJson value

instance : RecordValue Int where
  record value := return .plain <| toJson value

instance : RecordValue Expr where
  record value := return .expr <| ← captureExpression value

instance [RecordValue α] : RecordValue (Array α) where
  record values := return .array <| ← values.mapM RecordValue.record

instance [RecordValue α] : RecordValue (List α) where
  record values := return .array <| ← values.toArray.mapM RecordValue.record

instance [RecordValue α] : RecordValue (Option α) where
  record
  | none      => return .plain <| toJson "null"
  | some item => RecordValue.record item

end

/-- Elaborate and read an expression in the current recording context. -/
private def expression (context : RecordContext) (raw : Syntax) : TacticM RecordedValue := do
  let action := do
    RecordValue.record (← elabTerm raw none)
  match context with
  | none => withMainContext action
  | some goal => goal.withContext action

/-- Read the type of an expression-capable input. -/
private def expressionType (context : RecordContext) (raw : Syntax) : TacticM RecordedValue := do
  let action := do
    RecordValue.record (← Meta.inferType (← elabTerm raw none))
  match context with
  | none => withMainContext action
  | some goal => goal.withContext action

variable {α : Type}

instance : RecordParameter (TSyntax `term) where
  record value context := expression context value.raw

instance : RecordParameterType (TSyntax `term) where
  record value context := expressionType context value.raw

instance : RecordParameter (TSyntax `ident) where
  record value context := expression context value.raw

instance : RecordParameterType (TSyntax `ident) where
  record value context := expressionType context value.raw

instance : RecordParameter (TSyntax `str) where
  record value _ := return .plain <| Json.str value.getString

instance : RecordParameterType (TSyntax `str) where
  record _ _ := RecordValue.record (mkConst ``String)

instance : RecordParameter (TSyntax `num) where
  record value _ := return .plain <| toJson value.getNat

instance : RecordParameterType (TSyntax `num) where
  record _ _ := RecordValue.record (mkConst ``Nat)

/- A separated parser produces Lean's typed separator array.  Its elements are
   ordinary syntax nodes, so the existing Array instance performs the actual
    record while this instance only removes the separator representation. -/
instance [RecordParameter α] : RecordParameter (Array α) where
  record values context := return .array <| ← values.mapM (RecordParameter.record · context)

instance [RecordParameterType α] : RecordParameterType (Array α) where
  record values context := return .array <| ← values.mapM (RecordParameterType.record · context)

instance [RecordParameter α] : RecordParameter (List α) where
  record values context := return .array <| ← values.toArray.mapM (RecordParameter.record · context)

instance [RecordParameterType α] : RecordParameterType (List α) where
  record values context := return .array <| ← values.toArray.mapM (RecordParameterType.record · context)

instance [RecordParameter α] : RecordParameter (Option α) where
  record value context := match value with
  | none       => return .plain (toJson "null")
  | some item  => RecordParameter.record item context

instance [RecordParameterType α] : RecordParameterType (Option α) where
  record value context := match value with
  | none       => return .plain (toJson "null")
  | some item  => RecordParameterType.record item context

instance {k sep} [RecordParameter (TSyntax k)] :
    RecordParameter (Syntax.TSepArray k sep) where
  record value context := RecordParameter.record value.getElems context

instance {k sep} [RecordParameterType (TSyntax k)] :
    RecordParameterType (Syntax.TSepArray k sep) where
  record value context := RecordParameterType.record value.getElems context

/-- Preserve the configuration code without interpreting individual options. -/
def captureConfig (value : TSyntax `Lean.Parser.Tactic.optConfig) : String :=
  (value.raw.reprint.getD "").trimAscii.toString

/-- Capture explicitly selected locations; `at *` is a single marker. -/
def captureLocation (value : Option Syntax) : TacticM (Array RecordedValue) :=
  withoutModifyingState' <| Term.withoutErrToSorry <| withoutRecover do
    let some raw := value | return #[]
    let value : TSyntax `location := ⟨raw⟩
    match expandLocation value.raw with
    | .wildcard => return #[.plain (toJson "all")]
    | .targets hypotheses target =>
        let expressions ← hypotheses.mapM (expression none)
        return if target then expressions.push (.plain (toJson "target")) else expressions

/-- Capture rewrite rule expressions in one elaboration snapshot. -/
def captureRewriteRules (value : TSyntax `rwRuleSeq) : TacticM (Array RecordedValue) :=
  withoutModifyingState' <| Term.withoutErrToSorry <| withoutRecover do
    let `(rwRuleSeq| [$rules,*]) := value
      | throwErrorAt value "invalid rewrite rules"
    let mut expressions := #[]
    for rule in rules.getElems do
      let rule := rule.raw
      unless rule.getKind == ``Parser.Tactic.rwRule do throwErrorAt rule "invalid rewrite rule"
      expressions := expressions.push (← expression none rule[1])
    return expressions

/-- Capture one aligned row for each simp argument, including inapplicable slots. -/
def captureSimpArguments (value : TSyntax `simpArgs) : TacticM
    (Array String × Array String × Array String × Array String × Array RecordedValue) :=
  withoutModifyingState' <| Term.withoutErrToSorry <| withoutRecover do
    let `(simpArgs| [$args,*]) := value
      | throwErrorAt value "invalid simp arguments"
    let mut kinds := #[]
    let mut names := #[]
    let mut phases := #[]
    let mut directions := #[]
    let mut expressions := #[]
    for arg in args.getElems do
      let arg := arg.raw
      if arg.getKind == ``Parser.Tactic.simpStar then
        kinds := kinds.push "star"
        names := names.push "not applicable"
        phases := phases.push "not applicable"
        directions := directions.push "not applicable"
        expressions := expressions.push (.plain (toJson "not applicable"))
      else if arg.getKind == ``Parser.Tactic.simpErase then
        let raw := arg[1]
        -- Simprocs have names but need not elaborate as terms. Restore even a
        -- successful optional attempt before continuing with the next argument.
        let value ← try
            withoutModifyingState' <| Term.withoutErrToSorry <| withoutRecover <| expression none raw
          catch _ =>
            pure (.plain (toJson "not applicable"))
        let label := if raw.isIdent then raw.getId.eraseMacroScopes.toString
          else raw.reprint.getD (reprStr raw)
        kinds := kinds.push "erase"
        names := names.push label
        phases := phases.push "not applicable"
        directions := directions.push "not applicable"
        expressions := expressions.push value
      else if arg.getKind == ``Parser.Tactic.simpLemma then
        let phase := if !arg[0].isNone && arg[0][0].getKind == ``Parser.Tactic.simpPre then "pre" else "post"
        kinds := kinds.push "lemma"
        names := names.push "not applicable"
        phases := phases.push phase
        directions := directions.push (if arg[1].isNone then "forward" else "backward")
        expressions := expressions.push (← expression none arg[2])
      else throwErrorAt arg "unsupported simp argument"
    return (kinds, names, phases, directions, expressions)

end ProofScript
