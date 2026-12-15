import ProofScript.Output.Module
import ProofScript.Output.Dependencies
import ProofScript.Utils.FileSystem

open Lean System

/-- Export one completed page-mode module without loading or invoking PS4HTML. -/
unsafe def main (args : List String) : IO UInt32 := do
  let [descriptor, output, publisher, framework, ownerText] := args
    | throw <| IO.userError
        "usage: proofscript-module-export DESCRIPTOR OUTPUT_ROOT PUBLISHER PROOFSCRIPT_ROOT MODULE"
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let owner ← IO.ofExcept <| ProofScript.printedName (← mkEmptyEnvironment) ownerText
  let some manifestFile ← IO.getEnv "PROOF_SCRIPT_BUILD_MANIFEST"
    | throw <| IO.userError "module export requires a Lake build manifest"
  let session ← (FilePath.mk manifestFile).readJsonFile
  let registry ← ProofScript.ProjectRegistry.fromSession session #[owner]
  let env ← importModules #[{ module := owner }] {} (trustLevel := 0) (loadExts := true)
  let moduleEntries : Array Json ← IO.ofExcept <| session.getObjValAs? (Array Json) "modules"
  let some moduleEntry := moduleEntries.find? fun entry =>
    (entry.getObjValAs? String "name").toOption == some ownerText
    | throw <| IO.userError s!"missing module source for {owner}"
  let source ← IO.ofExcept <| moduleEntry.getObjValAs? String "source"
  let value ← ProofScript.moduleDescriptor env registry owner source
  let expected ← IO.ofExcept <| session.getObjValAs? String "moduleManifest"
  unless (value.getObjValAs? String "manifest").toOption == some expected do
    throw <| IO.userError "Lake and Lean disagree on the encoded module path"
  (FilePath.mk descriptor).writeJsonFile value
  let python := (← IO.getEnv "PROOF_SCRIPT_PYTHON").getD "python3"
  let process ← IO.Process.output {
    cmd := python,
    args := #[publisher, descriptor, output, (← IO.currentDir).toString, framework, manifestFile]
  }
  unless process.exitCode == 0 do
    throw <| IO.userError s!"ProofScript module publication failed: {process.stderr}\n{process.stdout}"
  return 0
