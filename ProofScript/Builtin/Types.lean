import ProofScript.Info.Decl.Commands
import Mathlib

import ProofScript.Page.Component.Title
import ProofScript.Page.Component.ProofText

-- TODO: determine the precedence of text-templates

#page (label := BuiltinTypes) title { Type Configurations in \b{ProofScript} }


decl_info Nat {
  var_name := "n",
  parameter_template := template% ${ self "\\in " type }$
}
decl_info Int {
  var_name := "n",
  parameter_template := template% ${ self "\\in " type }$
}
decl_info Rat {
  var_name := "q",
  parameter_template := template% ${ self "\\in " type }$
}
decl_info Real {
  var_name := "x",
  parameter_template := template% ${ self "\\in " type }$
}
decl_info Complex {
  var_name := "z",
  parameter_template := template% ${ self "\\in " type }$
}
