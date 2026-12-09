import ProofScript.Output.Manifest

namespace ProofScript

open Lean

/-- Invert exported names, including numeric private-name components and quoted dots.
Term parsing cannot read a numeric private component without interpreting it as a projection.
-/
def printedName (_env : Environment) (text : String) : Except String Name := do
  let mut parts : Array (String × Bool) := #[]
  let mut part := ""
  let mut escaped := false
  let mut inside := false
  for char in text.toList do
    if char == '«' && !inside then
      unless part.isEmpty do throw "invalid printed name escape"
      escaped := true
      inside := true
    else if char == '»' && inside then inside := false
    else if char == '.' && !inside then
      if part.isEmpty then throw "empty printed name component"
      parts := parts.push (part, escaped)
      part := ""
      escaped := false
    else part := part.push char
  if inside || part.isEmpty then throw "invalid printed declaration name"
  parts := parts.push (part, escaped)
  let mut name := Name.anonymous
  for (component, quoted) in parts do
    name := if quoted then .str name component else match component.toNat? with
      | some number => .num name number
      | none => .str name component
  return name

private def add (dependencies : Array Name) (dependency : Name) : Array Name :=
  if dependencies.contains dependency then dependencies else dependencies.push dependency

/-- Recorder replay can create auxiliary constants that disappear when its
    temporary elaboration state is restored. They are not independent rendering
    targets, even when an auxiliary with the same name survives in the final
    environment. Strip the private prefix so private user declarations still
    contribute their Info; only the remaining internal name is excluded. -/
private def addExpressionDependency (dependencies : Array Name) (dependency : Name) : Array Name :=
  if (privateToUserName dependency).isInternal then dependencies
  else add dependencies dependency

/-- Follow structural edges and effective naming-type annotations from an
    explicit expression root. Ordinary JSON and unrelated metadata are not
    searched for declarations. Citation suppression cannot hide rendering use. -/
private partial def expressionDependencies (env : Environment) (table root : Json) :
    Except String (Array Name) := do
  return (← visit root #[] #[]).2
where
  -- Metadata belongs to an occurrence, even when its structural node is shared.
  -- Peel wrappers before deduplicating that node, retaining the outermost value.
  occurrence (value : Json) (reference : Option String := none)
      (type : Option Json := none) : Except String (Option String × Json × Option Json) := do
    if let .ok id := value.getObjValAs? String "$ref" then
      return ← occurrence (← table.getObjVal? id) (some id) type
    if (value.getObjValAs? String "kind").toOption == some "mdata" then
      let data ← value.getObjVal? "data"
      let type := type.orElse fun _ => (data.getObjVal? "ProofScript.type").toOption
      return ← occurrence (← value.getObjVal? "expr") none type
    return (reference, value, type)
  visit (value : Json) (seen : Array String) (dependencies : Array Name) :
      Except String (Array String × Array Name) := do
    let (reference, value, type) ← occurrence value
    let mut seen := seen
    let mut dependencies := dependencies
    if let some (.str descriptor) := type then
      if descriptor.startsWith "decl:" then
        let name ← printedName env (descriptor.drop 5).toString
        dependencies := addExpressionDependency dependencies name
    if let some id := reference then
      if seen.contains id then return (seen, dependencies)
      seen := seen.push id
    let kind := (value.getObjValAs? String "kind").toOption.getD ""
    if kind == "const" then
      let name ← printedName env (← value.getObjValAs? String "name")
      dependencies := addExpressionDependency dependencies name
    let fields : Array String := match kind with
      | "app" => #["fn", "arg"]
      | "lam" => #["binderType", "body"]
      | "forallE" => #["binderType", "body"]
      | "letE" => #["type", "value", "body"]
      | "proj" => #["expr"]
      | _ => #[]
    for field in fields do
      (seen, dependencies) ← visit (← value.getObjVal? field) seen dependencies
    return (seen, dependencies)

/-- Check completed invocation positions supplied by the structured assembler.
    Encoded ordinary JSON is never searched for apparent nested proof steps. -/
def validateStepBindings (proof : Array Json) (bindings : Array StepBinding)
    (paths : Array JsonPath) : Except String Unit := do
  if paths.size != bindings.size then throw "recording contains orphan or duplicate contract bindings"
  let document := Json.mkObj [("proof", .arr proof)]
  for index in [:proof.size] do
    unless paths.contains #[.key "proof", .index index] do
      throw "recording contains an unstructured root proof step"
  let mut seen := #[]
  for path in paths do
    if seen.contains path then throw "recording contains duplicate invocation positions"
    seen := seen.push path
    let step ← JsonPath.get? path document
    let ruleId ← step.getObjValAs? String "$ruleId"
    let matching := bindings.filter (·.path == path)
    unless matching.size == 1 && matching[0]!.contract.ruleId.toString == ruleId do
      throw s!"missing or mismatched invocation contract at {(toJson path).compress}"

private def contextExpressions (context : Json) : Except String (Array Json) := do
  let mut expressions := #[]
  for condition in ← context.getObjValAs? (Array Json) "conditions" do
    expressions := expressions.push condition
  for parameter in ← context.getObjValAs? (Array Json) "parameters" do
    expressions := expressions.push (← parameter.getObjVal? "type")
    expressions := expressions.push (← parameter.getObjVal? "variable")
  return expressions

private partial def valueExpressions (value : Json) : Except String (Array Json) := do
  match ← value.getObjValAs? String "kind" with
  | "expr" => return #[← value.getObjVal? "value"]
  | "array" =>
      let mut expressions := #[]
      for item in ← value.getObjValAs? (Array Json) "value" do
        expressions := expressions ++ (← valueExpressions item)
      return expressions
  | "plain" => return #[]
  | kind => throw s!"invalid recorded value kind '{kind}'"

private partial def stepExpressions (steps : Array Json) : Except String (Array Json) := do
  let mut expressions := #[]
  for step in steps do
    let .obj fields := step | throw "recorded proof step must be a JSON object"
    for (key, value) in fields.toList do
      if key == "$ruleId" then continue
      else if key == "$branches" then
        for branch in ← fromJson? (α := Array Json) value do
          expressions := expressions ++ (← stepExpressions (← branch.getObjValAs? (Array Json) "proof"))
      else if key == "$context_before" || key == "$context_after" then
        expressions := expressions ++ (← contextExpressions value)
      else
        expressions := expressions ++ (← valueExpressions value)
  return expressions

/-- Only structural statement/context fields and tagged expression leaves may
    enter expression traversal. Contract-bound theorem steps independently
    contribute theorem rendering use; field schemas never reinterpret a plain
    JSON value as an expression. -/
def recordedDependencies (env : Environment) (table document : Json)
    (bindings : Array StepBinding) :
    Except String (Array Name) := do
  let mut roots := #[]
  if let .ok statement := document.getObjVal? "statement" then
    roots := roots ++ (← contextExpressions statement)
    roots := roots.push (← statement.getObjVal? "conclusion")
  if let .ok proof := document.getObjValAs? (Array Json) "proof" then
    roots := roots ++ (← stepExpressions proof)
  let mut dependencies := #[]
  for expression in roots do
    for dependency in ← expressionDependencies env table expression do
      dependencies := add dependencies dependency
  for binding in bindings do
    let step ← JsonPath.get? binding.path document
    if let .ok theoremField := step.getObjVal? "theorem" then
      if (theoremField.getObjValAs? String "kind").toOption != some "plain" then continue
      let .ok theoremName := theoremField.getObjValAs? String "value" | continue
      let name ← printedName env theoremName
      dependencies := add dependencies name
  return dependencies

end ProofScript
