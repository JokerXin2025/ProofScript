import ProofScript.Core.References

open Lean


namespace ProofScript

abbrev ReferenceKind := String

inductive DefinitionForm where
| «def»
| abbrev
deriving BEq, Inhabited, ToJson

instance : ToString DefinitionForm where
  toString
  | .«def» => "def"
  | .abbrev => "abbrev"

structure Component where
  kind : String
  value : Json
  /-- Declaration identity for theorem and definition components; omitted from the exported JSON. -/
  declaration : Option Name := none
  /-- Reference metadata is resolved in the page owner's final module view. -/
  references : Array RefInfo := #[]
deriving Inhabited

instance : ToJson Component where
  toJson component := Json.mkObj
    [("data", Json.mkObj [(component.kind, json% { value: $(component.value) })])]

structure Page where
  module : Name
  source : String
  components : Array Component
deriving ToJson

end ProofScript
