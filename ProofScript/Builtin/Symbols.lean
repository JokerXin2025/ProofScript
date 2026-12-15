import ProofScript.Info.Decl.Commands
import ProofScript.Page.Component.Title
import ProofScript.Page.Component.ProofText


-- TODO: determine the precedence of text-templates

#page (label := BuiltinSymbols) title { Symbol Configurations }

#page (label := BuiltinRelations) sub title { Relations }

/- `Init.Prelude` -/
decl_info relation Eq r"="                (mode := formula)
decl_info alias HEq -> Eq
decl_info relation LE.le r"\leqslant"     (mode := formula)
decl_info relation LT.lt r"<"             (mode := formula)
decl_info relation GE.ge r"\geqslant"     (mode := formula)
decl_info relation GT.gt r">"             (mode := formula)
-- `Max.max` is preferably rendered by template "\\max"
-- `Min.min` is preferably rendered by template "\\min"
decl_info relation Dvd.dvd r"\mid"        (mode := formula)
decl_info relation Membership.mem r"\in"  (mode := formula)

/- `Init.Core` -/
decl_info relation Ne r"\ne"              (mode := formula)


#page (label := BuiltinOperators) sub title { Operators }

/- `Init.Prelude` -/
-- `Not` is preferably rendered by template "not-true"
decl_info prefix Neg.neg r"-"         (mode := formula, precedence := 75)
-- `Inv.inv` is preferably rendered by template "-1"
decl_info infixl HAdd.hAdd r"+"       (mode := formula, precedence := 65)
decl_info infixl HSub.hSub r"-"       (mode := formula, precedence := 65)
decl_info infixl HMul.hMul r"\,"      (mode := formula, precedence := 70)
-- `HDiv.hDiv` is preferably rendered by template "\\frac"
decl_info infixr HMod.hMod r"\bmod"   (mode := formula, precedence := 70)
-- `HPow.hPow` is preferably rendered by template "^"
decl_info infixr HSMul.hSMul r"\cdot" (mode := formula, precedence := 70)
decl_info alias Add.add -> HAdd.hAdd
decl_info alias Sub.sub -> HSub.hSub
decl_info alias Mul.mul -> HMul.hMul
decl_info alias Div.div -> HDiv.hDiv
decl_info alias Mod.mod -> HMod.hMod
decl_info alias Pow.pow -> HPow.hPow
decl_info alias NatPow.pow -> HPow.hPow
decl_info alias HomogeneousPow.pow -> HPow.hPow
decl_info alias SMul.smul -> HSMul.hSMul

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
