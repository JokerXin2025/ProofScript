import ProofScript.Script.Recording.Expression
import ProofScript.Script.Recording.RecordEngine

open Lean Parser Elab Tactic


namespace ProofScript

/-- Elaborate and read an expression in the current recording context. -/
private def expression (context : RecordContext) (raw : Syntax) : TacticM RecordedValue := do
  let action : TacticM RecordedValue := do
    recordExpression (← elabTerm raw none)
  match context with
  | none => withMainContext action
  | some goal => goal.withContext action

/-- Read the type of an expression-capable input. -/
private def expressionType (context : RecordContext) (raw : Syntax) : TacticM RecordedValue := do
  let action : TacticM RecordedValue := do
    recordExpression (← Meta.inferType (← elabTerm raw none))
  match context with
  | none => withMainContext action
  | some goal => goal.withContext action

/-- Internal bridge for `record_param_type`; callers should normally use the
    recorder command rather than elaborating a parameter type themselves. -/
def recordParameterType (field : String) (value : TSyntax `term)
    (context : RecordContext := none) : TacticM RecordedValue :=
  recordValueFrom field (expressionType context value.raw)

namespace ParamRecorder
variable {α : Type}

scoped instance : RecordParameter (TSyntax `term) where
  record value context := expression context value.raw

scoped instance : RecordParameter (TSyntax `ident) where
  record value context := expression context value.raw

scoped instance : RecordParameter (TSyntax `str) where
  record value _ := return .plain <| Json.str value.getString

scoped instance : RecordParameter (TSyntax `num) where
  record value _ := return .plain <| toJson value.getNat

/- A separated parser produces Lean's typed separator array.  Its elements are
   ordinary syntax nodes, so the existing Array instance performs the actual
    record while this instance only removes the separator representation. -/
scoped instance [RecordParameter α] : RecordParameter (Array α) where
  record values context := return .array <| ← values.mapM (RecordParameter.record · context)

scoped instance [RecordParameter α] : RecordParameter (List α) where
  record values context := return .array <| ← values.toArray.mapM (RecordParameter.record · context)

scoped instance [RecordParameter α] : RecordParameter (Option α) where
  record value context := match value with
  | none       => return .plain (toJson "null")
  | some item  => RecordParameter.record item context

scoped instance {k sep} [RecordParameter (TSyntax k)] :
    RecordParameter (Syntax.TSepArray k sep) where
  record value context := RecordParameter.record value.getElems context

end ParamRecorder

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
