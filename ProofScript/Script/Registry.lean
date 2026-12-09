import Lean.Parser.Syntax
import Lean.EnvExtension
import ProofScript.Utils.SHA256
import ProofScript.Utils.Json
import ProofScript.Utils.JsonPath
import ProofScript.Core.ModuleExtensionEntries

namespace ProofScript

open Lean

inductive ScriptKind where
  | tactic | strategy | metadata
  deriving Inhabited, BEq

instance : ToJson ScriptKind where
  toJson
    | .tactic => "tactic"
    | .strategy => "strategy"
    | .metadata => "metadata"

structure ScriptRecordingConfig where
  /-- How the declaration participates in script execution and recording. -/
  kind : ScriptKind := .tactic
  /-- The named goal which continues the parent recording, when present. -/
  continuation : Option Lean.Name := none

def ScriptRecordingConfig.isStrategy (config : ScriptRecordingConfig) : Bool :=
  config.kind == .strategy

def ScriptRecordingConfig.isMetadata (config : ScriptRecordingConfig) : Bool :=
  config.kind == .metadata

/-- Which existing recorder version a new `script_recorder` delegates to on `execute`. -/
inductive ScriptRecorderBase where
  /-- Delegate to the most recently registered recorder version (default). -/
  | previous
  /-- Delegate directly to version zero (the auto-generated initial recorder). -/
  | init
  /-- Delegate to a previously registered recorder with the given label. -/
  | labeled (label : String)
  deriving Inhabited, BEq

/-- Declaration-time configuration for `script_recorder`. -/
structure ScriptRecorderConfig where
  /-- Optional label identifying this recorder version for future `base := "..."` lookups. -/
  label : Option String := none
  /-- Which existing recorder version `execute` runs inside this recorder. -/
  base : ScriptRecorderBase := .previous
  deriving Inhabited

/-- One generated recorder; the array index is its version number. -/
structure ScriptRecorderVersion where
  kind : Name
  label : Option String := none
  deriving Inhabited

structure ScriptTacticRegistration where
  ruleId : Lean.Name
  name : String
  sourceKind : Lean.Name
  executionKind : Lean.Name
  /-- Version zero is created with the script; later declarations append versions. -/
  recorders : Array ScriptRecorderVersion := #[]
  config : ScriptRecordingConfig := {}
  /-- The original declaration arguments, the sole source for recorder bindings. -/
  arguments : Array (TSyntax ``Lean.Parser.Command.macroArg) := #[]

/-- Recorder bodies are generated under a deterministic name from their parser kind. -/
def recorderBodyName (kind : Name) : Name := `_root_ ++ kind ++ `body

/-- The Environment is the source of truth. Editor re-elaboration rolls back the
    Environment, whereas process-wide IO refs survive the rollback. -/
inductive ScriptRegistrationEntry where
  | register (registration : ScriptTacticRegistration)
  | addRecorder (ruleId : Name) (recorder : ScriptRecorderVersion)

initialize scriptRegistrationExt : SimplePersistentEnvExtension ScriptRegistrationEntry
    (Array ScriptRegistrationEntry) ← registerSimplePersistentEnvExtension {
  name := `ProofScript.scriptRegistrations
  addEntryFn := fun state entry => state.push entry
  addImportedFn := fun entries => entries.foldl (· ++ ·) #[]
}

def scriptRegistrationsFromEntries (entries : Array ScriptRegistrationEntry) : List ScriptTacticRegistration := Id.run do
  let mut registrations := []
  for entry in entries do
    match entry with
    | .register registration =>
        registrations := registrations.filter (·.ruleId != registration.ruleId) ++ [registration]
    | .addRecorder ruleId recorder =>
        registrations := registrations.map fun registration =>
          if registration.ruleId == ruleId then
            { registration with recorders := registration.recorders.push recorder }
          else registration
  return registrations

def scriptTacticRegistrations (env : Environment) : List ScriptTacticRegistration :=
  scriptRegistrationsFromEntries (scriptRegistrationExt.getState env)

def ScriptTacticRegistration.recordingKind (registration : ScriptTacticRegistration) : Option Name :=
  registration.recorders.back?.map (·.kind)

/-- Explicit module closure supplied by the caller; the exporter environment is not the view. -/
def scriptRegistrationsInModules (env : Environment) (modules : Array Name) : List ScriptTacticRegistration :=
  scriptRegistrationsFromEntries <| modules.flatMap fun owner =>
    moduleExtensionEntries scriptRegistrationExt env owner

def scriptRegistrationForRecorder (env : Environment) (ruleId : Name) :
    Except String ScriptTacticRegistration := do
  let some registration := (scriptTacticRegistrations env).find? (·.ruleId == ruleId)
    | throw s!"[script recorder] unknown registration `{ruleId}`"
  return registration

open scoped InfoJson

/-- Immutable invocation metadata; generated parser/elaborator names are not contract identity. -/
structure RecordingContract where
  ruleId : Name
  name : String
  kind : ScriptKind
  continuation : Option Name
  deriving Inhabited, ToJson

def RecordingContract.ofRegistration (registration : ScriptTacticRegistration) : RecordingContract :=
  { ruleId := registration.ruleId, name := registration.name, kind := registration.config.kind,
    continuation := registration.config.continuation }

def RecordingContract.id (contract : RecordingContract) : String := (toJson contract).sha256

structure StepBinding where
  path : JsonPath
  contract : RecordingContract
  deriving Inhabited

def StepBinding.toJson (binding : StepBinding) := json% {
  path: $(binding.path),
  contractId: $(binding.contract.id)
}

instance : ToJson StepBinding := ⟨StepBinding.toJson⟩

end ProofScript
