import ProofScript.Info.Decl.Commands
import ProofScript.Page.Component.Basic


#page title { Built-in Declaration Configurations }

#page sub title { \code{Init.Prelude} }

#page elab {

decl_info Eq {
  calc_symbol := r"=",
  templates := [
    r"=" => template%:45 ${ arg:46(0) r" = " arg:46(1) }$ ] }
decl_info HEq {
  calc_symbol := r"\textcolor{gray}=",
  templates := [
    r"\textcolor{gray}=" => template%:45 ${ arg:46(0) r" \textcolor{gray}= " arg:46(1) }$ ] }

-- `True` has no templates
decl_info False {
  templates := [
    r"\bot" => template%:125 ${ r"\bot" }$
    "CONTRA" | en => template% { "CONTRADICTION" } ] }
decl_info Not {
  templates := [
    r"\neg" => template%:50 ${ r"\neg " arg:50(0) }$
    "not-true" | en => template% { arg(0) "is not true" } ] }

decl_info Prod {
  templates := [
    r"\times" => template%:75 ${ arg:75(0) r"\times " arg:70(1) }$ ] }
decl_info templates Prod.mk + []
decl_info templates Prod.fst + []
decl_info templates Prod.snd + []
decl_info And {
  templates := [
    r"\wedge" => template%:35 ${ arg:35(0) r"\wedge " arg:35(1) }$ ] }
decl_info Or {
  templates := [
    r"\lor" => template%:30 ${ arg:30(0) r"\lor " arg:30(1) }$ ] }

/- decl_info wrapper Subtype -/
/- `ite`, `dite` -/

/- `Nat` -/
decl_info wrapper OfNat.ofNat 1

decl_info LE.le {
  calc_symbol := r"\leqslant",
  templates := [
    r"\leqslant" => template%:45 ${ arg:46(0) r" \leqslant " arg:46(1) }$ ] }
decl_info LT.lt {
  calc_symbol := r"<",
  templates := [
    r"<" => template%:45 ${ arg:46(0) r" < " arg:46(1) }$ ] }
decl_info GE.ge {
  calc_symbol := r"\geqslant",
  templates := [
    r"\geqslant" => template%:45 ${ arg:46(0) r" \geqslant " arg:46(1) }$ ] }
decl_info GT.gt {
  calc_symbol := r">",
  templates := [
    r">" => template%:45 ${ arg:46(0) r" > " arg:46(1) }$ ] }
decl_info Max.max {
  templates := [
    r"max{}" => template%:120 ${ r"\max\left\{" arg:0(0) r"," arg:0(1) r"\right\}" }$
    r"max()" => template%:120 ${ r"\max\left(" arg:0(0) r"," arg:0(1) r"\right)" }$ ] }
decl_info Min.min {
  templates := [
    r"min{}" => template%:120 ${ r"\min\left\{" arg:0(0) r"," arg:0(1) r"\right\}" }$
    r"min()" => template%:120 ${ r"\min\left(" arg:0(0) r"," arg:0(1) r"\right)" }$ ] }

decl_info HAdd.hAdd {
  templates := [
    "+" => template%:65 ${ arg:65(0) " + " arg:70(1) }$ ] }
decl_info HSub.hSub {
  templates := [
    "-" => template%:65 ${ arg:65(0) " - " arg:70(1) }$ ] }
decl_info HMul.hMul {
  templates := [
    r"\," => template%:75 ${ arg:75(0) r"\," arg:70(1) }$
    r"\cdot" => template%:75 ${ arg:75(0) r"\cdot " arg:70(1) }$
    "times" | zh => template% { arg(0) "乘" arg(1) }
    "product" | zh => template% { arg(0) "与" arg(1) "的乘积" } ] }
decl_info HDiv.hDiv {
  templates := [
    r"\frac" => template%:90 ${ r"\frac{" arg:0(0) r"}{" arg:0(1) r"}" }$
    r"\dfrac" => template%:90 ${ r"\dfrac{" arg:0(0) r"}{" arg:0(1) r"}" }$
    r"/" => template%:75 ${ arg:76(0) r"\mathbin /" arg:76(1) }$
    "divided-by" | zh => template% { arg(0) "除以" arg(1) }
    "divide" | zh => template% { arg(1) "除" arg(0) }
    "quotient" | zh => template% { arg(0) "与" arg(1) "的商" } ] }
decl_info HMod.hMod {
  templates := [
    r"\bmod" => template%:75 ${ arg:76(0) r"\bmod " arg:76(1) }$ ] }
decl_info HPow.hPow {
  templates := [
    r"^" => template%:105 ${ arg:106(0) r"^{" arg:0(1) r"}" }$
    "power" | zh => template% { arg(0) "的" arg(1) "次方" } ] }
decl_info HSMul.hSMul {
  templates := [
    r"\cdot" => template%:75 ${ arg:75(0) r"\cdot " arg:70(1) }$ ] }
/- `Zero.zero` and `One.one` -/
decl_info alias Add.add -> HAdd.hAdd
decl_info alias Sub.sub -> HSub.hSub
decl_info alias Mul.mul -> HMul.hMul
decl_info Neg.neg {
  templates := [
    "-" => template%:68 ${ r"- " arg:69(0) }$ ] }
decl_info alias Div.div -> HDiv.hDiv
decl_info Inv.inv {
  templates := [
    r"-1" => template%:105 ${ arg:106(0) r"^{-1}" }$
    "reciprocal" | zh => template% { arg(0) "的倒数" } ] }
decl_info alias Mod.mod -> HMod.hMod
decl_info Dvd.dvd {
  calc_symbol := r"\mid",
  templates := [
    r"\mid" => template%:45 ${ arg:46(0) r" \mid " arg:46(1) }$ ] }
decl_info alias Pow.pow -> HPow.hPow
decl_info alias NatPow.pow -> HPow.hPow
decl_info alias HomogeneousPow.pow -> HPow.hPow
decl_info alias SMul.smul -> HSMul.hSMul

decl_info Membership.mem {
  templates := [
    r"\in" => template%:45 ${ arg:46(1) r"\in " arg:46(0) }$ ] }

}


#page sub title { \code{Init.Core} }

#page elab {

decl_info Iff {
  calc_symbol := r"\iff",
  templates := [
    r"\iff" => template%:20 ${ arg:21(0) r"\iff " arg:21(1) }$ ] }
decl_info Sum {
  templates := [
    r"\oplus" => template%:30 ${ arg:30(0) r"\oplus " arg:30(1) }$ ] }
decl_info templates Exists + []

decl_info HasEquiv.Equiv {
  calc_symbol := r"\sim",
  templates := [
    r"\sim" => template%:45 ${ arg:46(0) r" \sim " arg:46(1) }$ ] }
decl_info HasSubset.Subset {
  calc_symbol := r"\subseteq",
  templates := [
    r"\subseteq" => template%:45 ${ arg:46(0) r" \subseteq " arg:46(1) }$ ] }
decl_info HasSSubset.SSubset {
  calc_symbol := r"\subset",
  templates := [
    r"\subset" => template%:45 ${ arg:46(0) r" \subset " arg:46(1) }$ ] }
decl_info Superset {
  calc_symbol := r"\supseteq",
  templates := [
    r"\supseteq" => template%:45 ${ arg:46(0) r" \supseteq " arg:46(1) }$ ] }
decl_info SSuperset {
  calc_symbol := r"\supset",
  templates := [
    r"\supset" => template%:45 ${ arg:46(0) r" \supset " arg:46(1) }$ ] }

decl_info Union.union {
  templates := [
    r"\cup" => template%:60 ${ arg:60(0) r"\cup " arg:60(1) }$ ] }
decl_info Inter.inter {
  templates := [
    r"\cap" => template%:75 ${ arg:75(0) r"\cap " arg:70(1) }$ ] }
decl_info SDiff.sdiff {
  templates := [
    r"\setminus" => template%:62 ${ arg:63(0) r" \setminus " arg:63(1) }$ ] }

decl_info EmptyCollection.emptyCollection {
  templates := [
    r"nothing" => template%:125 ${ r"\varnothing" }$
    r"{}" => template%:125 ${ r"\{\}" }$ ] }
-- `Insert.insert` , `Singleton.singleton` and `Sep.sep` need advanced templates

decl_info Ne {
  calc_symbol := r"\ne",
  templates := [
    r"\ne" => template%:45 ${ arg:46(0) r" \ne " arg:46(1) }$ ] }

}
