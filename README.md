# ProofScript

ProofScript is a compile-time language extension for [Lean 4](https://lean-lang.org/).
It provides a structured, extensible, and semantically enriched proof DSL that records Lean's live proof goals, tactic arguments, and branch structure and exports them as JSON.
ProofScript also integrates page components such as ProofText body content, theorem statements, images, and LaTeX SVG. Page builds compile and export this data as JSON for renderers or other downstream tools to consume.

## Table of Contents

- [Quick Start](#quick-start)
- [Formal Proofs](#formal-proofs)
- [ProofText](#prooftext)
- [Automatic Reference Management](#automatic-reference-management)
- [Other Page Components](#other-page-components)
- [Unified Info Configuration](#unified-info-configuration)
- [Page Export](#page-export)
- [Requirements](#requirements)
- [Current Limitations](#current-limitations)
- [Related Documentation](#related-documentation)
- [PS4HTML Site Generator](#ps4html-site-generator)

## Quick Start

PS4HTML is included in this repository under [`tools/ps4html/`](tools/ps4html/). Install the site tool
from the repository root with Python 3.11+ (preferably in a virtual environment):

```sh
python3 -m pip install -e ./tools/ps4html
```

After configuring the Lean project's ProofScript dependency and running `lake update`, use
`lake build MyLibrary:ps4html` (replace `MyLibrary` with your Lean library name) to generate
`.PS4HTML/build/index.html`, then `ps4html serve` to preview it.
See the [PS4HTML guide](tools/ps4html/README.md).
Computation pages additionally need Node, Emscripten, and a matching Lean/Wasm runtime.
Each script step has framework-owned `$ruleId` and `$branches`; recorder-owned fields such as `$target_before` and `$target_after` use tagged values. Rebuild old exports; see [Page Export](#page-export).

Add ProofScript as a dependency in `lakefile.toml` and run `lake update`. You can then use it in a Lean project.

```lean
import ProofScript

#page (label := introduction) title { Introduction }

#page text {
This page contains a recorded theorem. See \thm{mainResult}.
}

#page theorem mainResult (P : Prop) (h : P) : P := script
  assumption
theorem_info mainResult { names := [{ lang := en, value := "Main Result" }] }

#page references

```

Assuming the Lean file above is `./Project/Module/Page.lean`, the proof and page information will be exported after compilation to, respectively:

```text
./.ProofScript/pages/Project/Module/Page.json
./.ProofScript/proofs/Project/Module/Page/<encoded-declaration>.json
```

## Formal Proofs

### Native Page Theorems and Lemmas

`#page theorem` and `#page lemma` accept the same non-`mutual` declaration
syntax as Lean's native `theorem` and `lemma` commands. This includes
documentation comments, attributes, visibility modifiers, explicit universe
parameters, ordinary/implicit/instance/anonymous binders, term proofs,
`by` proofs, equation declarations, `where` declarations, `termination_by`,
and `decreasing_by`:

```lean
/-- A page theorem can keep its native Lean declaration header. -/
@[simp] protected #page theorem native_refl.{u} {α : Sort u}
    (x : α) : x = x := by
  rfl

#page theorem equation_refl : (n : Nat) → n = n
  | _ => rfl

#page theorem with_where (n : Nat) : n = n := by
  exact local_refl n
where
  local_refl (n : Nat) : n = n := by
    rfl
```

Native bodies are elaborated by Lean's theorem elaborator without being copied
into a ProofScript helper. Equation compilation, recursive calls, termination
checking, and native modifier semantics therefore remain Lean's responsibility.
The resulting declaration is an ordinary Lean theorem/lemma and keeps its
public name, type, universe levels, attributes, and visibility.

Native `term` and `by` proofs export a **code-only** proof resource: the
statement, source, semantic code, and expression table are
available, but there is no recorded script-step array. To record ProofScript
steps, use the explicit `:= script` form instead:

```lean
#page theorem recorded (P : Prop) (h : P) : P := script
  assumption
```

The script path retains its internal helper and recorder implementation while
the public theorem/lemma and all page metadata continue to use the declared
name. `:= by` is ordinary Lean tactic mode; it does not implicitly enable
ProofScript script tactics. The exported page component is tagged `theorem`
or `lemma` according to the command.

### Script Mode

ProofScript introduces script mode, initiated by `:= script`, as an alternative to tactic mode. Within `:= script`, users write script tactic names without prefixes; the framework automatically rewrites them to the internal execution entry point `script_<name>` and uses `_script_<name>` while recording. Its syntax is consistent with tactic mode (and is in fact built on tactic mode). Script mode broadly contains the following three kinds of basic elements:

1. Steps: `intro`, `apply`, and others serve as logical units in formal proofs and carry stronger semantics than ordinary Lean tactics.
2. Strategies: `split_and`, `contra`, `induction`, and others determine the proof structure at a high level and share a uniform syntax.
3. Metadata: `remark`, `stage`, and others embed explanatory text, diagrams, and other metadata in proof scripts.

These three kinds of elements are collectively called script tactics. These constraints make proof scripts more suitable for stable mapping to natural language or interactive presentations while retaining Lean's formal verification capabilities. The following code provides a complete example.

```lean
theorem implicationChain
    (P Q R : Prop) (hPQ : P → Q) (hQR : Q → R) : P → R := script
  intro hP
  infer
    P => Q := hPQ hP
    => R := hQR ?_
```

### Built-in ProofScript Tactics

#### Steps

##### Native Lean Tactics

The core module wraps the following Lean tactics. Only the simplified syntax listed here is supported:

| Tactic | Effect |
| :- | :- |
| `assumption` | Closes the goal using a matching hypothesis from the context |
| `change t` | Replaces the goal with the definitionally equal `t` |
| `contradiction` | Closes the goal from a contradiction in the context |
| `exfalso` | Changes the current proposition goal to `False` |
| `omega` | Solves Presburger arithmetic goals |
| `rfl` | Closes the goal by reflexivity |
| `simp only [l₁ l₂ ...]` / `simp only [l₁ l₂ ...] at h₁ h₂` / `simp only [l₁ l₂ ...] at *` / `simp only [l₁ l₂ ...] at ⊢` | Simplifies using only the specified whitespace-separated identifiers, on selected hypotheses, all hypotheses, or the target |
| `symm` | Swaps the two sides of a symmetric relation |
| `trivial` | Solves simple goals |
| `rw [h₁ h₂ ...]` / `rw [← h₁ h₂ ...]` with `at h₁ h₂`, `at *`, or `at ⊢` | Rewrites using equalities, then attempts native `rfl` |
| `unfold d₁ d₂ ...` | Unfolds one or more whitespace-separated definitions |

##### Dedicated Script Tactics

| Tactic | Effect | Corresponding Native Tactic | Restriction |
| :- | :- | :- | :- |
| `intro x₁ ... xₙ` | Introduces hypotheses and variables in order | `intro` | Nonempty list; implications to `False` still require `contra` |
| `let x := value` / `let x : T := value` | Introduces a local definition and records its type and value at this step | `let` | The value must have the declared type when one is supplied |
| `provide t` | Supplies data for the current goal, or a witness for an existential target | `exact` / `exists` | The supplied term's type must not be a proposition |
| `apply t` | Applies a proposition of the form `P → Q` or `P ↔ Q`, leaving exactly one premise subgoal | `apply` / `Iff.mp` / `Iff.mpr` | The outermost proposition must be an implication or equivalence; only one goal is produced |
| `funext x` | Reduces a function equality to pointwise equality | `funext` | Both sides of the equality must be functions with the same domain |
| `obtain_exist ⟨x, hx⟩ := h` | Destructures a local existential hypothesis | `cases` | `h` must prove an existential proposition |
| `left` / `right` | Selects the left or right side of a disjunction goal | `apply Or.inl/inr` | The current goal must be a disjunction |
| `quot_induction q with a` | Performs quotient induction | `induction` | |
| `unpack_and ⟨h₁, ..., hₙ⟩ := h` | Destructures a local conjunction hypothesis | `cases` | Nonempty list; splits the right-hand remainder `n - 1` times, keeping the final remainder intact |
| `unpack_iff ⟨h₁, h₂⟩ := h` | Destructures a local equivalence hypothesis | `cases` | `h` must prove an equivalence |

The introduction lists are nonempty and whitespace-separated. Each name is introduced in the
context produced by the preceding name, including dependent binders. These forms also work as
`by script_intro ...` and `by script_unpack_and ...`, and in recorded
`#page theorem` script proofs; native `by` tactics are unchanged.

For `h : P ∧ Q ∧ R ∧ S`, `unpack_and ⟨hp, hq, rest⟩ := h` binds `hp : P`, `hq : Q`,
and `rest : R ∧ S`. It does not flatten left-nested conjunctions. Too many names fail when a
required right-hand remainder is no longer a conjunction. The singleton form
`unpack_and ⟨whole⟩ := h` requires a conjunction but simply renames the original hypothesis
(including allowing the same name), without splitting it. This is deliberately different from
native `rcases h with ⟨whole⟩`, which destructures the conjunction and names its first field;
for two or more names, the right-associated grouping agrees with native tuple patterns.

Recorded introduction parameters (`h`) and unpack outputs (`names`) contain all supplied
identifiers, while unpack's input `h` is recorded before splitting or renaming. Repeated
parameters remain arrays, including when they contain only one element.

`apply` accepts a term whose outermost proposition is an implication or equivalence. It applies only the outermost implication layer, so a chain such as `P → Q → R` produces the single premise goal `P`, with the remaining implication retained in the conclusion. For an equivalence, it selects the direction matching the current target:

```lean
theorem compose (P Q R : Prop) (hPQ : P → Q) (hQR : Q → R) (hP : P) : R := script
  apply hQR
  apply hPQ
  assumption
```

#### Strategies

Strategy tactics split a goal into branches with **semantic names**, thereby establishing the proof's high-level structure.
Complete strategy branches with `| case => …` or anonymous `·` branches. A bullet focuses the next remaining goal and must close it before the next branch. Both forms can be nested and mixed. Recordings retain full goal labels (for example, `left`/`right` for `split_and`) and assign unique export labels to anonymous branches when needed. For `claim`, the first bullet proves the claim (`proof`), and subsequent steps or a second bullet prove the continuation with the new hypothesis available.

The currently available strategy and structural tactics are:

| Tactic | Effect or Branches |
| :- | :- |
| `claim h : P` | Produces the continuation goal and an assertion proof goal named `proof` |
| `have h := t` | Behaves like native `have`; the top-level function used by `t` may not have proposition-valued parameters |
| `exact t` | Behaves like native `exact`; the top-level function used by `t` may not have proposition-valued parameters |
| `witness` | Constructs an existential, producing `data` and `proof` |
| `split_and` | Splits a binary conjunction, producing `left` and `right` |
| `split_and!` | Recursively splits a conjunction, producing `goalI`, `goalII`, and so on |
| `split_iff` | Proves an equivalence, producing `suffice` and `necess` |
| `cases_by h` | Splits on a local disjunction hypothesis, producing `left` and `right` |
| `cases_by! h` | Recursively splits a local disjunction, producing `goalI`, `goalII`, and so on |
| `cases_on t` | Splits on the truth of a proposition or the constructors of data |
| `contra h` | Proves by contradiction, producing `proof` |
| `induction n` | Performs natural-number induction |
| `complete_induction n` | Performs strong induction on natural numbers |
| `constructor` | Applies the target inductive type's default constructor and names branches after its fields |
| `constructor! c` | Applies the specified constructor `c` and names branches after its fields |

##### Existential Construction

`witness` operates on an existential proposition of the form `∃ x, P x` and splits it into two branches:

- `data`: construct an object satisfying the condition
- `proof`: prove that the object satisfies `P`

```lean
theorem demo_witness : ∃ n : Nat, n = 0 := script
  witness
  | data => provide 0
  | proof => trivial
```

`provide` can also construct an existential directly, without the two branches of `witness`. It cannot be used as a general `exact` step:

```lean
theorem provide_witness : ∃ n : Nat, n = 0 := script
  provide 0
  rfl
```

##### Goal Decomposition: Conjunction

`split_and` operates on a conjunction of the form `P ∧ Q` and splits it into two branches:

- `left`: the left branch
- `right`: the right branch

`split_and!` recursively decomposes a conjunction of the form `P₁ ∧ P₂ ∧ ... ∧ Pₙ` into branches named `goalI`, `goalII`, and so on.

```lean
variable {P Q R : Prop}
theorem demo_split_and (hP : P) (hQ : Q) : P ∧ Q := script
  split_and
  | left => assumption
  | right => assumption
theorem nestedAnd (hP : P) (hQ : Q) (hR : R) : P ∧ Q ∧ R := script
  split_and!
  | goalI => assumption
  | goalII => assumption
  | goalIII => assumption
```

##### Goal Decomposition: Equivalence

`split_iff` operates on an equivalence proposition of the form `P ↔ Q` and splits it into two branches:

- `suffice`: sufficiency, namely `P → Q`
- `necess`: necessity, namely `Q → P`

```lean
variable {P Q : Prop}
theorem demo_split_iff (hPQ : P → Q) (hQP : Q → P) : P ↔ Q := script
  split_iff
  | suffice h₁ =>
    apply hPQ
    assumption
  | necess h₂ =>
    apply hQP
    assumption
```

##### Proof by Contradiction

In script mode, `contra h` can:

1. Operate on a negation of the form `¬ P` and produce a `proof` branch in which `P` is introduced as a hypothesis.
2. Operate on another proposition and produce a `proof` branch in which `¬ P` is introduced as a hypothesis.

In the `proof` branch, the goal is changed to `False`, so the proof is completed by deriving a contradiction.

```lean
theorem demo_by_contra_pos (P : Prop) (h : ¬ P → False) : P := script
  contra hnp
  | proof =>
    apply h
    assumption
theorem demo_by_contra_neg (P : Prop) : ¬ (P ∧ ¬ P) := script
  contra h
  | proof =>
    unpack_and ⟨hP, hNP⟩ := h
    apply hNP
    assumption
```

##### Mathematical Induction

In script mode, `induction n` performs mathematical induction on the natural number `n` and produces two branches, `zero` and `succ k ih`:

```lean
theorem demo_induction (n : Nat) : n + 0 = n := script
  induction n
  | zero => rfl
  | succ k ih => rfl
```

##### Strong (Complete) Induction

`complete_induction n` performs strong induction on the natural number `n`. It likewise produces `zero` and `succ k ih` branches, but the induction hypothesis in the `succ` branch, `ih : ∀ m < k + 1, P m`, covers every smaller natural number:

```lean
theorem demo_complete_induction (n : Nat) : n + 0 = n := script
  complete_induction n
  | zero => rfl
  | succ k ih => rfl
```

##### Case Analysis with `cases_on`

`cases_on p` performs case analysis on whether proposition `p` is true or false, producing the two branches `true h` (`h : p`) and `false h` (`h : ¬p`):

```lean
theorem demo_cases_on (n : Nat) : n = 0 ∨ n ≠ 0 := script
  cases_on (n = 0)
  | true h =>
    left
    assumption
  | false h =>
    right
    assumption
```

##### Arbitrary Constructors

`constructor` applies the default constructor of the target inductive type. `constructor! c` applies
a named constructor explicitly. Both tactics name the resulting branches after the constructor's
fields. They are intentionally not available for `∧`, `↔`, `∃`, or `∨`; use `split_and`, `split_iff`,
`witness`, or `left`/`right` respectively.

```lean
inductive TwoPremises (P Q : Prop) : Prop where
  | first (left : P) (right : Q)
  | second (value : P)

example (P Q : Prop) (hP : P) (hQ : Q) : TwoPremises P Q := script
  constructor
  | left => assumption
  | right => assumption

example (P Q : Prop) (hP : P) : TwoPremises P Q := script
  constructor! TwoPremises.second
  | value => assumption
```

#### Metadata

The core module provides the following metadata tactics:

| Tactic | Effect |
| :- | :- |
| `remark "text"` | Inserts a natural-language annotation |
| `stage <label>` | Embeds the stage component with that label, defined by `#stage` |
| `admit "reason"` | Temporarily closes the goal with `sorry` and records the reason |
| `cite theorem` | Cites the named theorem without changing the goal |

##### Informal Proofs

The `admit` tactic lets you use natural language in place of a proof that has not yet been formalized. It uses `sorry` to fill the proof temporarily, for example:

```lean
theorem draft (P : Prop) : P := script
  admit "This result has not been formalized yet."
```

For term form, use the ordinary term macro `admit`, for example `:= admit "Not yet formalized"`; it is not a directly executable script tactic name.

##### Annotations

The `remark` tactic inserts a natural-language annotation to help readers better understand part of a proof, for example:

```lean
#page theorem demo_remark {P : Prop} (h_P : P) : P := script
  remark "This is a simple proof"
  assumption
```

##### Stages

`#stage` has the same syntax as `#page`, including `(label := ..., lang := ...)`, `(title := "...")`, and `add_i18n`. Every `page_component`, such as `svg`, `latex`, or `figure`, defines both `#page` and `#stage`. A stage is not part of the page flow. A proof embeds it by label with the `stage` tactic, and PS4HTML renders it in the proof with the same presentation as on a page:

```lean
#stage (label := «square») svg (title := "Square") r#"
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 40 40">
  <rect x="4" y="4" width="32" height="32" fill="none" stroke="black" stroke-width="2"/>
</svg>
"#

#page theorem proofWithSquare (n : Nat) : n + 0 = n := script
  stage «square»
  simp
```

`#page` and `#stage` share one label namespace across the library. The same stage may be embedded in several proofs; only its first embedding in each language gets the `figure-<label>` anchor. Each stage must be declared before the proof that uses it. A label that names a `#page` component cannot be used by `stage`.

#### Calculation Chains with `calc`

ProofScript wraps `calc` blocks as a script tactic, so they can be used in script mode.

#### Inference Chains with `infer`

As is well known, `calc` blocks greatly simplify chained calculations over transitive relations. Inference chains with `infer` use similar syntax to simplify general chains of deductions, for example:

```lean
theorem divisibility_chain {a b c d e : ℕ}
    (h_ab : a ∣ b) (h_bc : b ∣ c)
    (h_pos : 0 < c * d * e)
  : a ≤ c * d * e
:= script
  remark "Here we prove the inequality using divisibility"
  infer
    (a ∣ b) => (a ∣ c)
                := dvd_trans h_ab h_bc
            => (a ∣ c * d)
                := dvd_mul_of_dvd_left ?_ d
            => (a ∣ c * d * e)
                := dvd_mul_of_dvd_left ?_ e
            => (a ≤ c * d * e)
                := Nat.le_of_dvd h_pos ?_
```

Only the first step states the initial proposition: `P => Q := ...`. Every later step starts with just `=>`, as in `=> R := ...`; its premise is the preceding conclusion. The Unicode arrow `⇒` works the same way.

Each step adds its conclusion using `have`. For ordinary proof terms, the first step must not use `?_` and must use a proof of the initial proposition; every later step must contain exactly one `?_`, directly replaced with the preceding conclusion's proof.

A step may instead use `:= by ...`. In later steps, `this` refers to the preceding conclusion's proof, so `=> R := by exact hQR this` needs no placeholder. Tactic proofs may use and solve their own holes. The first step must still use a proof of the initial proposition.

Conclusions may optionally be named, for example `P => hQ : Q := hPQ hP` followed by `=> hR : R := by exact hQR this`. These names are available in later steps and, when `infer` is used as a tactic, in the following tactics.

`infer` can:

- Be used as an intermediate step, adding every new conclusion to the context (anonymously unless named, similar to `claim`).
- Close the goal as a terminating tactic.
- Be used directly as a term (written `:= infer`); here, `infer` is an ordinary term macro rather than an unprefixed executable script tactic.

### Mathlib Script Tactics

`import ProofScript` includes Mathlib tactic wrappers and their presentation configuration. To import the script definitions directly, use:

```lean
import ProofScript.Builtin.Scripts
```

For builtin tactics, `ProofScript.Builtin.Script` provides execution, registrations, recorders and page presentation together. The public `ProofScript` entry imports all defaults, whose Info commands are active only in page mode. See [Unified Info Configuration](#unified-info-configuration). The currently wrapped tactics, in alphabetical order, are:

| Tactic | Supported Simplified Forms |
| :- | :- |
| `script_continuity` | Default form |
| `script_exact_mod_cast` | `script_exact_mod_cast proof` |
| `script_field` | Default; `script_field [lemmas...]` |
| `script_gcongr` | Default; pattern; `with names...`; and combinations of both |
| `script_itaotu` / `script_itauto` | Default; `*`; proposition lists; and `!` variants |
| `linarith` | Default; fact lists; `only`; and `!` variants |
| `script_measurability` | Default form |
| `script_nlinarith` | Default; fact lists; `only`; and `!` variants |
| `script_norm_cast` | Default and `at` forms |
| `norm_num` | Default; lemma lists; `only`; and corresponding `at` forms |
| `script_positivity` | Default and fact-list forms |
| `script_push_cast` | Default; lemma lists; `only`; and corresponding `at` forms |
| `qify` / `rify` / `zify` | Default; lemma lists; and corresponding `at` forms |
| `script_ring` | `script_ring`; `script_ring!` |
| `script_ring_nf` | Default; `!`; and corresponding `at` forms |
| `script_tauto` | Default form |
| `script_wlog` | Default; `generalizing`; `with`; combinations of both; and `script_wlog!` |

To keep arguments stable for recording, the wrappers use only basic categories such as `ident` and `term`. Arguments in square brackets are whitespace-separated:

```lean
linarith [h₁ h₂]
qify [hab] at h ⊢
norm_num only [Nat.add_zero Nat.zero_add] at *
```

Tactics that support locations may use `at h`, `at h₁ h₂`, `at *`, `at ⊢`, and `at h₁ h₂ ⊢`. Configuration objects, custom dischargers, arbitrary tactic blocks, and suggestion-only `?` variants are not wrapped. See the [Mathlib tactic definitions](ProofScript/Builtin/Scripts.lean) for the supported syntax.

### Custom Script Tactics

Use `script_macro <id>` / `script_elab <id>` to create a script tactic. The ID is required and unique within the defining module; it is independent of the tactic's initial keyword. Within `:= script`, users still write the unprefixed tactic keyword; the framework automatically rewrites it to the execution entry point `script_<keyword>` and then to `_script_<keyword>` during recording. The unprefixed keyword does not become an executable tactic in ordinary `:= by` blocks. These commands use tactic syntax, so no `: tactic` suffix is needed. When a term version is needed, use an ordinary `macro` to wrap it as a `script` proof. For example:

```lean
script_macro finishRule
"finish" proof:term => `(tactic| exact $proof:term)

script_elab introNamedRule
"intro_named" h:ident => do
  Lean.Elab.Tactic.evalTactic (← `(tactic| intro $h:ident))

macro "finish" proof:term : term => `(script
  finish $proof:term)
```

Parameters use `RecordParameter α` instances, where `α` is the actual Lean type of the macro binding. `RecordParameterType α` provides the corresponding elaborated-type capture. Built-in instances support scalar `TSyntax \`term`, `TSyntax \`ident`, `TSyntax \`str` and `TSyntax \`num` inputs; `Array`, `List`, `Option` and `Syntax.TSepArray` compose supported element instances for both classes. In recorder bodies, `with_rollback do` is shorthand for `Lean.Elab.Tactic.withRollback do`, restoring tactic state on failure. Structured `location`, `rwRuleSeq`, `simpArgs` and `optConfig` inputs use dedicated helpers in handwritten recorders: configuration source is saved as `config`, explicit locations as `locations` (`at *` becomes `"all"`, an explicit target becomes `"target"`), and rewrite rule expressions as `rules`; `simpArgs` still uses separate columns. A custom syntax category can define corresponding instances for its own `TSyntax` type. `num` records a JSON number; a numeral parsed as `term` remains a Lean expression reference.

Script declaration configuration supports:

| Option | Meaning |
| --- | --- |
| `kind := strategy` | Mark a branching tactic; `kind := metadata` marks a metadata step. |
| `continuation` | Name the goal that continues the parent recording, for example ``continuation := `rest``. |

`params`, per-parameter timing, context selectors and field renaming are removed. Use a handwritten recorder to specify capture order and field names. Parameters are read through their actual `RecordParameter α` instance.

```lean
script_macro finishRule
  "finish" proof:term => `(tactic| exact $proof:term)

script_recorder finishRule => do
  record_param "evidence" proof
  execute
```

Use `script_recorder <id> => ...` to define parameter, goal, and context capture logic, including elaborated calc steps or generated media. The recorder receives the bindings from the original `script_macro` or `script_elab` declaration:

```lean
open ProofScript

script_recorder finishRule => do
  Lean.Elab.Tactic.withRollback do
    record_target "$target_before"
    record_param "evidence" proof
  execute
  record_target "$target_after"
```

The recorder ID selects the registration; its parameter bindings and tactic keyword come from that registration. Declaring a script creates V0, which records `$time_before` and `$time_after` while executing the original tactic; the proof-step model owns `$ruleId` separately. Parameter and goal recording requires an explicit `script_recorder <id> => do ...`. Structured parameters are captured and written field by field in the recorder rather than as nested objects. Custom parameter readers implement `RecordParameter.record` and conversions of existing values implement `RecordValue.record`. Writes define the available output fields without a separate declaration or schema.

`script_info` uses the final configuration of the proof's module and all its transitive imports. Local updates after a proof also affect that module's proofs; downstream overrides affect downstream content. Templates use field objects, replace the entire `templates` field, and fall back to the first language. The `script_info templates <ID> +/- [...]` shorthands edit the currently visible list by language. Imported updates use the full ID, such as `script_info MyRules.finishRule`. The renderer reads exact recorded field names, for example `${rules}` or a literal field named `${foo.bar}`; it does not descend into a nested object. Lean preserves template strings verbatim, including unknown fields, `${}` and unclosed `${...`; it checks the surrounding template structure and its compatibility with ordinary or strategy registrations. Rendering determines how placeholders are interpreted and how errors are handled. PS4HTML rejects missing fields when consuming actual steps, including validation during module loading, and displays empty or unclosed placeholders as text. An absent optional parameter is exported as the string `"null"`; a capture error aborts the step. Structured values and text are HTML-escaped. A specialized `renderer` uses the resolved configuration. Overloads sharing a keyword require distinct IDs.

The public DSL and runtime API are exported by `import ProofScript.Script.Recorder`; `import ProofScript` also includes the script declaration commands. `script_recorder foo => do ...` opens one recording destination in the main goal's context. Its ordinary Lean `TacticM` body must contain exactly one direct top-level `execute` statement; returning before it reaches V0 raises a runtime error. Goal snapshots are added by explicit handwritten recorders; V0 executes the original tactic.

| Statement | Meaning |
| --- | --- |
| `record_param "field" value` | Record a parsed parameter with a `RecordParameter` instance. |
| `record_param "field" value (goal := name)` | Resolve the `Name` value and record the parameter in that goal's context. |
| `record_value key value` | Record an existing value with a `RecordValue` instance, without collecting references. |
| `record_target "field"` / `record_target "field" (goal := name)` | Record the main goal or resolve the specified goal name. |
| `execute` / `execute init` / `execute (label := "...")` | Invoke the version preceding this declaration, V0, or an already labeled version, sharing the same recording step. |

For example, capture a hypothesis before clearing it, write an existing metadata variable, then attempt another capture:

```lean
open Lean ProofScript

script_macro snapshotThenClear "snapshot_then_clear" h:ident => `(tactic| clear $h:ident)
script_recorder snapshotThenClear => do
  Lean.Elab.Tactic.withRollback do
    record_target "$target_before"
    record_param "evidence_before" h
  let moduleName := toJson (← getEnv).mainModule
  record_value "module" moduleName
  execute
  Lean.Elab.Tactic.withRollback do
    record_target "$target_after"
    record_param "evidence_after" h
```

`record_param` and `record_value` use the same internal writer but different classes: `RecordParameter` reads syntax-level parameters in a selected context, while `RecordValue` converts already elaborated values. Their built-in instances are available directly; the classes still keep the two APIs and their type signatures distinct. Shared `Array`, `List` and `Option` instances compose their element instances. Statement order determines the Lean state observed. A genuine read or conversion failure is reported with the field name and propagated to the surrounding `TacticM`; an absent `Option` value is valid and is recorded as the string `"null"`. Each recording operation restores temporary elaboration state before committing its value. Wrap a sequence in `withRollback` when its fields must roll back together after a later failure. Recording saves values without collecting literature references, including expressions containing theorem constants and nested containers. `dependencyCollection` does not affect these operations. Pass distinct field names for manual before and after snapshots.

Recorders use `script_recorder foo (label := "...") => do ...`; labels are optional. The generator uses the script registration's `kind` and `continuation`, manages the recording destination, and prepares strategy branches after the body succeeds. Labels are unique per script ID and can refer only to versions already declared, including imported versions.

`record_value` supports `RecordedValue`, `Json`, `String`, `Bool`, `Nat`, `Int` and `Expr`, with composing instances for arrays, lists and options. `RecordValue.record value` returns `TacticM RecordedValue`; the instance decides which facts to capture. Syntax-level `record_param` readers use `RecordParameter.record value context`, while `record_param_type` uses `RecordParameterType.record value context` for the corresponding elaborated type. Handwritten `script_recorder` code chooses custom capture logic and timing. Each recording doElem isolates conversion and restores temporary elaboration state before committing the field. Literature references are collected separately from recorded values.

`RecordedValue` represents one recorder field, with three forms: plain JSON, a native `Lean.Expr`, or an array of recorded values. Structured input is captured once and written as separate, aligned fields; there is no recorder object form. `RecordedValue.expression expr` stores the expression and its existing metadata without contextual queries. The default `Expr` conversion instantiates assigned expression and universe metavariables and always adds free-variable names and naming type descriptors as scalar native `MData` along the original structure. Complete declaration types, local definition values and application binder descriptors are not collected. Containers combine their element conversions; an existing `RecordedValue` passes through unchanged.

`recordedProofJson` assigns node IDs once at final proof export and emits the node table `expressions`. Each recorder field is tagged `{"kind":"plain|expression|array","value":...}`; only explicit expression leaves enter the expression graph, and plain JSON (including objects resembling references) stays opaque. Scalar metadata is exported as `mdata.data`, with one structural child `mdata.expr`; syntax values are omitted, while metadata wrappers may contain empty data. Rendering configuration dependencies follow native structural expressions and effective naming-type annotations without expanding declarations. Recorded parameters and values do not populate the literature-reference staging area. The format is specified by the [proof JSON Schema](docs/schema/recording-proof.schema.json). Rebuild exports after format changes; `ps4html make --cache` does not migrate cached data.

Handwritten recorders can capture structured data once and write separate fields. Use the `record_value` doElem for an expression leaf:

```lean
-- Inside a handwritten script_recorder block, capture once and write each field:
let evidenceTerm ← RecordValue.record evidence.term
let evidenceLabel := evidence.label
Lean.Elab.Tactic.withRollback do
  record_value "evidence_term" evidenceTerm
  record_value "evidence_label" evidenceLabel
```

To supply your own expression and native `MData`, return `RecordedValue.expression expr` instead. `record_value "term" expr` uses the default `Expr` instance; `record_value "term" (RecordedValue.expression expr)` preserves the supplied expression. The default reader adds `ProofScript.userName` and `ProofScript.type`. The naming descriptor is a string on free variables and binder nodes; `decl:<name>` also freezes that declaration's `decl_info` for naming, without adding a citation. All scalar metadata, including custom keys, is always exported without an enable switch. Nested keys use the outermost value. The dedicated `let` recorder exports `name`, `type` and `value` when the definition is introduced; later variable references do not copy those fields or generate declaration tooltips.

Declaration display uses one root `templates` list for basic declarations, including operators and relations. Each template has its own `auto_arity`: true numbers explicit native binders; false numbers every raw argument. `raw` and an absorb count are independent markers. An absorb count `n` consumes `arg(0)` through `arg(n)` in the template's own numbering, explicit or raw: such a template needs `n + 1` arguments, `n` must cover every referenced argument (checked when frozen), and unreferenced absorbed arguments are dropped. Without a count, the template needs the highest referenced argument plus one. Extra arguments of a non-raw template show only explicit arguments. Lean freezes each mapping, node precedence (1–125, required for formula templates), every slot as an integer, and selector instructions. Text templates have precedence 100 and slots 0; a formula slot defaults to the node precedence plus one. Associativity is expressed by slot values; see `docs/Precedence-System-zh.md`. Templates require a complete native application; zero-arity constants can also use templates. An alias forwards only its target's non-raw templates: slot `k` refers to the alias's `k`-th explicit argument, so native implicit layouts need not match, and a template reading more explicit arguments than the alias has is unavailable on it. Absorb counts are likewise counted over explicit arguments. Raw templates are never forwarded, and an alias without usable templates displays as an ordinary application.

```lean
decl_info LE.le { calc_symbol := "≤", templates := [
  { label := "\\le", content := template%:45 ${ arg:46(0) " \\le " arg:46(1) }$ } ] }
decl_info wrapper OfNat.ofNat 1
decl_info templates LE.le + [
  { label := "call", content := template%:90 ${ "\\operatorname{le}(" arg(0) "," arg(1) ")" }$ }
]
```

The template list order is the default order. Templates a reader switches to are recorded in a per-constant move-to-front list, kept in the page URL and carried across internal links, so they apply throughout the site. Ordinary labels, including formula, may have any language or none; lookup tries the current language, none, then English. Root fields replace whole values, while extra still merges by key. Independent writes to the same ordinary root field conflict even when equal. Calc connectors use the final alias target's calc_symbol, falling back to its name; their rendering follows the selected template mode: formula connectors are rendered as math, text connectors as literal text. `import ProofScript` installs no mathematical display preset. See the [Info command guide](docs/Info-Commands-zh.md) for aliases, template removal, grouping and migration. Dynamic `#*` and old nested declaration fields are unsupported.

Strategies also use `script_recorder foo => do ...`. The runner supplies proof branch labels and the registration supplies the named continuation, so handwritten recorders do not read or repeat this routing information:

```lean
script_macro rememberTrue (kind := strategy, continuation := `rest)
  "remember_true" h:ident => `(tactic| script_claim $h:ident : True)

script_recorder rememberTrue => do
  record_target "$target_before"
  execute
  record_param "hypothesis" h (goal := `rest)
```

The block prepares branches automatically after its body succeeds, including after an early `return`. It resolves the final goals and calls `prepareBranches` before closing the recording destination. An exception rolls back the block without preparing branches. The script runner then advances branch proofs and merges them into the parent record.

A capture without a target uses the caller's context. Both `record_param` and `record_target` select a goal through `(goal := name)`, where `name` is a `Name` value, for example ``record_param "h_after" h (goal := `rest)`` or ``record_target "rest_goal" (goal := `rest)``. Names use exact matching first and a unique suffix match second. Missing or ambiguous targets are errors.

Ordinary recorders write `$target_before` and `$target_after`; strategy recorders write only `$target_before`. Each expression field stores its native expression and the annotations selected by its reader. Handwritten recorders write goals with `record_target`. When no goal remains, the goal field is the string `"completed"`; ordinary value writes never add citations. Template field names should match the fields supplied by their recorder.

The builtin `cases_by` records `subject` before execution, and `contra` records `hypothesis` afterward. Both are display values written with `record_value`; their `h` arguments use `record_param`. `embed` records its parameters and goal snapshots, and replays its inner recorders for proof data. These recording operations do not collect literature references.

Default captures before execution use `<parameter>_before` field names. Builtin templates therefore use `change.equation_before`, `exact_proj.value_before` and `provide.data_before`. The `let` recorder reads `value` from the newly introduced local definition through parameter capture, and writes `name` and `type` as ordinary values. The `calc` and `infer` recorders capture their `init` and aligned `chain_rhs` / `chain_proof` fields (plus `chain_relation` for calc) at the appropriate point and commit the parallel fields in one rollback scope. See the [recording-value protocol](docs/Recording-Value-Refactor-Protocol-zh.md) for the current field layout.

Handwritten DSL code schedules captures by statement position. User parameter names and recording keys must be nonempty and cannot begin with `$`. Other keys and recordable values are accepted; PS4HTML checks rendering requirements. Within one step, a later successful write to the same field replaces the earlier value; a failed write leaves the previous value intact. Declaration checks reject invalid names.

Successful blocks preserve tactic execution; failed blocks roll back Lean state, recorded values and references. Nested blocks reserve stable destinations, so the outer block remains writable afterward. Pure data can be recorded after the final goal closes. External IO, such as LaTeX compilation and resource files, is outside Lean's rollback boundary. Custom `TacticM` code may run before and after `execute`, but the recorder must still reach V0 through `execute`; reusable recorder helpers take `[RecordingStep]` to use their caller's scope.

Adding a category requires corresponding `RecordParameter (TSyntax \`categoryName)` and `RecordParameterType (TSyntax \`categoryName)` instances in the desired namespace; arrays and optional inputs compose them automatically.

Defining script tactics in the style of `macro_rules` / `elab_rules` is not currently supported.

### Exporting Proof Trees

Declare a page theorem with `#page theorem` or `#page lemma`, then run `lake build MyLibrary:ps4html` to export it. In page JSON, they use the tags `"theorem"` and `"lemma"`, respectively.
Published proof data is available under `.ProofScript/proofs/<module path>/` in the Lean project. `lake build <Library>:proofscriptExport` exports without rendering HTML.
At the top level, every proof tree contains `module`, the complete Lean source in `code`, `statement`, and the expression table `expressions`. Module exports also include step contract `bindings`. Script-mode trees additionally contain the recorded step array `proof`. Each step has a framework-owned `$ruleId` and tagged recorder fields `$time_before` and `$time_after` (monotonic nanosecond integers); strategy steps can also contain `$branches`, whose `proof` uses the same format. Explicit `script_recorder` declarations add `$target_before` and `$target_after` to ordinary steps, and `$target_before` to strategy steps.

Within `:= script`, use unprefixed DSL names directly; the framework automatically adds the `script_` prefix and checks every step, recording it during page builds. `:= by` accepts ordinary Lean tactics but cannot use ProofScript's script tactics. Its exported tree retains the statement and its expression graph but does not output the step array `proof`. Literature-reference collection is separate from recording; see [Automatic Reference Collection](#automatic-reference-collection).

Native `term`, `by`, equation, and `where` declarations are elaborated directly by Lean, then receive the same ProofScript page post-processing as script declarations. Their proof resources are code-only and do not contain recorded script steps. Only `:= script` uses `script_page_impl`, an internal helper, and the recorder; the public theorem/lemma remains a native declaration with the declared name. Proof failures preserve Lean's native diagnostics, while metadata, proof resources, and dependency identities use the public theorem name.

Ordinary `lake build` and IDE checking validate native and script declarations and retain editor information; page builds additionally persist proof resources, artifacts, facts, and components for export. In both modes, `cite` checks that the named declaration is a proof of a proposition; it does not require `theorem_info`. Info commands validate fields and targets in verification mode but do not persist their updates while `pageBuild` is off. Explicit low-level recorder APIs retain their recording capability.

Lemmas can appear among a declaration's dependencies in the upper half of its graph and have their own graphs. The lower half lists theorems using the current declaration and excludes lemmas. The underlying proof dependency data remains complete.

`lake build MyLibrary:ps4html` automatically enables `pageBuild` and compiles relevant source packages in `.lake/proofscript/<package>/<library>/`, independently of ordinary `.lake/build/` artifacts. It exports each completed module before invoking the Python renderer. Dependencies without page configuration, such as Mathlib, can reuse their normal artifacts.

The repository's default `lake build` builds the ProofScript library.

## ProofText

`#page text` and `#page title` use `{...}` (or `#{...}#`) blocks directly as a built-in TeX-style markup DSL, without string literals. Both accept optional `(label := <ident>, lang := <lang>)` i18n metadata directly after `#page`.

```lean
#page (label := overview, lang := en) title { ProofText\ Overview }

#page (label := «overview-text», lang := en) text #{
This\ paragraph\ contains\ \b{bold},\ \i{emphasis},\ \b{\i{bold\ emphasis}},
\d{deleted},\ \u{underlined},\ \h{highlighted},\ x\^{2},\ a\_{n},
\rm{serif},\ \sf{sans-serif},\ \tt{monospace},\ \code{inline code},
$x + y$,\ and\ \link[https://example.com]{a\ link}.

\-{First\ item}
\-{Second\ item}

\+{First\ step}
\4{Forced\ fourth\ step}
\+{Automatically\ numbered\ fifth\ step}

\"{A\ quoted\ paragraph.}
}#
```

Standalone code blocks are not ProofText syntax; see [Code Blocks](#code-blocks) below.

You can create a sibling `i18n.lean` file in the same directory, explicitly `import` the page modules, and use `add_i18n <component> <label> [ <lang> => <right half> ]` to provide localized translations for any labelled `title`, `text`, `code`, `figure`, `latex`, `svg`, or `computation` component, including its `#stage` form. The right half is the translatable part of the component: `title` and `text` take ProofText bodies `{...}`, `code` takes a string, `latex` and `svg` take an optional `(title := "...")` followed by a string, and `figure` and `computation` take only an optional `(title := "...")`. The page supplies the fixed left half, such as the image path or the computation function, so a translation does not repeat it. A translation is a complete component value that replaces the page's value for its language. `proofscriptExport` and `ps4html` discover these files automatically and export the translations to `.ProofScript/i18n/`.

### Block-Level Structures

- Independent page headings: `#page (label := <ident>, lang := <lang>) title {...}` and `#page (label := <ident>) sub ... title {...}`
- Ordinary paragraphs: a run of whitespace (including single newlines) outputs at most one space, blank lines (`\n\n`+) split paragraphs, `\ ` outputs an explicit space that is not merged with adjacent whitespace, and a standalone `\ ` creates an empty paragraph
- Unordered lists: `\-{...}` (adjacent items separated by a single newline merge, blank lines split into separate lists, supports recursive nested blocks)
- Ordered lists: `\+{...}` (auto-numbered) or `\<num>{...}` (forced numbering, such as `\4{...}`)
- Block quotes: `\"{...}` (recursively contains paragraphs, lists, etc.)

### Inline Structures

| Syntax | Meaning |
| --- | --- |
| `\b{text}` | Bold |
| `\i{text}` | Italic / emphasis |
| `\u{text}` | Underline |
| `\d{text}` | Strikethrough |
| `\h{text}` | Highlight |
| `x\^{2}` | Superscript |
| `a\_{n}` | Subscript |
| `\rm{text}` / `\sf{text}` / `\tt{text}` | Serif / Sans-serif (default) / Monospace |
| `\code{code}` / `\code#{code}#` | Inline code |
| `$x + y$` | Inline math |
| `\elab{term}` | Inline Lean expression elaboration |
| `\link[url]{text}` | Link |
| `\title{label}` | Heading reference |
| `\thm{Lean.DeclarationName}` | Theorem reference (fully qualified across modules) |
| `\fig{label}` | Image or LaTeX component reference |
| `\ ` / `\$` / `\\` / `\{` / `\}` | Space and special character escapes |

ProofScript exports both the ProofText source and the parsed semantic AST to the page JSON file. See the following documentation:

- [ProofText syntax in Chinese](docs/ProofText-Syntax-zh.md)
- [ProofText English syntax](docs/ProofText-Syntax.md)

## Automatic Reference Management

### Configuring Publication Information

PS4HTML reads one optional `ps4html-config.toml` from the Lake project root. Its publication metadata applies to every library in the package; declaration and script Info still follow their modules' import views. Without a file or title, the package name is used. Validate the file with `ps4html config check`; changing it requires only a new render, not a Lean rebuild. See the [configuration contract](docs/PS4HTML-Config-Contract-zh.md).

```toml
[site]
title = "Project Title"
authors = ["Alice", "Bob"]
description = "Project description"
keywords = ["Lean", "logic"]
year = "2026"
base_url = "https://example.com/notes/"
license = "CC-BY-4.0"

[render]
languages = ["zh", "en"]
```

### Registering Theorem Information

Configure theorem metadata only through `theorem_info`, after the target declaration exists. It also sets a recorded declaration's own title when written after the theorem component:

```lean
theorem referencedTheorem (P : Prop) (h : P) : P := h

theorem_info referencedTheorem {
  names := [{ lang := en, value := "Displayed theorem name" }],
  tags := [{ lang := en, value := "algebra" }, { lang := en, value := "foundational" }],
  customField := "custom value"
}
```

```lean
#page theorem mainResult (P : Prop) (h : P) : P := script
  assumption
theorem_info mainResult { names := [{ lang := en, value := "Main Result" }], tags := [{ lang := en, value := "algebra" }] }
```

The declaration and its metadata update are separate commands. Native `/-- ... -/` doc comments remain available to Lean and the editor. `names` controls localized presentation; `tags` is currently stored as metadata. Theorem ownership is derived from the declaring module's Lake library, regardless of where `theorem_info` appears. Unknown fields are placed in `extra`. All Info commands support repeated updates. The Lean declaration name identifies the theorem in references and page anchors.

### Automatic Reference Collection

`record_param` and `record_value` save values without adding literature references, even when expressions or nested containers contain theorem constants. `dependencyCollection` does not affect parameter or value recording. Rendering configuration dependencies are resolved separately, and theorem navigation reads final-proof facts.

During page builds, `#page theorem` and `#page lemma` collect automatic references after their proofs complete, using the same scan for `script` and `by`. The scan expands generated helpers and compiler auxiliary proofs, preserves user declarations as dependency boundaries, and keeps constants only when `Meta.isProp info.type` holds for their declaration type. Each automatic reference has `isDependency := true`. A definition such as `def MyProp : Prop := ...` is excluded; a definition whose type is a proposition is retained. `dependencyCollection false` disables automatic reference collection.

`cite` accepts a global theorem name, including proof-valued definitions, checks its declaration type with `Meta.isProp info.type`, and records that name directly without scanning the proof expression for constants. Applications, lambdas and local proofs are not accepted; `theorem_info` is not required. Citations have `isDependency := false` and are staged even when `dependencyCollection` is false. Page-theorem transactions also persist them in `DeclarationFacts.proofRefs`, independently of the page staging area. References merge by name, and an automatic dependency takes precedence over a citation. Failed transactions restore the previous references and facts.

Theorem/lemma page components export `declaration`, `projectId`, `proofRefs`, `proofDependencies`, `sorryAx`, and the proof resource `proof`; the component tag supplies the declaration kind. `proofRefs` includes citations and references outside the source project; each item has a lossless Lean `name` and a required Boolean `isDependency`. `proofDependencies` contains only automatic references in the source theorem's project. `dependencyCollection false` disables automatic navigation edges. Proof files no longer duplicate theorem identity or references. Rebuild older caches with `lake build MyLibrary:ps4html`.

Each page component requests only the Info it consumes. Export freezes those requests in the owner's completed module and import closure, so later local Info commands affect preceding components. Downstream configuration does not alter already exported upstream modules.

The following command locally disables automatic reference collection while retaining a manual citation:

```lean
theorem citedResult : True := True.intro
theorem_info citedResult { names := [{ lang := en, value := "Cited result" }] }

set_option dependencyCollection false in
#page theorem manualReference (P : Prop) (h : P) : P := script
  cite citedResult
  exact h

#page references
```

At any point on a page, use the `#page references` command to output all reference information in the current staging area as a page component. This operation clears the reference staging area. The command does not accept a filename and does not write a separate references JSON file.
References without configured theorem metadata are collected but omitted from this display.

The recording example records a theorem used only for display and then adds an explicit citation. The dependency page shows both automatic references and citations collected with automatic collection disabled. These literature references are separate from Lean's editor symbol references.

## Other Page Components

### Code Blocks

`#page code` is a standalone code block, separate from ProofText. The optional `["language"]` before the content names the language on the block's top-left label, which shows the language's standard printed form (for example `latex` and `LaTeX` both display as LaTeX, and `lean` displays as L∃∀N). Leading and trailing blank lines and common indentation are removed:

```lean
#page code ["lean"] r#"
def singleton (x : Nat) : List Nat :=
  {x}
"#
```

### Lean Expressions

`#page expr { ... }` elaborates a single Lean term in the current environment and renders it as a standalone display formula. It takes no `label` or `lang`, since an expression has no translatable text:

```lean
#page expr { fun x : Nat => x + 1 }
```

### Lean Command Blocks

`#page elab { ... }` elaborates the Lean commands inside its braces as if they were written directly in the module, and renders their source as a code block in the same way as `#page code`. The source excludes the `#page elab` line and the braces themselves. `#page` and `#stage` commands are not allowed inside the block, and the component is not generated if any command in it reports an error. Like `#page expr`, it takes no `label` or `lang`:

```lean
#page elab {
  def double (n : Nat) : Nat := 2 * n
}
```

### Arbitrary LaTeX

`#page latex` accepts arbitrary LaTeX source and generates SVG at compile time. The optional `(label := ident, lang := ...)` comes directly after `#page`, and the optional `(title := "...")` follows the keyword; a missing `title` produces no caption. The exported component keeps the LaTeX source as `source: { lang: "latex", code: ... }`, which the rendered figure shows in a flip view:

```lean
#page (label := «commutative-diagram») latex (title := "Commutative Diagram") r#"
\begin{tikzpicture}
  \draw[->] (0,0) -- (1,0);
\end{tikzpicture}
"#
```

`#stage latex` takes the same arguments, and a proof embeds it with `stage «label»`.

### Arbitrary SVG

`#page svg` accepts SVG markup directly and exports it without invoking the TeX toolchain. It follows the same `(label := ..., lang := ...)` and `(title := "...")` conventions as `#page latex` and renders with the same media presentation:

```lean
#page (label := «square») svg (title := "Square") r#"
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 40 40">
  <rect x="4" y="4" width="32" height="32" fill="none" stroke="black" stroke-width="2"/>
</svg>
"#
```

### Image Assets

`#page figure` accepts a relative image asset path that includes a file extension. ProofScript exports only the path and extension; it does not read or copy the file:

```lean
#page (label := «architecture») figure "assets/architecture.png" (title := "Architecture Diagram")
```

### Custom Page Components

Use `page_component` to define a page component command. It is available through `import ProofScript` or `import ProofScript.Page.Component.Command`:

```lean
open Lean ProofScript

page_component "myWidget" &"myWidget" source:str => do
  when_page_build
    let value := json% { "text": $(source.getString) }
    commitPageComponent value

#page myWidget "Hello"
```

The string after `page_component` is the component kind, written into the exported component record. The arguments after it use native `syntax` / `elab` syntax, including optional arguments, repetitions and `sepBy`. Literal keywords are written as `&"name"`, for example `&"myWidget"` names the component after `#page`. Component names do not become reserved words for ordinary Lean identifiers. Identical or overlapping syntax follows native `elab` overloading and parser rules.

Every `page_component` also accepts an optional `(label := ..., lang := ...)` directly after `#page`, as in `#page (label := myLabel) myWidget "Hello"`. The framework parses it and passes it to `commitPageComponent`, which records the label and language, so the body does not handle metadata itself.

The code after `=>` has type `CommandElabM Unit` and runs in both modes. `when_page_build` is a `doElem` statement available only in a component definition's context. Only its indented block runs in page builds; returning to the surrounding indentation resumes ordinary code. Even initial pure calculations in that block are delayed, and its local variables stay inside the block:

```lean
page_component "myFigure" &"myFigure" path:str => do
  when_page_build
    let value := json% { path: $(path.getString) }
    commitPageComponent value
```

Put page-only validation and JSON construction inside `when_page_build`. Components, labels, and their Info requests are persisted together during page builds; actual resources are written by the module exporter. Components and Info updates can appear anywhere in a module. With `pageBuild` off, components do not register data.

`figure`, `latex`, `text`, `references`, `#page computation`, `#page theorem` and `#page lemma` use the common component registration interface, with specialized validation where needed. Custom components may pass `InfoRequests` with separate `decls` and `scripts` lists to `commitPageComponent`; requests are frozen only after the owner module compiles. See [the component API](ProofScript/Page/Core.lean) and [the Info request API](ProofScript/Info/Freeze.lean).

By default each component stores the source text of its command in `source`, from the keyword to the end of the command, or `null` when it opts out. `commitPageComponent` accepts `keepSource : Bool := true`; pass `(keepSource := false)` to store `null`. The built-in `figure`, `code`, `title` and `latex` components opt out. `latex` carries its LaTeX code explicitly as `value.source = { lang, code }`, and that is what the flip view shows.

For embedded computation, prefer the built-in `#page computation`: it accepts an optional title, a downstream renderer ID, a Lean function declaration, and a renderer-specific JSON manifest:

```lean
def chooseOffset (large : Bool) : Nat := if large then 128 else 112

#page (label := «finite-computation») computation {
  renderer := "my-renderer/table-v1",
  function := chooseOffset,
  payload := r#"{"execution":{"backend":"table"},"results":[112,128]}"#
} (title := "Finite Computation")
```

The output includes the declaration's full name, readable type, function body, and a structured Lean expression table. These fields are source information and intermediate artifacts; they do not promise a browser ABI for Lean compiler internals. Actual execution is jointly determined by the versioned renderer ID and manifest. See `docs/Frontend-Computation-Handoff-zh.md` for details.

Function provenance uses native expressions with scalar `MData` and an independent pure encoding boundary. The default command and `ComputationFunction.encode` / `ComputationComponent.encode` export the function's own expression node table. The function's declaration name and readable type are explicit fields of this recorder. Finalization preserves the complete function data and supplies resources for JSON-string computation calls.

`ComputationFunction` stores its declaration, readable type, expression and implementation directly, not as a `RecordedValue`. It owns an independent expression table and root paths. Export functions and components through `.encode`, which returns `Except String Json`; neither type has an unchecked `ToJson` instance. Proof and function exports are validated separately by `docs/schema/recording-proof.schema.json` and `docs/schema/recording-function.schema.json`.

The computation entry point must have the form `α → β` or `α → Except String β`, with `Lean.FromJson α` and `Lean.ToJson β` instances available. The command persists a `String → String` wrapper and build description. `proofscriptExport` constructs executable Wasm before publishing the module; `ps4html` only renders it.

Configure a matching Lean/Wasm runtime with `PROOF_SCRIPT_LEAN_WASM_PREFIX` before exporting computation pages. ProofScript's independent exporter runs the bundling and finalization scripts and publishes only complete module artifacts. See `docs/Frontend-Computation-Handoff-zh.md`.

For the implemented computation pipeline and renderer API, see `docs/Frontend-Computation-Handoff-zh.md`.

## Unified Info Configuration

See the [Info command reference (Chinese)](docs/Info-Commands-zh.md) for all builtin fields, defaults, template syntax, and examples.

Info commands validate known fields and targets even in ordinary builds and IDE checking. When `pageBuild = false`, no Info updates, components or page requests are recorded; switching it on later does not recover skipped data. `#preview theorem_info <name>`, `#preview decl_info <name>` and `#preview script_info <ID>` inspect the current environment without recording anything.

During page builds, they use typed models in `ProofScript`, typed field updates and the same export protocol:

| Command | Model | Target |
| --- | --- | --- |
| `theorem_info` | `DeclInfo` | Existing Lean theorem |
| `script_info` | `ScriptInfo` | Full registered ruleId, or an ID registered in this module |
| `decl_info` | `DeclInfo` | Existing Lean constant |

All Info commands may repeat and update only supplied fields. Invalid known fields, duplicate keys and unknown nested fields are errors. Unknown top-level fields enter `extra`, which accepts JSON literals; explicit extension keys have a separate namespace.

```lean
script_info «rfl» { display := true, reviewed := true }
decl_info Nat { var_name := "n" }
```

The project identity used for exported theorem ownership remains the Lake package/library pair; namespace and `open` do not change it. The site's presentation metadata comes from PS4HTML's TOML file.

`decl_info` has no required fields: `{}` preserves existing settings. One declaration record contains the display kind (default `basic`), localized `names`, and ordered localized `tags`. `theorem_info` requires a field block (which may be `{}`) and expands to `decl_info` with `kind := «theorem»`; it accepts the same fields and applies only to native Lean theorems. Names fall back from the current language to a language-neutral entry, English, then the Lean name. Native theorem fallbacks show the last component; ordinary declaration fallbacks show the full name. `names` and `tags` replace their entire fields; `decl_info names/tags <declaration> +/- [...]` can edit the visible list. Tags are not displayed yet. Native theorem expressions use names, not declaration templates. Ordinary bare constants and application fallbacks use the full name when unconfigured; native zero-arity constants may use templates. `var_name` controls the prefix for unnamed variables of that declaration's type. An empty prefix uses the first character of the declaration name's last component. Prefixes such as `Nat/Int → n`, `Rat → q`, and `Real → x` are explicitly configured by the page or a user configuration module. Proof variables always use `h`. Usable names are preserved; generated names share a counter per prefix, start at 1 and render as `\textcolor{gray}{n_{1}}`. Unassigned metavariables render as `\textcolor{gray}{?}`. See the [variable system guide](tools/ps4html/Variable-System.md) for type descriptors, binder identities and template usage.

Omitted fields retain their values; `none` is an Option value. `reset script_info <ID>` and `reset decl_info <name>` restore all fields of the target to their model defaults and remove extension keys. Both `decl_info.templates` and `script_info.templates` replace as a whole. Extension fields update by key. The multilingual `forall` text is built into PS4HTML.

Lean resolves the actual import graph: later local writes and descendant writes override earlier ancestors. Independent branches combine different fields. Every independent write to the same ordinary decl_info root field conflicts, even with equal values; extra and the other Info domains keep their existing merge rules. Import order does not choose between conflicting values. Module exports freeze requested Info; a complete library export additionally freezes every configuration written in the library in a joint import view, so conflicts or invalid unrequested configurations fail the library export.

### Modules and Maintenance

`import ProofScript` includes scripts and pages without a mathematical display preset; builtin script Info is registered only in page builds. `ProofScript.Info.Decl.Commands` supplies declaration and theorem Info commands; `ProofScript.Info.Script.Commands` supplies script Info commands. `Script.Registry` supplies pure registrations, and `Script.Command` declares tactics. `Builtin.Scripts` contains builtin and Mathlib tactic execution, registrations, recorders and presentation.

Use model names such as `ProofScript.DeclInfo` and `ProofScript.ScriptInfo`. Domain queries pass the requested module name; exporters must query the requested owner after compilation completes. Queries inside source commands can only read the environment already elaborated. Queries cannot recover Info commands skipped during verification. Typed models, codecs, query APIs and explicit low-level recording remain available in both modes. Declaration namespaces are independent of module paths: the command import modules are under `ProofScript.Info.Decl` and `ProofScript.Info.Script`, while their declarations belong to `ProofScript`.

To add a built-in field, update `DeclInfo` or `ScriptInfo`, its typed edit, parsing, and editor annotations in `TypedElab.lean`, its merge state in `Merge.lean`, and the frozen encoding in `Freeze.lean` (plus the declaration freezer for declaration fields). Put field-local and complete-record checks in the domain validation module; environment-dependent checks belong in freezing or domain resolution. New input types implement `InfoCodec` for syntax and editor annotations; JSON representations belong in the explicit wire modules. `lake build Test` runs the Info regressions alongside the page tests. The Python backend reads frozen values; it does not replay configuration events.

Custom Info commands should validate fields in both modes and gate only persistent updates on `pageBuild`. Configuration codecs remain separate from Recording capture APIs. `script_info` does not change recorders or output contracts. A ruleId includes its defining module; moving a registration changes its identity.

See the [Chinese configuration section](README-zh.md#统一-info-配置) for query examples.

## Page Export

`lake build MyLibrary:proofscriptExport` compiles in page mode and independently publishes each completed module to `.ProofScript/`. After all modules finish, a complete library target freezes every configured declaration and script in a joint import view and publishes `.ProofScript/<library>-info.json`; conflicts or invalid configurations fail the library target. Duplicate page labels, and duplicate translations of the same label and language across modules, are reported as warnings in `labelWarnings` and do not fail the export, but PS4HTML refuses to render a library whose warnings are non-empty. `lake build MyLibrary:ps4html` performs the same exports, then starts Python rendering only after the whole target succeeds. The former single-module targets `+Project.Module:proofscriptExport` and `+Project.Module:ps4html` have been removed, and single-page previews are no longer provided; export and render by library with `lake build MyLibrary:proofscriptExport` and `lake build MyLibrary:ps4html`. Rebuild exports after format changes. Each module completion manifest under `manifests/modules/` lists its files and SHA-256 digests; target manifests under `manifests/targets/` define the rendering scope. Module Info, pages, proofs and resources mirror Lean module paths; configuration-only modules have no module Info or page JSON. A module's output is replaced only after Info freezing, resource copying and Wasm construction all succeed. Other successfully exported modules remain published if a sibling fails; in that case PS4HTML is not started. `ps4html make --cache` re-renders completed library targets without running Lean or rebuilding Wasm. See [the export layout](docs/ProofScript-Export-Layout-zh.md).

## Requirements

### Required Environment

A complete installation of Lean + Lake + Elan.

### Optional LaTeX Environment

To use the `#page latex` page component, the following commands must also be available on the system `PATH`:

```bash
latex --version
dvisvgm --version
```

## Current Limitations

- `#page theorem` and `#page lemma` do not provide page semantics for declarations inside a `mutual` block yet. Use separate non-mutual declarations; mutual page declarations are outside the supported syntax boundary.
- `script` permits only registered tactics with the `script_` prefix, plus named and anonymous branches; it does not support arbitrary Lean tactics.
- Native `:= by` proofs use ordinary Lean tactic mode and cannot use ProofScript script tactics implicitly. Use `:= script` when recorded script steps are required.
- V0 alone exports no parameters or goal snapshots; declare an explicit `script_recorder <id> => do ...` to record parameters, goals, and contexts.
- `complete_induction` is currently a strong-induction template for natural numbers.
- Literature lists display declarations with registered `theorem_info` metadata. Automatic references come from completed proofs; parameter and value recording do not add literature references.
- ProofText references are checked only for syntax during elaboration; the referenced target is not guaranteed to exist. Cross-page indexes should be built by downstream consumers.
- ProofText is a small, specialized language and does not provide the full capabilities of Markdown or Typst.
- LaTeX components require local `latex`, `dvisvgm`, and the relevant TeX packages; compilation failures interrupt Lean elaboration.
- Page source paths are currently usually absolute.
- Lean expression JSON is tightly coupled to Lean's internal AST and remains an extensible interface; use it with care across Lean versions.
- The current serialization of universe-level `max`/`imax` has a duplicate-key issue; do not rely on its left and right operands being fully distinguishable.

## Related Documentation

- [Chinese README](README-zh.md)
- [ProofText syntax in Chinese](docs/ProofText-Syntax-zh.md)
- [ProofText English syntax](docs/ProofText-Syntax.md)
- [Recording proof JSON Schema](docs/schema/recording-proof.schema.json)
- [Recording function JSON Schema](docs/schema/recording-function.schema.json)
- [Module export layout](docs/ProofScript-Export-Layout-zh.md)
- Info model and snapshot schemas are generated in `.ProofScript/info/schema/`.

## PS4HTML Site Generator

PS4HTML is the site generator included in this repository under [`tools/ps4html/`](tools/ps4html/). It consumes the pages, proof trees and resources exported by ProofScript; Lean remains responsible for checking proofs. PS4HTML provides:

- HTML pages organized by Lean module, a project index, module navigation, cross-page links, theorem dependencies and grouped references.
- ProofText, theorem and lemma components, structured proof steps and branches, source-code views, syntax highlighting, images and LaTeX-generated SVGs. Missing rendering rules and malformed resources produce visible fallbacks or diagnostics.
- Lean2TeX expression-to-TeX rendering with configurable macros and variable names; bilingual Chinese/English proof text, KaTeX display and interactive variable highlighting.
   - Build orchestration for Lean and embedded Lean/Wasm computations, plus browser Worker renderers, local preview serving and the `lean2tex-report.json` diagnostics report. The `script_info` command configures presentation in Lean; artifact manifests select frozen configurations and invocation contracts. Cached rendering does not execute Lean. For example, `script_info «renderCalc» { renderer := «calc» }` selects the calculation renderer.

Install with `python3 -m pip install -e ./tools/ps4html` (Python 3.11+), then run `lake build MyLibrary:ps4html` in a Lean project and `ps4html serve` to preview `.PS4HTML/build/`. `ps4html make --cache` renders existing exports without rebuilding Lean. For computation toolchain requirements and limitations, see the [PS4HTML guide](tools/ps4html/README.md).
