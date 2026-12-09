import Lean

open Lean


namespace InfoJson

scoped instance (priority := high) : ToJson Name where
  toJson name :=
    let rec parts : Name → List Json
    | .anonymous => []
    | .str parent text => parts parent ++ [.str text]
    | .num parent index => parts parent ++ [toJson index]
    .arr (parts name).toArray

scoped instance (priority := high) : FromJson Name where
  fromJson? value := do
    let parts ← value.getArr?
    if parts.isEmpty then throw "Expected a nonempty qualified name"
    let mut name := Name.anonymous
    for part in parts do
      match part with
      | .str text =>
        if text.isEmpty then throw "Name components must not be empty"
        name := .str name text
      | _ => name := .num name (← fromJson? part)
    return name

end InfoJson
