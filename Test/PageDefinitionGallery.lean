import Test.SharedDeclInfo
import ProofScript
import Mathlib

/-!
  A visual gallery for the native definition page component. The declarations
  below use familiar mathematical constructions so that both their declaration
  heads and compiled bodies exercise Lean2TeX rendering.
-/

set_option pageBuild true
set_option maxHeartbeats 400000

open ProofScript
open scoped BigOperators

namespace PageDefinitionGallery

/-! ## Basic mathematical definitions -/

@[simp] #page def affineCombination (t x y : ℝ) : ℝ :=
  (1 - t) * x + t * y

decl_info affineCombination {
  names := [{ lang := zh, value := "仿射组合" },
    { lang := en, value := "Affine combination" }]
}

#page def intervalHull (a b : ℝ) : Set ℝ := Set.Icc (min a b) (max a b)

decl_info intervalHull {
  names := [{ lang := zh, value := "区间包" },
    { lang := en, value := "Interval hull" }]
}

noncomputable #page def differenceQuotient (f : ℝ → ℝ) (x h : ℝ) : ℝ :=
  (f (x + h) - f x) / h

decl_info differenceQuotient {
  names := [{ lang := zh, value := "差商" },
    { lang := en, value := "Difference quotient" }]
}

#page def polynomialEvaluation (p : Polynomial ℝ) (x : ℝ) : ℝ := p.eval x

decl_info polynomialEvaluation {
  names := [{ lang := zh, value := "多项式求值" },
    { lang := en, value := "Polynomial evaluation" }]
}

/-! ## Abbreviations and structured points -/

#page abbrev RealPolynomial := Polynomial ℝ

decl_info RealPolynomial {
  names := [{ lang := zh, value := "实系数多项式" },
    { lang := en, value := "Real polynomial" }]
}

#page abbrev Point2 := ℝ × ℝ

decl_info Point2 {
  names := [{ lang := zh, value := "平面点" },
    { lang := en, value := "Planar point" }]
}

protected #page abbrev Segment.Point := Point2

decl_info Segment.Point {
  names := [{ lang := zh, value := "线段端点" },
    { lang := en, value := "Segment endpoint" }]
}

noncomputable #page def midpoint (p q : Point2) : Point2 :=
  ((p.1 + q.1) / 2, (p.2 + q.2) / 2)

decl_info midpoint {
  names := [{ lang := zh, value := "中点" },
    { lang := en, value := "Midpoint" }]
}

protected noncomputable #page def Segment.center (a b : ℝ) : ℝ := (a + b) / 2

decl_info Segment.center {
  names := [{ lang := zh, value := "线段中心" },
    { lang := en, value := "Segment center" }]
}

#page def squaredDistance (p q : Point2) : ℝ :=
  (p.1 - q.1) ^ 2 + (p.2 - q.2) ^ 2

decl_info squaredDistance {
  names := [{ lang := zh, value := "平方距离" },
    { lang := en, value := "Squared distance" }]
}

#page def unitCircle : Set Point2 := { p | squaredDistance p (0, 0) = 1 }

decl_info unitCircle {
  names := [{ lang := zh, value := "单位圆" },
    { lang := en, value := "Unit circle" }]
}

/-! ## Recursive, equation-style, and `where` definitions -/

#page def fibonacci : ℕ → ℕ
  | 0 => 0
  | 1 => 1
  | n + 2 => fibonacci (n + 1) + fibonacci n

decl_info fibonacci {
  names := [{ lang := zh, value := "斐波那契数" },
    { lang := en, value := "Fibonacci number" }]
}

#page def geometricSum (r : ℝ) : ℕ → ℝ
  | 0 => 0
  | n + 1 => geometricSum r n + r ^ n

decl_info geometricSum {
  names := [{ lang := zh, value := "有限几何级数" },
    { lang := en, value := "Finite geometric sum" }]
}

noncomputable #page def normalizedPair (x y : ℝ) : ℝ × ℝ := normalize (x, y)
where
  normalize (p : ℝ × ℝ) : ℝ × ℝ :=
    let scale := max (|p.1|) (|p.2|)
    if scale = 0 then (0, 0) else (p.1 / scale, p.2 / scale)

decl_info normalizedPair {
  names := [{ lang := zh, value := "归一化坐标对" },
    { lang := en, value := "Normalized coordinate pair" }]
}

/-! ## Prefix and elaboration robustness -/

#page def diagonal.{u} {α : Type u} (x : α) : α × α := (x, x)

decl_info diagonal {
  names := [{ lang := zh, value := "对角复制" },
    { lang := en, value := "Diagonal copy" }]
}

noncomputable #page def supremumOrZero (s : Set ℝ) : ℝ := by
  classical
  exact if s.Nonempty then sSup s else 0

decl_info supremumOrZero {
  names := [{ lang := zh, value := "上确界或零" },
    { lang := en, value := "Supremum or zero" }]
}

nonrec #page def predecessorOrZero (n : ℕ) : ℕ := n - 1

decl_info predecessorOrZero {
  names := [{ lang := zh, value := "零截断前驱" },
    { lang := en, value := "Truncated predecessor" }]
}

partial #page def iterateSequence (n : ℕ) : ℕ := iterateSequence (n + 1)

decl_info iterateSequence {
  names := [{ lang := zh, value := "迭代序列" },
    { lang := en, value := "Iterated sequence" }]
}

unsafe #page def uncheckedCoordinate (p : Point2) : ℝ := p.1

decl_info uncheckedCoordinate {
  names := [{ lang := zh, value := "未检查坐标" },
    { lang := en, value := "Unchecked coordinate" }]
}

private noncomputable #page def privateSlope (a b : ℝ) : ℝ := (b - a) / 2

decl_info privateSlope {
  names := [{ lang := zh, value := "私有斜率示例" },
    { lang := en, value := "Private slope example" }]
}

noncomputable #page def choosePoint (s : Set Point2) (h : s.Nonempty) : Point2 :=
  Classical.choose h

decl_info choosePoint {
  names := [{ lang := zh, value := "选择点" },
    { lang := en, value := "Chosen point" }]
}

/-! ## A page-level ProofText index for checking definition references -/

#page text (label := «definition-gallery-index», lang := en) {
=\ Definition\ gallery\ <definition-gallery>

The\ page\ contains\ an\ affine\ combination\ \def{PageDefinitionGallery.affineCombination},
an\ interval\ hull\ \def{PageDefinitionGallery.intervalHull},\ a\ midpoint
\def{PageDefinitionGallery.midpoint},\ a\ recursive\ Fibonacci\ definition
\def{PageDefinitionGallery.fibonacci},\ and\ a\ noncomputable\ supremum
\def{PageDefinitionGallery.supremumOrZero}.
}

end PageDefinitionGallery
