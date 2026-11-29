import Test.SharedDeclInfo
import ProofScript
import Mathlib

/-!
  Natural-looking Mathlib proofs for the strategy recorder and PS4HTML.
  Build with `lake build +Test.PageStrategyGallery:ps4html`.
-/

set_option pageBuild true
set_option maxHeartbeats 400000

open ProofScript

namespace PageStrategyGallery

/-! Contradiction and case analysis. -/

#page theorem square_nonnegative_by_contradiction (x : ℝ) : 0 ≤ x ^ 2 := script
  contra h
  | proof =>
    nlinarith [sq_nonneg x]

theorem_info square_nonnegative_by_contradiction {
  names := [{ lang := zh, value := "平方的非负性（反证法）" },
    { lang := en, value := "Non-negativity of a square by contradiction" }],
  tags := [{ lang := zh, value := "反证法" }, { lang := en, value := "contradiction" }]
}

#page theorem absolute_value_cases (x : ℝ) :
    0 ≤ x ∨ x ≤ 0 → |x| = x ∨ |x| = -x := script
  intro h
  cases_by h
  | left =>
    left
    simp [abs_of_nonneg hp]
  | right =>
    right
    simp [abs_of_nonpos hq]

theorem_info absolute_value_cases {
  names := [{ lang := zh, value := "绝对值的符号分类" },
    { lang := en, value := "The two cases for an absolute value" }],
  tags := [{ lang := zh, value := "分类讨论" }, { lang := en, value := "case analysis" }]
}

#page theorem proposition_cases (x : ℝ) :
    x = 0 ∨ x ≠ 0 := script
  cases_on (x = 0)
  | true h =>
    left
    exact h
  | false h =>
    right
    exact h

theorem_info proposition_cases {
  names := [{ lang := zh, value := "命题真假分类讨论" },
    { lang := en, value := "A proposition by cases" }],
  tags := [{ lang := zh, value := "分类讨论" }, { lang := en, value := "case analysis" }]
}

/-! Ordinary induction on the successor presentation of a natural number. -/

#page theorem natural_add_zero (n : ℕ) :
    n + 0 = n := script
  induction n
  | zero =>
    norm_num
  | succ n ih =>
    trivial

theorem_info natural_add_zero {
  names := [{ lang := zh, value := "自然数加零" },
    { lang := en, value := "Adding zero to a natural number" }],
  tags := [{ lang := zh, value := "数学归纳法" }, { lang := en, value := "induction" }]
}

/-! Strong induction and explicit existential construction. -/

#page theorem zero_or_successor (n : ℕ) :
    n = 0 ∨ ∃ k : ℕ, n = k + 1 := script
  complete_induction n
  | zero =>
    left
    trivial
  | succ n ih =>
    right
    witness
    | data =>
      exact n
    | proof =>
      trivial

theorem_info zero_or_successor {
  names := [{ lang := zh, value := "自然数的零或后继形式" },
    { lang := en, value := "Zero or a successor" }],
  tags := [{ lang := zh, value := "强归纳法" }, { lang := en, value := "strong induction" }]
}

#page theorem exists_real_square_one : ∃ x : ℝ, x ^ 2 = 1 := script
  witness
  | data =>
    exact (1 : ℝ)
  | proof =>
    norm_num

theorem_info exists_real_square_one {
  names := [{ lang := zh, value := "平方为一的实数存在性" },
    { lang := en, value := "Existence of a real square root of one" }],
  tags := [{ lang := zh, value := "构造法" }, { lang := en, value := "construction" }]
}

/-! Equivalence, conjunction, and a named intermediate claim. -/

#page theorem intersection_membership (s t : Set ℝ) (x : ℝ) :
    x ∈ s ∩ t ↔ x ∈ s ∧ x ∈ t := script
  split_iff
  | suffice h =>
    exact h
  | necess h =>
    exact h

theorem_info intersection_membership {
  names := [{ lang := zh, value := "交集中的元素" },
    { lang := en, value := "Membership in an intersection" }],
  tags := [{ lang := zh, value := "等价变形" }, { lang := en, value := "equivalence" }]
}

structure PositiveRectangle (a b : ℝ) : Prop where
  width_pos : 0 < a
  height_pos : 0 < b

#page theorem positive_rectangle (a b : ℝ) (ha : 0 < a) (hb : 0 < b) :
    PositiveRectangle a b := script
  constructor! PositiveRectangle.mk
  | width_pos =>
    exact ha
  | height_pos =>
    exact hb

theorem_info positive_rectangle {
  names := [{ lang := zh, value := "由正边长构造矩形" },
    { lang := en, value := "Constructing a rectangle from positive sides" }],
  tags := [{ lang := zh, value := "构造器" }, { lang := en, value := "constructor" }]
}

#page theorem commutativity_with_claim (a b : ℝ) : a + b = b + a := script
  claim h_comm : a + b = b + a
  | proof =>
    ring
  exact h_comm

theorem_info commutativity_with_claim {
  names := [{ lang := zh, value := "交换律的中间断言" },
    { lang := en, value := "Commutativity via an intermediate claim" }],
  tags := [{ lang := zh, value := "断言策略" }, { lang := en, value := "intermediate claim" }]
}

end PageStrategyGallery
