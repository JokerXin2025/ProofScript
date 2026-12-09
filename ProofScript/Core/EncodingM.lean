/-
    ProofScript.Core.EncodingM
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import Lean

open Lean


namespace ProofScript

private structure EncodingState where
  nodes : Array Json := #[]

/-- The expression encoding monad.

- Use `encodeExpr` to encode Lean `Expr` values into the monad.
- Use `withEncodedExprs` to run the monad and finalize the JSON result.
-/
abbrev EncodingM := StateM EncodingState

private def appendNode (node : Json) : EncodingM Json := do
  let state ← get
  let index := state.nodes.size
  set { state with nodes := state.nodes.push node }
  return json% { "$ref": $(s!"e{index}") }

private def levelToJson : Level → Json
| .zero =>
    json% { kind: "level.zero"}
| .succ u =>
    json% { kind: "level.succ", level: $(levelToJson u) }
| .max u v =>
    json% { kind: "level.max", u: $(levelToJson u), v: $(levelToJson v) }
| .imax u v =>
    json% { kind: "level.imax", u: $(levelToJson u), v: $(levelToJson v) }
| .param name =>
    json% { kind: "level.param", name: $(name.toString) }
| .mvar lmvarId =>
    json% { kind: "level.mvar", id: $(lmvarId.name.toString) }

private def binderInfoToJson : BinderInfo → String
| .default        => "default"
| .implicit       => "implicit"
| .strictImplicit => "strictImplicit"
| .instImplicit   => "instImplicit"

private def literalToJson : Literal → Json
| .natVal n =>
    json% { kind: "literal.nat", value: $n }
| .strVal s =>
    json% { kind: "literal.str", value: $s }

private def mdataToJson (data : MData) : Json :=
  Json.mkObj <| data.entries.filterMap fun (name, value) =>
    match value with
    | .ofString value => some (name.toString, toJson value)
    | .ofBool value   => some (name.toString, toJson value)
    | .ofName value   => some (name.toString, toJson value)
    | .ofNat value    => some (name.toString, toJson value)
    | .ofInt value    => some (name.toString, toJson value)
    | .ofSyntax _     => none

/-- Encodes a Lean `Expr` into the `EncodingM` state and returns a JSON reference
object of the form `{"$ref": "e<index>"}`. Subexpressions are recursively encoded
and stored as separate entries in the `EncodingM` state. -/
partial def encodeExpr : Expr → EncodingM Json
| .bvar index =>
    appendNode <| json% {
      kind: "bvar",
      index: $index
    }
| .fvar id =>
    appendNode <| json% {
      kind: "fvar",
      id: $(id.name.toString)
    }
| .mvar id =>
    appendNode <| json% {
      kind: "mvar",
      id: $(id.name.toString)
    }
| .sort level =>
    appendNode <| json% {
      kind: "sort",
      level: $(levelToJson level)
    }
| .const name levels =>
    appendNode <| json% {
      kind: "const",
      name: $(name.toString),
      levels: $(levels.map levelToJson)
    }
| .app fn arg => do
    appendNode <| json% {
      kind: "app",
      fn: $(← encodeExpr fn),
      arg: $(← encodeExpr arg)
    }
| .lam name type body binderInfo => do
    appendNode <| json% {
      kind: "lam",
      binderName: $(name.toString),
      binderType: $(← encodeExpr type),
      body: $(← encodeExpr body),
      binderInfo: $(binderInfoToJson binderInfo)
    }
| .forallE name type body binderInfo => do
    appendNode <| json% {
      kind: "forallE",
      binderName: $(name.toString),
      binderType: $(← encodeExpr type),
      body: $(← encodeExpr body),
      binderInfo: $(binderInfoToJson binderInfo)
    }
| .letE name type value body nondep => do
    appendNode <| json% {
      kind: "letE",
      declName: $(name.toString),
      type: $(← encodeExpr type),
      value: $(← encodeExpr value),
      body: $(← encodeExpr body),
      nondep: $nondep
    }
| .lit lit =>
    appendNode <| json% {
      kind: "lit",
      lit: $(literalToJson lit)
    }
| .mdata data expr => do
    appendNode <| json% {
      kind: "mdata",
      data: $(mdataToJson data),
      expr: $(← encodeExpr expr)
    }
| .proj typeName index expr => do
    appendNode <| json% {
      kind: "proj",
      typeName: $(typeName.toString),
      index: $index,
      expr: $(← encodeExpr expr)
    }

/-- Runs an `EncodingM` action starting from an empty state, and builds a JSON
object combining the key-value pairs given by this action with an `"expressions"` field mapping each node ID (`"e<index>"`) to its encoded `Expr` JSON node. -/
def withEncodedExprs (action : EncodingM (List (String × Json))) : Json :=
  let (data, state) := action.run {}
  Json.mkObj <| data.concat
    ("expressions", Json.mkObj <|
      state.nodes.toList.zipIdx.map fun (node, index) => (s!"e{index}", node))

end ProofScript
