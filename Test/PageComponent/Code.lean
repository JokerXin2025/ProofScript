import ProofScript

set_option pageBuild true

open Lean Elab Command ProofScript

#page code ["lean"] "
  def f := 1
    def g := 2
  "

#page code r#"
plain text
"#

#page code ["   "] "blank language means none"

#page code ["LaTeX"] r#"
  \frac{1}{2}
"#

#page (label := «code-sample») code ["lean"] "
  def h := 3
"

add_i18n code «code-sample» [
  zh => "
  def h := 4
"
]
