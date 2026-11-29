/-
    ProofScript.Core.RecordedValueEncoding
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import ProofScript.Core.RecordedValue
import ProofScript.Core.ExpressionEncoding

open Lean

namespace ProofScript

abbrev EncodingM := ExpressionEncodingM

mutual

/-- Encode one recorder field and register only explicit expression leaves. -/
partial def encodeValue (value : RecordedValue) (path : JsonPath)
    : EncodingM Json := do
  match value with
  | .plain data => return Json.mkObj [("kind", toJson "plain"), ("value", data)]
  | .expression expr =>
      return Json.mkObj [("kind", toJson "expression"),
        ("value", ← encodeNativeExpression expr (path.push (.key "value")))]
  | .array values =>
      let values ← values.zipIdx.mapM fun (value, index) =>
        encodeValue value (path ++ #[.key "value", .index index])
      return Json.mkObj [("kind", toJson "array"), ("value", .arr values)]

private partial def encodeFields (fields : List (String × RecordedValue)) (path : JsonPath)
    : EncodingM (List (String × Json)) := do
  let sorted := fields.toArray.qsort fun a b => a.1 < b.1
  let fields ← sorted.mapM fun (name, value) => do
    return (name, ← encodeValue value (path.push (.key name)))
  return fields.toList

end

end ProofScript
