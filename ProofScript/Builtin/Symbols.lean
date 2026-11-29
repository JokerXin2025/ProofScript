import ProofScript.Info.Decl.Commands
import Mathlib

import ProofScript.Extensions.Title
import ProofScript.Extensions.ProofText

-- TODO: determine the precedence of text-templates

#page title "Symbol Configurations"


#page sub title (label := "BuiltinRelations")
"Relations"

decl_info relation Eq r"="                (mode := formula)
decl_info relation Ne r"\ne"              (mode := formula)
decl_info relation LE.le r"\leqslant"     (mode := formula)
decl_info relation LT.lt r"<"             (mode := formula)
decl_info relation GE.ge r"\geqslant"     (mode := formula)
decl_info relation GT.gt r">"             (mode := formula)
decl_info relation Membership.mem r"\in"  (mode := formula)
decl_info relation Dvd.dvd r"\mid"        (mode := formula)


#page sub title (label := "BuiltinUnaryOperators")
"Unary Operators"

decl_info prefix Neg.neg r"-"         (mode := formula, precedence := 75)
decl_info postfix Nat.factorial r"!"  (mode := formula, precedence := 100)


#page sub title (label := "BuiltinBinaryOperators")
"Binary Operators"

decl_info infixl HAdd.hAdd r"+"       (mode := formula, precedence := 65)
decl_info infixl HSub.hSub r"-"       (mode := formula, precedence := 65)
decl_info infixl HMul.hMul r""        (mode := formula, precedence := 70)
decl_info infixr HSMul.hSMul r"\cdot" (mode := formula, precedence := 70)
-- `HDiv.hDiv` is preferably rendered by template "\\frac"
-- `Inv.inv` is preferably rendered by template "-1"
-- `HPow.hPow` is preferably rendered by template "^"

decl_info templates HMul.hMul + [
  "\\cdot" =>
    template%:70 ${ arg(0) r"\cdot" arg(1) }$
  "times" | zh =>
    template%:70 { arg(0) "乘" arg(1) }
  "product" | zh =>
    template% { arg(0) "与" arg(1) "的乘积" }
]

decl_info templates HDiv.hDiv + [
  "\\frac" =>
    template%:100 ${ r"\frac{" arg!(0) r"}{" arg!(1) r"}" }$
  "\\dfrac" =>
    template%:100 ${ r"\dfrac{" arg!(0) r"}{" arg!(1) r"}" }$
  "/" =>
    template%:70 ${ arg(0) r"\mathbin /" arg(1) }$
  "divided-by" | zh =>
    template%:70 { arg(0) "除以" arg(1) }
  "divide" | zh =>
    template%:70 { arg(1) "除" arg(0) }
  "quotient" | zh =>
    template% { arg(0) "与" arg(1) "的商" }
]

decl_info templates Inv.inv + [
  "-1" =>
    template%:80 ${ arg(0) r"^{-1}" }$
  "reciprocal" | zh =>
    template% { arg(0) "的倒数" }
]

decl_info templates HPow.hPow + [
  "^" =>
    template%:80 ${ arg(0) r"^{" arg!(1) r"}" }$
  "power" | zh =>
    template% { arg(0) "的" arg(1) "次方" }
]
