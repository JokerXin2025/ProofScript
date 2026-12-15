/-
    ProofScript.Utils.FileSystem
    Released under Apache 2.0 license as described in the file LICENSE.
    Authors: JokerXin
-/

import Lean


/-- Ensure the parent directory of the path exists, creating missing ancestors
recursively. It does nothing if the path has no parent. -/
def System.FilePath.ensureParentDir (path : System.FilePath) : IO Unit := do
  if let some parent := path.parent then IO.FS.createDirAll parent

/-- Write a JSON value in pretty form, creating missing parent directories first. -/
def System.FilePath.writeJsonFile (path : System.FilePath) (value : Lean.Json) : IO Unit := do
  path.ensureParentDir
  IO.FS.writeFile path value.pretty

/-- Read a file and parse its contents as JSON. -/
def System.FilePath.readJsonFile (path : System.FilePath) : IO Lean.Json := do
  match Lean.Json.parse (← IO.FS.readFile path) with
  | .ok value => pure value
  | .error message => throw <| IO.userError message

/-- Check that a relative path is nonempty and has no empty, `..` or backslash-containing
segment, so it cannot escape its root. Absoluteness is the caller's concern. -/
def isSafeRelativePath (path : String) : Bool :=
  !path.isEmpty && (path.splitOn "/").all fun part =>
    !part.isEmpty && part != ".." && !part.contains '\\'
