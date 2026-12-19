# ProofScript

ProofScript 是一个面向 [Lean 4](https://lean-lang.org/) 的编译期语言扩展.
它提供一套结构化、可扩展且语义增强的证明 DSL, 将 Lean 证明的实时目标、策略参数和分支结构录制并导出为 JSON,
同时, ProofScript 还集成了 ProofText 正文、定理表述、图片、LaTeX SVG 等页面组件, 页面构建会将这些数据编译并导出为 JSON, 供渲染器或其他下游工具消费.

ProofScript 内置 PS4HTML 站点工具，源码位于 [`tools/ps4html/`](tools/ps4html/)，无需另行下载 PS4HTML 仓库。
在仓库根目录安装（Python 3.11+，建议使用虚拟环境）：

```sh
python3 -m pip install -e ./tools/ps4html
```

在用户 Lean 项目中配置 ProofScript 依赖、执行 `lake update` 后，运行 `lake build MyLibrary:ps4html`（将 `MyLibrary` 替换为实际库名），输出为
`.PS4HTML/build/index.html`；`ps4html serve` 提供本地预览。计算页面另需 Node、Emscripten 和匹配的 Lean/Wasm runtime。
每个 script 步骤对应一个对象：框架管理 `$ruleId` 和 `$branches`，录制器写入的 `$target_before`、`$target_after` 等字段使用带标记的单值协议。旧产物需重新运行 Lake 导出目标构建。
详细使用说明见 [PS4HTML 文档](tools/ps4html/README.md)。

普通 `lake build` 和 IDE 默认只检查证明。`#page theorem` / `#page lemma` 生成原生 Lean theorem；普通 `term`、`by` 和 equation proof 不录制步骤，页面目标才会持久化页面证明、组件和依赖数据，也不会在普通构建中启动 LaTeX 或计算资源构建。Info 命令仍校验字段和目标；`pageBuild = false` 区间不记录 Info、组件或请求，之后重新开启也不会补录。`lake build MyLibrary:ps4html`
自动启用页面模式，在 `.lake/proofscript/<包名>/<库名>/` 中编译所需源码，保留普通 `.lake/build/` 缓存。

## 目录

- [快速开始](#快速开始)
- [形式化证明](#形式化证明)
- [ProofText](#prooftext)
- [自动文献管理系统](#自动文献管理系统)
- [其它页面组件](#其它页面组件)
- [统一 Info 配置](#统一-info-配置)
- [页面导出](#页面导出)
- [环境要求](#环境要求)
- [当前限制](#当前限制)
- [相关文档](#相关文档)
- [PS4HTML 站点生成器](#ps4html-站点生成器)

## 快速开始

在 `lakefile.toml` 中添加 ProofScript 作为依赖并执行 `lake update` 后, 即可在 Lean 项目中使用.

```lean
import ProofScript

#page (label := introduction) title { Introduction }

#page text {
This page contains a recorded theorem. See \thm{mainResult}.
}

#page theorem mainResult (P : Prop) (h : P) : P := script
  assumption
theorem_info mainResult { names := [{ lang := en, value := "Main Result" }] }

#page references

```

假设上述 Lean 文件为 `./Project/Module/Page.lean` , 则编译后证明和页面信息将分别导出至:

```text
./.ProofScript/pages/Project/Module/Page.json
./.ProofScript/proofs/Project/Module/Page/<编码后的声明名>.json
```


## 形式化证明

### 原生页面定理与引理

`#page theorem` 和 `#page lemma` 接受与 Lean 原生 `theorem`、`lemma` 相同的非
`mutual` 声明语法，包括文档注释、attributes、可见性 modifier、显式 universe、
普通/隐式/instance/匿名 binder、term proof、`by` proof、equation declaration、
`where`、`termination_by` 和 `decreasing_by`：

```lean
/-- 页面定理可以保留完整的 Lean 原生声明头。 -/
@[simp] protected #page theorem native_refl.{u} {α : Sort u}
    (x : α) : x = x := by
  rfl

#page theorem equation_refl : (n : Nat) → n = n
  | _ => rfl

#page theorem with_where (n : Nat) : n = n := by
  exact local_refl n
where
  local_refl (n : Nat) : n = n := by
    rfl
```

native body 直接交给 Lean theorem elaborator，不会复制到 ProofScript helper。
Equation compiler、递归调用、termination 检查以及原生 modifier 语义都由 Lean 处理；
最终声明仍是普通 Lean theorem/lemma，公开名称、类型、universe、attributes 和可见性
保持不变。

原生 `term` 和 `by` proof 导出 **code-only** proof resource：保留 statement、源码、
semantic code 和 expression table，但不包含 recorded script steps。
如果需要录制 ProofScript 步骤，必须显式使用 `:= script`：

```lean
#page theorem recorded (P : Prop) (h : P) : P := script
  assumption
```

script 路径继续使用内部 helper 和 recorder，但公开 theorem/lemma 及页面元数据仍使用
声明时的名称。`:= by` 是普通 Lean tactic mode，不会隐式启用 ProofScript script tactics。
页面组件标签按命令分别为 `theorem` 或 `lemma`。

### 脚本模式

ProofScript 中引入了由 `:= script` 引导的脚本模式来代替策略模式. 在 `:= script` 中，用户应使用不带前缀的脚本策略名；框架会自动将其改写为内部执行入口 `script_<name>`，录制时使用 `_script_<name>`. 其在语法上和策略模式一致 （并且实际上正是基于策略模式构建）, 脚本模式大致包含以下三类基本元素:

1. 步骤: `intro`、`apply` 等作为形式化证明中的逻辑单元, 它们相比一般的 Lean 策略具有更强的语义性.
2. 概略: `split_and`、`contra`、`induction` 等在宏观上确定了证明的结构, 并且具有统一的语法形式.
3. 元数据: `remark`、`stage` 等可在证明脚本嵌入解释性文本或图表等元数据.

以上三类元素可以统称为脚本策略. 这种约束使证明脚本更适合稳定地映射为自然语言或交互式展示, 同时兼备 Lean 形式化验证能力, 下面的代码提供了一个完整示例.

```lean
theorem implicationChain
    (P Q R : Prop) (hPQ : P → Q) (hQR : Q → R) : P → R := script
  intro hP
  infer
    P => Q := hPQ hP
    => R := hQR ?_
```

### ProofScript 内置脚本策略

#### 步骤

##### Lean 原生策略

核心模块包装了下列 Lean 策略。这里只支持列出的简化语法：

| 策略 | 作用 |
| :- | :- |
| `assumption` | 使用上下文中的匹配假设闭合目标 |
| `change t` | 将目标改写为定义等价的 `t` |
| `contradiction` | 从上下文矛盾闭合目标 |
| `exfalso` | 将当前命题目标改为 `False` |
| `omega` | 求解 Presburger 算术目标 |
| `rfl` | 用自反性闭合目标 |
| `simp only [l₁ l₂ ...]` / `simp only [l₁ l₂ ...] at h₁ h₂` / `simp only [l₁ l₂ ...] at *` / `simp only [l₁ l₂ ...] at ⊢` | 只使用空白分隔的指定标识符进行化简，可作用于指定假设、全部假设或目标 |
| `symm` | 交换对称关系两侧 |
| `trivial` | 求解简单目标 |
| `rw [h₁ h₂ ...]` / `rw [← h₁ h₂ ...]`，可加 `at h₁ h₂`、`at *` 或 `at ⊢` | 使用等式重写，并随后尝试原生 `rfl` |
| `unfold d₁ d₂ ...` | 展开一个或多个空白分隔的定义 |

##### 专属脚本策略

| 策略 | 作用 | 对应原生策略 | 限制 |
| :- | :- | :- |
| `intro x₁ ... xₙ` | 依次引入证明项或普通变量 | `intro` | 至少一个标识符；目标为 `… → False` 时仍需使用 `contra` |
| `let x := value` / `let x : T := value` | 引入局部定义，并在该步骤记录类型和值 | `let` | 提供类型注解时，值必须具有该类型 |
| `provide t` | 为当前目标提供数据，或为存在目标提供见证 | `exact` / `exists` | 提供项的类型不能是命题 |
| `apply t` | 应用形如 `P → Q` 或 `P ↔ Q` 的命题，留下一个前提目标 | `apply` / `Iff.mp` / `Iff.mpr` | 最外层必须是蕴含或等价，且只能产生一个目标 |
| `funext x` | 将函数等式化为逐点等式 | `funext` | 等式两侧必须是同定义域函数 |
| `obtain_exist ⟨x, hx⟩ := h` | 解构局部存在性假设 | `cases` | `h` 必须证明存在命题 |
| `left` / `right` | 选择析取目标的左侧或右侧 | `apply Or.inl/inr` | 当前目标必须是析取命题 |
| `quot_induction q with a` | 商类型归纳 | `induction` |
| `unpack_and ⟨h₁, h₂⟩ := h` | 解构局部合取假设 | `cases` | `h` 必须证明合取命题 |
| `unpack_iff ⟨h₁, h₂⟩ := h` | 解构局部等价假设 | `cases` | `h` 必须证明等价命题 |

`apply` 接受一个最外层为蕴含或等价命题的项。它只应用最外层蕴含，因此 `P → Q → R` 只产生一个 `P` 目标，并保留剩余的蕴含结论。对于等价命题，它会根据当前目标选择对应的方向：

```lean
theorem compose (P Q R : Prop) (hPQ : P → Q) (hQR : Q → R) (hP : P) : R := script
  apply hQR
  apply hPQ
  assumption
```

#### 概略

概略策略将目标拆分为若干带有**语义化命名**的分支, 从而在宏观上确定证明的框架.
概略产生的目标分支可以使用 `| case => …` 或匿名分支 `·`，两者可以嵌套、混用。匿名分支聚焦下一个未完成目标，必须在分支内关闭该目标；录制时保留目标的完整标签（如 `left` / `right`），必要时为匿名分支分配唯一导出标签。`claim` 的第一个匿名分支证明 `proof`，之后的步骤或第二个匿名分支在包含新假设的上下文中继续证明。

当前概略和结构策略包括：

| 策略 | 作用或分支 |
| :- | :- |
| `claim h : P` | 产生后续目标和名为 `proof` 的断言证明目标 |
| `have h := t` | 行为与原生 `have` 一致；但 `t` 所使用的顶层函数类型不能包含命题类型参数 |
| `exact t` | 行为与原生 `exact` 一致；但 `t` 所使用的顶层函数类型不能包含命题类型参数 |
| `witness` | 存在性构造，产生 `data`、`proof` |
| `split_and` | 二元合取，产生 `left`、`right` |
| `split_and!` | 递归合取，产生 `goalI`、`goalII` 等 |
| `split_iff` | 等价证明，产生 `suffice`、`necess` |
| `cases_by h` | 对局部析取假设分类，产生 `left`、`right` |
| `cases_by! h` | 递归拆解局部析取，产生 `goalI`、`goalII` 等 |
| `cases_on t` | 对命题真假或数据构造子分类 |
| `contra h` | 反证，产生 `proof` |
| `induction n` | 自然数归纳 |
| `complete_induction n` | 自然数强归纳 |
| `constructor` | 应用目标归纳类型的默认构造器，并按构造器字段命名分支 |
| `constructor! c` | 显式应用指定的构造器 `c`，并按构造器字段命名分支 |

##### 存在性构造

`witness` 作用于形如 `∃ x, P x` 的存在性命题, 并将其拆分为两个分支:

- `data` : 构造符合条件的对象
- `proof` : 证明该对象满足 `P`

```lean
theorem demo_witness : ∃ n : Nat, n = 0 := script
  witness
  | data => provide 0
  | proof => trivial
```

`provide` 也可以直接构造存在命题，不必使用 `witness` 的两个分支；它不能作为一般的 `exact` 步骤使用:

```lean
theorem provide_witness : ∃ n : Nat, n = 0 := script
  provide 0
  rfl
```

##### 目标拆解 —— 合取

`split_and` 作用于形如 `P ∧ Q` 的合取命题, 并将其拆分为两个分支:

- `left` : 左分支
- `right` : 右分支

`split_and!` 会递归地拆解形如 `P₁ ∧ P₂ ∧ ... ∧ Pₙ` 的合取命题, 并将其拆分为分支 `goalI` , `goalII` 等.

```lean
variable {P Q R : Prop}
theorem demo_split_and (hP : P) (hQ : Q) : P ∧ Q := script
  split_and
  | left => assumption
  | right => assumption
theorem nestedAnd (hP : P) (hQ : Q) (hR : R) : P ∧ Q ∧ R := script
  split_and!
  | goalI => assumption
  | goalII => assumption
  | goalIII => assumption
```

##### 目标拆解 —— 等价

`split_iff` 作用于形如 `P ↔ Q` 的等价命题, 并将其拆分为两个分支:

- `suffice` : 充分性, 即 `P → Q`
- `necess` : 必要性, 即 `Q → P`

```lean
variable {P Q : Prop}
theorem demo_split_iff (hPQ : P → Q) (hQP : Q → P) : P ↔ Q := script
  split_iff
  | suffice h₁ =>
    apply hPQ
    assumption
  | necess h₂ =>
    apply hQP
    assumption
```

##### 反证法

在脚本模式中, `contra h` 可以:

1. 作用于形如 `¬ P` 的否定命题, 并产生一个分支 `proof` , 该分支中引入了 `P` 作为假设
2. 作用于其它命题, 并产生一个分支 `proof` , 该分支中引入了 `¬ P` 作为假设

在 `proof` 分支中, 目标被修改为 `False` , 即通过导出矛盾来完成证明.

```lean
theorem demo_by_contra_pos (P : Prop) (h : ¬ P → False) : P := script
  contra hnp
  | proof =>
    apply h
    assumption
theorem demo_by_contra_neg (P : Prop) : ¬ (P ∧ ¬ P) := script
  contra h
  | proof =>
    unpack_and ⟨hP, hNP⟩ := h
    apply hNP
    assumption
```

##### 数学归纳法

在脚本模式中, `induction n` 对自然数 `n` 作数学归纳, 并产生 `zero` / `succ k ih` 两个分支:

```lean
theorem demo_induction (n : Nat) : n + 0 = n := script
  induction n
  | zero => rfl
  | succ k ih => rfl
```

##### 强（完全）归纳法

`complete_induction n` 对自然数 `n` 作强归纳, 同样产生 `zero` / `succ k ih` 两个分支, 但 `succ` 分支的归纳假设 `ih : ∀ m < k + 1, P m` 覆盖所有更小的自然数:

```lean
theorem demo_complete_induction (n : Nat) : n + 0 = n := script
  complete_induction n
  | zero => rfl
  | succ k ih => rfl
```

##### 分类讨论 `cases_on`

`cases_on p` 对命题 `p` 按真假分类讨论, 产生 `true h` (`h : p`) 与 `false h` (`h : ¬p`) 两个分支:

```lean
theorem demo_cases_on (n : Nat) : n = 0 ∨ n ≠ 0 := script
  cases_on (n = 0)
  | true h =>
    left
    assumption
  | false h =>
    right
    assumption
```

##### 任意构造器

`constructor` 应用目标归纳类型的默认构造器；`constructor! c` 显式应用指定的构造器 `c`。
两者都会使用构造器字段名为产生的分支命名。对于 `∧`、`↔`、`∃` 和 `∨`，这两个策略会被
刻意拒绝；请分别使用 `split_and`、`split_iff`、`witness` 或 `left`/`right`。

```lean
inductive TwoPremises (P Q : Prop) : Prop where
  | first (left : P) (right : Q)
  | second (value : P)

example (P Q : Prop) (hP : P) (hQ : Q) : TwoPremises P Q := script
  constructor
  | left => assumption
  | right => assumption

example (P Q : Prop) (hP : P) : TwoPremises P Q := script
  constructor! TwoPremises.second
  | value => assumption
```

#### 元数据

核心模块提供以下元数据策略：

| 策略 | 作用 |
| :- | :- |
| `remark "text"` | 插入自然语言注解 |
| `stage <label>` | 嵌入由 `#stage` 定义的、带有该标签的页面组件 |
| `admit "reason"` | 使用 `sorry` 暂时闭合目标并记录原因 |
| `cite theorem` | 引用指定名称的定理，不改变当前目标 |

##### 非正式证明

使用 `admit` 策略可以使用一段自然语言作为未形式化证明, 其使用 `sorry` 来临时填补证明, 例如:

```lean
theorem draft (P : Prop) : P := script
  admit "This result has not been formalized yet."
```

如需项形式，可使用普通项宏 `admit`，例如 `:= admit "尚未形式化"`；它不是可直接执行的脚本策略名。

##### 注解

使用 `remark` 策略可以插入一段自然语言注解, 从而帮助阅读者更好地理解证明中的某个部分, 例如:

```lean
#page theorem demo_remark {P : Prop} (h_P : P) : P := script
  remark "这是一则简单的证明"
  assumption
```

##### 阶段 (stage)

`#stage` 与 `#page` 语法完全一致，包括 `(label := ..., lang := ...)`、`(title := "...")` 与 `add_i18n`。每个 `page_component`（如 `svg`、`latex`、`figure`）同时定义 `#page` 与 `#stage`。阶段不进入页面流，证明通过 `stage <label>` 按标签嵌入它，PS4HTML 在证明中以与页面相同的样式渲染。例如:

```lean
#stage (label := «square») svg (title := "正方形") r#"
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 40 40">
  <rect x="4" y="4" width="32" height="32" fill="none" stroke="black" stroke-width="2"/>
</svg>
"#

#page theorem proofWithSquare (n : Nat) : n + 0 = n := script
  stage «square»
  simp
```

`#page` 与 `#stage` 在整个库中共享同一标签空间。同一阶段可以嵌入多个证明，每种语言中只有第一次嵌入带有 `figure-<label>` 锚点。阶段必须先于使用它的证明声明；标签若属于 `#page` 组件，则不能被 `stage` 引用。

#### 连续计算 `calc`

ProofScript 将 `calc` 计算块包装为脚本策略，所以可以在脚本模式下使用.

#### 连续推导 `infer`

众所周知, `calc` 计算块可以很大程度上简化传递性关系的连续计算过程, 而连续推导 `infer` 则以类似的语法实现一般的连续推导过程简化, 例如:

```lean
theorem divisibility_chain {a b c d e : ℕ}
    (h_ab : a ∣ b) (h_bc : b ∣ c)
    (h_pos : 0 < c * d * e)
  : a ≤ c * d * e
:= script
  remark "这里我们通过整除性来证明不等式"
  infer
    (a ∣ b) => (a ∣ c)
                := dvd_trans h_ab h_bc
            => (a ∣ c * d)
                := dvd_mul_of_dvd_left ?_ d
            => (a ∣ c * d * e)
                := dvd_mul_of_dvd_left ?_ e
            => (a ≤ c * d * e)
                := Nat.le_of_dvd h_pos ?_
```

只有首步写出初始命题：`P => Q := ...`。后续步骤直接以 `=>` 开头，例如 `=> R := ...`，其前提自动取上一步的结论。Unicode 箭头 `⇒` 的用法相同。

每一步通过 `have` 添加结论。对于普通证明项，首步不能使用 `?_`，且必须使用初始命题的证明；后续每一步必须有且仅有一个 `?_`，直接替换为上一步结论的证明。

每一步也可以使用 `:= by ...`。在后续步骤中，`this` 表示上一步结论的证明，因此 `=> R := by exact hQR this` 不需要占位符。策略证明可以自行使用并解决证明空洞；首步仍须使用初始命题的证明。

结论可以选择命名，例如先写 `P => hQ : Q := hPQ hP`，再写 `=> hR : R := by exact hQR this`。这些名称可用于后续步骤；当 `infer` 作为策略使用时，也可用于其后的策略。

`infer` 可以

- 作为中间步骤使用，将所有新结论添加到上下文中（未命名时为匿名，类似 `claim`）.
- 作为终结策略闭合目标.
- 直接作为项使用（即写作 `:= infer`）；这里的 `infer` 是普通项宏，而不是无前缀的可执行脚本策略.

### Mathlib 脚本策略

`import ProofScript` 加载 Mathlib 策略包装及其展示配置；展示配置只在页面构建中登记。直接导入脚本定义可以使用：

```lean
import ProofScript.Builtin.Scripts
```

基础策略的 `ProofScript.Builtin.Script` 集中提供执行、注册、记录器与页面展示配置；公共 `ProofScript` 入口导入全部默认配置模块，其中的 Info 命令只在页面模式生效。模块职责见[统一 Info 配置](#统一-info-配置)。当前包装按字母顺序包括：

| 策略 | 支持的简化形式 |
| :- | :- |
| `script_continuity` | 默认形式 |
| `script_exact_mod_cast` | `script_exact_mod_cast proof` |
| `script_field` | 默认、`script_field [lemmas...]` |
| `script_gcongr` | 默认、pattern、`with names...` 及两者组合 |
| `script_itaotu` / `script_itauto` | 默认、`*`、命题列表及 `!` 变体 |
| `linarith` | 默认、事实列表、`only` 及 `!` 变体 |
| `script_measurability` | 默认形式 |
| `script_nlinarith` | 默认、事实列表、`only` 及 `!` 变体 |
| `script_norm_cast` | 默认及 `at` 形式 |
| `norm_num` | 默认、lemma 列表、`only` 及对应 `at` 形式 |
| `script_positivity` | 默认、事实列表 |
| `script_push_cast` | 默认、lemma 列表、`only` 及对应 `at` 形式 |
| `qify` / `rify` / `zify` | 默认、lemma 列表及对应 `at` 形式 |
| `script_ring` | `script_ring`、`script_ring!` |
| `script_ring_nf` | 默认、`!` 及对应 `at` 形式 |
| `script_tauto` | 默认形式 |
| `script_wlog` | 默认、`generalizing`、`with`、两者组合及 `script_wlog!` |

为保持参数可稳定录制，包装只使用 `ident`、`term` 等基础类别。方括号中的参数使用空白分隔：

```lean
linarith [h₁ h₂]
qify [hab] at h ⊢
norm_num only [Nat.add_zero Nat.zero_add] at *
```

支持位置参数的策略可使用 `at h`、`at h₁ h₂`、`at *`、`at ⊢` 和
`at h₁ h₂ ⊢`。配置对象、自定义 discharger、任意 tactic block 以及仅输出建议的 `?`
变体没有包装。支持的语法参见 [Mathlib 策略定义](ProofScript/Builtin/Scripts.lean)。

### 自定义脚本策略

使用 `script_macro <id>` / `script_elab <id>` 创建脚本策略。ID 必填，在定义模块内唯一，与策略起始关键字分开。用户在 `:= script` 中仍写无前缀的策略关键字，框架会自动改写到执行入口 `script_<关键字>`，录制时再改写到 `_script_<关键字>`；无前缀关键字不会成为普通 `:= by` 中可执行的策略。这些命令使用 tactic 语法，因此不需要 `: tactic` 后缀；需要提供项版本时，可使用普通 `macro` 将它包装为 `script` 证明。例如：

```lean
script_macro finishRule
"finish" proof:term => `(tactic| exact $proof:term)

script_elab introNamedRule
"intro_named" h:ident => do
  Lean.Elab.Tactic.evalTactic (← `(tactic| intro $h:ident))

macro "finish" proof:term : term => `(script
  finish $proof:term)
```

参数统一由 `RecordParameter α` 实例解释，其中 `α` 就是宏绑定的实际 Lean 类型。`RecordParameterType α` 提供对应的 elaboration 类型捕获。内置实例支持标量 `TSyntax \`term`、`TSyntax \`ident`、`TSyntax \`str`、`TSyntax \`num`；`Array`、`List`、`Option` 和 `Syntax.TSepArray` 会为两个 class 组合受支持的元素实例。录制器中的 `with_rollback do` 为 `Lean.Elab.Tactic.withRollback do` 的简写，执行失败时恢复 tactic 状态。结构化的 `location`、`rwRuleSeq`、`simpArgs`、`optConfig` 由手写 recorder 中的辅助函数捕获；配置源码写入 `config`，明确指定的位置写入 `locations`（`at *` 为 `"all"`，显式目标为 `"target"`），重写规则表达式写入 `rules`；`simpArgs` 仍按类别等信息拆为多个字段。自定义语法类别可为自己的 `TSyntax` 类型定义对应实例。`num` 输出 JSON 数字，按 `term` 解析的数值仍输出 Lean 表达式引用。

script 声明配置包括：

| 选项 | 含义 |
| --- | --- |
| `kind := strategy` | 标记有证明分支的策略；`kind := metadata` 标记元数据步骤。 |
| `continuation` | 使用目标名称指定回到父录制流程的目标，例如 ``continuation := `rest``。 |

不再提供 `params`、逐参数时机、上下文选择或字段重命名。使用手写 recorder 指定读取顺序与字段名。参数直接使用实际绑定类型的 `RecordParameter α` 实例读取。

```lean
script_macro finishRule
  "finish" proof:term => `(tactic| exact $proof:term)

script_recorder finishRule => do
  record_param "evidence" proof
  execute
```

使用 `script_recorder <id> => ...` 定义参数、目标与上下文捕获逻辑（包括已 elaboration 的 calc 结果或生成媒体等输出）。录制器直接获得原 `script_macro` 或 `script_elab` 声明中的参数绑定：

```lean
open ProofScript

script_recorder finishRule => do
  Lean.Elab.Tactic.withRollback do
    record_target "$target_before"
    record_param "evidence" proof
  execute
  record_target "$target_after"
```

ID 选择对应注册；参数绑定和策略关键字都来自原注册声明。声明 script 时自动建立 V0，记录 `$time_before` 和 `$time_after`，并执行原始策略；步骤模型单独持有 `$ruleId`。参数与目标录制需要显式声明 `script_recorder <id> => do ...`。结构化参数在手写 recorder 中捕获并逐字段写入，不生成嵌套对象。自定义参数读取器实现 `RecordParameter.record`，已有值的转换实现 `RecordValue.record`。实际写入决定可用的输出字段，不使用单独的输出字段声明或 schema。

`script_info` 的模板使用字段对象，配置读取证明所属模块及其传递导入模块的最终状态。证明后提交的本地更新也作用于本模块证明；下游覆盖作用于下游内容。`templates` 整体替换，`script_info templates <ID> +/- [...]` 可按语言增删当前可见列表，首项为语言缺失时的回退；导入后修改规则使用完整 ID，例如 `script_info MyRules.finishRule`。渲染端按完整字段名取值，例如 `${rules}`，名为 `foo.bar` 的字段则用 `${foo.bar}`；不沿点号展开对象或数组。Lean 原样保存模板字符串，包括未知字段、`${}` 和未闭合的 `${...`；仍检查模板外层结构及其与普通/策略注册的类型是否相符。占位符解释与错误处理由渲染端决定。PS4HTML 在消费实际步骤时检查缺失字段，包括模块加载时的数据校验；空或未闭合占位符作为文本显示。缺失的 optional 参数导出为字符串 `"null"`，捕获错误会中止步骤。文本和 JSON 代码均进行 HTML 转义。特定 renderer 使用最终配置；相同关键字的重载须使用不同 ID。

公共 DSL 与运行时接口由 `import ProofScript.Script.Recorder` 导出；`import ProofScript` 还包含脚本声明命令。`script_recorder foo => do ...` 自动在主目标上下文中开启一个录制对象，块内是普通 Lean `TacticM` 代码；最外层 `do` 必须恰好包含一次直接的 `execute`。前面的代码若提前返回，运行时会因未经过 V0 而报错。目标快照由显式手写记录器添加；V0 负责执行原始策略。

| 语句 | 含义 |
| --- | --- |
| `record_param "field" value` | 使用 `RecordParameter` 实例记录语法参数。 |
| `record_param "field" value (goal := name)` | 解析 `Name` 类型的目标名称，并在该目标上下文中记录参数。 |
| `record_value key value` | 使用 `RecordValue` 实例记录已有值，始终不收集引用。 |
| `record_target "field"` / `record_target "field" (goal := name)` | 记录主目标或按名称解析的指定目标。 |
| `execute` / `execute init` / `execute (label := "...")` | 调用声明时的上一版、V0 或已有标签的记录器；各版本共享同一个录制步骤。 |

例如，先捕获一个假设，写入已有元数据变量，清除假设后再尝试捕获：

```lean
open Lean ProofScript

script_macro snapshotThenClear "snapshot_then_clear" h:ident => `(tactic| clear $h:ident)
script_recorder snapshotThenClear => do
  Lean.Elab.Tactic.withRollback do
    record_target "$target_before"
    record_param "evidence_before" h
  let moduleName := toJson (← getEnv).mainModule
  record_value "module" moduleName
  execute
  Lean.Elab.Tactic.withRollback do
    record_target "$target_after"
    record_param "evidence_after" h
```

`record_param` 和 `record_value` 共用内部写入函数，但使用不同的 class：`RecordParameter` 在指定上下文中读取语法参数，`RecordValue` 转换已经 elaboration 的值。内置实例直接可用；两个 class 仍保持 API 及类型签名上的区分。共享的 `Array`、`List`、`Option` 实例会组合其元素实例。语句顺序决定读取到的 Lean 状态。真正的读取或转换失败会附带字段名报错并继续向外抛出；缺失的 `Option` 值属于正常结果，记录为字符串 `"null"`。每项记录会恢复临时 elaboration 状态，再提交值。若后续记录失败时需要回滚整个语句序列的字段，请用 `withRollback` 包住这段序列。录制只保存值，包含定理常量的表达式及嵌套容器也不收集文献引用；`dependencyCollection` 不影响这些操作。字段名直接传给录制语句；前后快照应使用不同字段名。

`script_recorder` 支持手写 `script_recorder foo (label := "...") => do ...`，标签可省略。生成器读取原始 script 注册的 `kind` 和 `continuation`，自动管理录制对象，并为 strategy 在 body 成功后准备分支。同一 ID 的标签不能重复，只能引用声明前已存在的版本（包括导入的版本）。

`record_value` 支持 `RecordedValue`、`Json`、`String`、`Bool`、`Nat`、`Int` 和 `Expr`，数组、列表、optional 会组合其元素的实例。`RecordValue.record value` 返回 `TacticM RecordedValue`，由实例决定记录哪些事实。需要目标上下文的语法参数由 `RecordParameter.record value context` 读取；`record_param_type` 使用 `RecordParameterType.record value context` 读取对应的 elaboration 类型。特殊需求由手写 `script_recorder` 选择捕获逻辑和时机。每个录制 doElem 都会隔离转换过程，在提交字段前恢复临时 elaboration 状态；失败时会报错。文献引用通过独立于录制值的路径收集。

`RecordedValue` 只表示一个 recorder 字段值，有普通 JSON、原生 `Lean.Expr` 和录制值数组三种形式，没有对象构造子。结构化输入应捕获一次，再在同一个 `withRollback` 范围内写入独立、等长的字段。`RecordedValue.expression expr` 原样保存表达式及其已有元数据，不查询上下文。默认 `Expr` 转换会实例化已赋值的表达式及 universe 元变量，再沿原结构始终将自由变量名称和命名类型描述添加为原生标量 `MData`。完整声明类型、局部定义值及应用 binder 描述不再收集。容器组合元素的转换结果；已有 `RecordedValue` 原样通过。

`recordedProofJson` 在最终证明导出时统一分配节点编号并输出节点表 `expressions`。每个 recorder 字段标记为 `{"kind":"plain|expression|array","value":...}`，只有表达式叶子进入表达式图，`plain` JSON 对象（包括形似 `$ref` 的数据）保持不透明。标量元数据导出为 `mdata.data`，唯一结构子项为 `mdata.expr`；语法值不导出，元数据包装的 `data` 可以为空。渲染配置依赖沿原生表达式结构和有效的命名类型注解解析，不展开声明；录制参数和值不写入文献引用暂存区。结构见[证明 JSON Schema](docs/schema/recording-proof.schema.json)。格式变化后须重新运行 `lake build MyLibrary:ps4html`，`ps4html make --cache` 不迁移旧数据。

手写 recorder 可以捕获一次结构化输入并逐字段写入；表达式叶子使用 `record_value` doElem：

```lean
-- 位于手写 script_recorder 的 do 块内：
let evidenceTerm ← RecordValue.record evidence.term
let evidenceLabel := evidence.label
Lean.Elab.Tactic.withRollback do
  record_value "evidence_term" evidenceTerm
  record_value "evidence_label" evidenceLabel
```

自行提供表达式和原生 `MData` 时，直接返回 `RecordedValue.expression expr`。`record_value "term" expr` 使用默认 `Expr` 实例，`record_value "term" (RecordedValue.expression expr)` 保留给定表达式。默认读取器添加 `ProofScript.userName` 和 `ProofScript.type`。命名类型描述是自由变量和绑定节点上的字符串；其中 `decl:<声明名>` 还会冻结该声明的 `decl_info` 以供命名，不增加文献引用。所有标量元数据（包括自定义键）始终导出，没有启用开关。嵌套同名键由外层优先。专用 `let` recorder 在引入定义时输出 `name`、`type`、`value`，后续变量引用不复制这些字段或生成声明悬停提示。

声明展示统一使用根 templates，基础声明（包括运算符与关系符）共用选择和渲染机制。每条模板独立配置 auto_arity：true 按显式原生参数编号，false 按全部原始参数编号。`raw` 与吸收数字是两个独立的标记。吸收数字 `n` 按模板自身的编号方式（显式或原始）吸收 `arg(0)` 到 `arg(n)`：此类模板需要 `n + 1` 个参数，`n` 不能小于模板引用的最大参数（冻结时检查），未被引用的被吸收参数直接丢弃；不写吸收数字时所需参数数为最大引用参数加一。非 raw 模板的多出参数只显示显式参数。Lean 固化每条映射、节点优先级（1–125，公式模板必须写出）、每个槽位的整数值和选择器指令；结合性由槽位数值表达，详见 `docs/Precedence-System-zh.md`。模板要求完整应用，也支持原生零参数常量。alias 只转发目标声明的非 raw 模板：模板的 `arg(k)` 指 alias 的第 k 个显式参数，因此两端的隐式参数布局不必一致；引用的显式参数数超过 alias 时该模板不可用。吸收数字同样按 alias 的显式参数计数。raw 模板从不通过 alias 转发；alias 没有可用模板时按普通应用显示。

```lean
decl_info LE.le { calc_symbol := "≤", templates := [
  { label := "\\le", content := template%:45 ${ arg:46(0) " \\le " arg:46(1) }$ } ] }
decl_info wrapper OfNat.ofNat 1
decl_info templates LE.le + [
  { label := "call", content := template%:90 ${ "\\operatorname{le}(" arg(0) "," arg(1) ")" }$ }
]
```

普通 label（包括 formula）均可无语言或带语言，查找顺序是当前语言、无语言、英语。模板列表顺序即默认顺序；读者切换过的模板记入每个常量的前移列表，保存在页面 URL 中并随站内链接携带，因此在整个站点的渲染中生效。普通根字段整体替换，extra 按键合并；独立模块对同一普通根字段写入相同值也算冲突。calc 的连接符取自 alias 最终目标的 calc_symbol，缺省取该目标 name；其渲染模式跟随该目标被选中的模板：formula 模式下按公式交给 KaTeX，text 模式下按字面文本显示。`import ProofScript` 不安装数学展示预设。别名、模板删除、括号和迁移见 [Info 命令说明](docs/Info-Commands-zh.md)。动态 `#*` 及旧嵌套字段不受支持。

策略也使用 `script_recorder foo => do ...`。证明分支标签由执行器提供，命名 continuation 来自注册信息，手写 recorder 无需读取或重复传入这些路由信息：

```lean
script_macro rememberTrue (kind := strategy, continuation := `rest)
  "remember_true" h:ident => `(tactic| script_claim $h:ident : True)

script_recorder rememberTrue => do
  record_target "$target_before"
  execute
  record_param "hypothesis" h (goal := `rest)
```

块在 body 成功后自动准备分支，body 提前 `return` 也不会跳过收尾。收尾会重新解析最终目标，并在关闭录制对象前调用 `prepareBranches`；异常时回滚整个块，不准备分支。之后由 script 执行器推进分支证明，并将其合并回父步骤。

省略目标时使用调用处的上下文。`record_param` 和 `record_target` 统一通过 `(goal := name)` 指定 `Name` 类型的目标名称，例如 ``record_param "h_after" h (goal := `rest)`` 或 ``record_target "rest_goal" (goal := `rest)``。名称先做完整匹配，再做唯一后缀匹配。目标不存在或名称有歧义都会报错。

普通录制器写入 `$target_before` 和 `$target_after`，策略录制器只写入 `$target_before`；每个表达式字段保存原生表达式及其读取函数选定的注解。手写录制器通过 `record_target` 写入目标。没有剩余目标时，目标字段值为字符串 `"completed"`；普通值写入始终不添加文献。模板字段名应与对应 recorder 实际提供的字段匹配。

内置 `cases_by` 在执行前记录 `subject`，`contra` 在执行后记录 `hypothesis`。这两个展示值使用 `record_value`，其 `h` 参数使用 `record_param`。`embed` 记录实际参数和目标快照，回放时由内部 recorder 记录证明数据；这些录制操作都不收集文献引用。

默认执行前捕获使用 `<参数名>_before` 字段名，内置模板相应使用 `change.equation_before`、`exact_proj.value_before` 和 `provide.data_before`。`let` 从新引入的局部定义读取 `value` 作为参数捕获，`name`、`type` 作为普通值写入；`calc` 和 `infer` 在各自时机捕获 `init` 及等长的 `chain_rhs` / `chain_proof`（calc 另有 `chain_relation`），并在同一个回滚范围内写入。当前字段映射见[录制值协议](docs/Recording-Value-Refactor-Protocol-zh.md)。

手写 DSL 直接由语句位置决定捕获时机。用户参数名和录制键名必须非空，且不能以 `$` 开头；其他自定义字段允许写入，展示所需字段及值结构由 PS4HTML 检查。同一步骤内后一次成功写入同名字段会覆盖前一次值；写入失败时保留此前的值。声明阶段检查无效名称。

块成功时保留 tactic 执行结果，失败时回滚 Lean 状态、录制值和文献引用。嵌套块预留固定录制位置，内层结束后外层仍可继续写入；最后一个目标关闭后也可记录纯数据。LaTeX 编译、资源文件写入等外部 IO 不随 Lean 状态回滚。自定义 `TacticM` 代码可在 `execute` 前后运行，但录制器仍须通过 `execute` 到达 V0；可复用的录制辅助函数声明 `[RecordingStep]`，使用调用方的录制作用域。

新增类别可在需要的命名空间中定义对应的 `RecordParameter (TSyntax \`categoryName)` 和 `RecordParameterType (TSyntax \`categoryName)` 实例，数组和 optional 输入会自动组合它们。

暂不支持使用像 `macro_rules` / `elab_rules` 一样的方式定义脚本策略.

### 导出证明树

使用 `#page theorem` 或 `#page lemma` 声明页面定理，再运行 `lake build MyLibrary:ps4html` 导出。两者在页面 JSON 中分别使用
`"theorem"` 和 `"lemma"` 标签。
发布后的证明数据位于 Lean 项目的 `.ProofScript/proofs/<模块路径>/`。`lake build <库名>:proofscriptExport` 可只导出数据，不渲染 HTML。
每个证明树顶层都包含 `module`、完整 Lean 源码 `code`、`statement` 和表达式表 `expressions`；模块导出还包含步骤契约绑定 `bindings`。脚本模式另有录制的步骤数组 `proof`。每项步骤有框架管理的 `$ruleId`，以及带标记的 `$time_before`、`$time_after` 字段（单调时钟纳秒整数）；策略还可包含 `$branches`，各分支的 proof 使用相同格式。显式 `script_recorder` 为普通录制器写入 `$target_before` / `$target_after`，为策略录制器写入 `$target_before`。

`:= script` 中直接使用无前缀 DSL 名称，框架会自动补全 `script_` 前缀并检查每一步，在页面构建时录制；`:= by` 接受普通 Lean
策略，但不能使用 ProofScript 的脚本策略。后者仍导出定理陈述及其表达式图，但不输出步骤数组 `proof`。文献引用收集独立于录制，参见[自动文献采集](#自动文献采集)。

原生 `term`、`by`、equation 和 `where` body 直接由 Lean elaborator 处理，完成后再执行与 script 声明相同的 ProofScript 页面后处理；其 proof resource 是 code-only，不包含录制步骤。只有显式 `:= script` 才通过 `script_page_impl` 使用内部 helper 和 recorder，公开 theorem/lemma 仍是使用声明名称的原生声明。Lean 原生错误诊断、页面元数据、证明和依赖身份均保持在公开定理名边界上。
普通模式会检查 native 与 script 声明并保留编辑器信息；页面模式额外持久化 proof resource、artifact、facts 和组件用于导出。两种模式都会检查 `cite` 指定的声明是否为命题证明，不要求预先配置 `theorem_info`。
Info 命令在普通模式仍检查字段与目标，但不记录更新；两种模式都保留编辑器语义信息。显式调用底层 recorder API 仍可录制。

定理依赖图的上半部分可以包含 `#page lemma`，每个 lemma 也有自己的依赖图；下半部分仅列出使用当前声明的 theorem，不列出 lemma。真实依赖数据仍完整保留。

仓库默认 `lake build` 构建 ProofScript 库。页面目标隔离编译相关源码并增量导出已完成模块；全部模块成功后 `:ps4html` 才启动 Python 渲染。Mathlib 等不含所需页面配置的基础依赖可复用普通缓存。


## ProofText

`#page text` 与 `#page title` 直接采用 `{...}`（或 `#{...}#`）包裹的 TeX 风格内建标记语言 ProofText DSL，无需字符串字面量。二者都可在 `#page` 之后紧跟可选的 `(label := <ident>, lang := <lang>)` 多语言元数据。

```lean
#page (label := overview, lang := en) title { ProofText\ Overview }

#page (label := «overview-text», lang := en) text #{
This\ paragraph\ contains\ \b{bold},\ \i{emphasis},\ \b{\i{bold\ emphasis}},
\d{deleted},\ \u{underlined},\ \h{highlighted},\ x\^{2},\ a\_{n},
\rm{serif},\ \sf{sans-serif},\ \tt{monospace},\ \code{inline code},
$x + y$,\ and\ \link[https://example.com]{a\ link}.

\-{First\ item}
\-{Second\ item}

\+{First\ step}
\4{Forced\ fourth\ step}
\+{Automatically\ numbered\ fifth\ step}

\"{A\ quoted\ paragraph.}
}#
```

独立代码块不属于 ProofText 语法，见下文 [代码块](#代码块)。

可在同目录旁创建 `i18n.lean` 文件，显式 `import` 页面模块并使用 `add_i18n <组件关键字> <label> [ <语言> => <右半> ]` 为任意带 `label` 的 `title`、`text`、`code`、`figure`、`latex`、`svg` 或 `computation` 组件补充多语言翻译，包括其 `#stage` 形式。右半是组件中可翻译的部分：`title` 与 `text` 使用 ProofText 翻译体 `{...}`，`code` 使用字符串，`latex` 与 `svg` 使用可选的 `(title := "...")` 加字符串，`figure` 与 `computation` 只使用可选的 `(title := "...")`。左半（如图片路径、计算函数）由页面提供，翻译不需要重复。翻译是完整的组件值，整体替换页面在该语言下的值。`proofscriptExport` 与 `ps4html` 会自动发现这些文件，并导出至 `.ProofScript/i18n/`。

### 块级结构

- 独立页面标题: `#page (label := <ident>, lang := <lang>) title {...}` 与 `#page (label := <ident>) sub ... title {...}`
- 普通段落: 段内连续空白（含单次换行）至多输出一个空格，连续两次及以上换行（空行）分段，`\ ` 输出不与相邻空白合并的显式空格，单独 `\ ` 占据空段落
- 无序列表: `\-{...}`（相邻单次换行自动合并，空行拆分为独立列表，支持递归嵌套子段落与子列表）
- 有序列表: `\+{...}`（自动编号）或 `\<num>{...}`（强制序号，如 `\4{...}`）
- 引用块: `\"{...}`（内部可递归包含多段落、列表等）

### 行内结构

| 语法 | 含义 |
| --- | --- |
| `\b{text}` | 粗体 |
| `\i{text}` | 斜体 |
| `\u{text}` | 下划线 |
| `\d{text}` | 删除线 |
| `\h{text}` | 高亮 |
| `x\^{2}` | 上标 |
| `a\_{n}` | 下标 |
| `\rm{text}` / `\sf{text}` / `\tt{text}` | 衬线体 / 非衬线体（默认） / 等宽体 |
| `\code{code}` / `\code#{code}#` | 行内代码 |
| `$x + y$` | 行内数学公式 |
| `\elab{term}` | 行内 Lean 表达式 elaboration |
| `\link[url]{text}` | 链接 |
| `\title{label}` | 标题引用 |
| `\thm{Lean.DeclarationName}` | 定理引用（跨模块使用完整限定名） |
| `\fig{label}` | 图片或 LaTeX 组件引用 |
| `\ ` / `\$` / `\\` / `\{` / `\}` | 空格与特殊字符转义 |

ProofText 源代码和解析后的语义 AST 将由 ProofScript 统一导出至页面 JSON 文件中, 以下文档供参考:

- [ProofText 中文语法](docs/ProofText-Syntax-zh.md)
- [ProofText English syntax](docs/ProofText-Syntax.md)


## 自动文献管理系统

### 文献信息注册

PS4HTML 从 Lake 项目根目录读取可选的 `ps4html-config.toml`，其中的站点信息对当前 package 的所有库统一生效；声明和脚本 Info 仍遵循各页面的 imports 视图。没有文件或标题时使用 package 名。可以运行 `ps4html config check` 检查配置；只修改 TOML 无须重新编译 Lean，重新渲染即可。完整规则见[配置契约](docs/PS4HTML-Config-Contract-zh.md)。

```toml
[site]
title = "Project Title"
authors = ["Alice", "Bob"]
description = "项目简介"
keywords = ["Lean", "logic"]
year = "2026"
base_url = "https://example.com/notes/"
license = "CC-BY-4.0"

[render]
languages = ["zh", "en"]
```



### 定理信息注册

定理元数据统一通过 `theorem_info` 配置，目标须为已经存在的普通 Lean theorem、`#page theorem` 或 `#page lemma` 声明。它可以写在定理组件之后，仍影响该模块最终导出的标题：

```lean
theorem referencedTheorem (P : Prop) (h : P) : P := h

theorem_info referencedTheorem {
  names := [{ lang := en, value := "Displayed theorem name" }],
  tags := [{ lang := en, value := "algebra" }, { lang := en, value := "foundational" }],
  customField := "custom value"
}
```

```lean
#page theorem mainResult (P : Prop) (h : P) : P := script
  assumption
theorem_info mainResult { names := [{ lang := zh, value := "主要结果" }], tags := [{ lang := en, value := "algebra" }] }
```

定理声明与元数据更新是独立命令。原生 `/-- ... -/` 文档注释仍供 Lean 和编辑器使用。`names` 按语言控制展示，`tags` 暂仅保存为元数据；定理项目归属由声明所属模块的 Lake 库决定，与 `theorem_info` 所在模块无关。未知字段进入 `extra`。所有 Info 命令都允许重复更新。定理引用和页面锚点使用 Lean 声明名。

### 自动文献采集

`record_param` 和 `record_value` 都只保存值，包含定理常量的表达式及嵌套容器也不增加文献引用；`dependencyCollection` 不影响参数和值的录制。渲染配置依赖单独解析，定理导航读取最终证明事实。

页面构建时，`#page theorem` 和 `#page lemma` 在证明完成后统一收集自动引用，`script` 与 `by` 使用同一套扫描。扫描展开生成的 helper 和 compiler auxiliary proof，保留用户声明作为依赖边界，并且只保留声明类型满足 `Meta.isProp info.type` 的常量，生成 `isDependency := true` 的引用。`def MyProp : Prop := ...` 会被排除，类型本身是命题的证明定义会被保留。`dependencyCollection false` 关闭自动引用收集。

`cite` 只接受全局定理名（也接受保存命题证明的定义），通过 `Meta.isProp info.type` 检查声明的类型，直接记录该名称，不扫描证明项中的常量。定理应用、lambda 和局部证明不能作为参数；无需预先配置 `theorem_info`。引用带有 `isDependency := false`，在 `dependencyCollection false` 下也写入动态暂存区。页面定理事务还会将其独立保存到 `DeclarationFacts.proofRefs`，清空页面暂存区不会丢失这些持久化引用。同名引用合并时自动依赖优先；事务失败时恢复此前引用和事实。

定理/引理页面组件导出 `declaration`、`projectId`、`proofRefs`、`proofDependencies`、`sorryAx` 和证明资源 `proof`，组件标签即声明类别。`proofRefs` 包含手动引用及源项目之外的引用，每项都有无损 Lean 名称 `name` 和必需的布尔字段 `isDependency`。导航字段 `proofDependencies` 仅保留自动引用中最终项目与源定理相同的名称；`dependencyCollection false` 因而也会关闭自动导航边。证明文件不再重复导出定理身份及引用事实。旧缓存须通过 `lake build MyLibrary:ps4html` 重建。

页面组件只登记实际使用的 Info 请求；导出时按所属模块及其 imports 的最终状态固化，因此后置的 Info 命令也影响先前组件。下游覆盖不会反向修改已导出的上游模块。

下面的命令局部关闭自动采集，同时保留手动引用：

```lean
theorem citedResult : True := True.intro
theorem_info citedResult { names := [{ lang := zh, value := "引用结果" }] }

set_option dependencyCollection false in
#page theorem manualReference (P : Prop) (h : P) : P := script
  cite citedResult
  exact h

#page references
```

在页面的任何位置, 使用命令 `#page references` 即可把当前暂存区中的全部文献信息作为页面组件
输出, 此操作将清空文献暂存区. 该命令不接受文件名, 也不会单独写出 references JSON.
没有配置定理元数据的引用仍会被收集，但不会出现在该展示组件中。

录制示例展示仅用于展示的定理参数和显式引用；依赖页面展示自动引用与关闭自动收集后的手动文献。这里的文献引用与 Lean 编辑器的符号引用分别处理。

## 其它页面组件

### 代码块

`#page code` 是独立于 ProofText 的代码块组件. 可选的 `["语言名"]` 前缀为左上角标签显示的语言名称, 标签使用该语言的标准打印形式 (例如 `latex` 与 `LaTeX` 均显示为 LaTeX, `lean` 显示为 L∃∀N). 首尾空行与公共缩进会被去除:

```lean
#page code ["lean"] r#"
def singleton (x : Nat) : List Nat :=
  {x}
"#
```

### Lean 表达式

`#page expr { ... }` 在当前环境中 elaboration 一个 Lean 项，并将其渲染为独立的展示公式。它不接受 `label` 与 `lang`，因为表达式没有可翻译的文本：

```lean
#page expr { fun x : Nat => x + 1 }
```

### Lean 命令块

`#page elab { ... }` 将花括号内的 Lean 命令像直接写在模块中一样进行 elaboration，并像 `#page code` 一样渲染这些命令的源码。源码不包含 `#page elab` 行本身与花括号。块内不允许出现 `#page` 与 `#stage` 命令；若其中任一命令报错，则不生成该组件。与 `#page expr` 相同，它不接受 `label` 与 `lang`：

```lean
#page elab {
  def double (n : Nat) : Nat := 2 * n
}
```

### 任意 LaTeX

`#page latex` 接收任意 LaTeX 源码并在编译期生成 SVG. 可选的 `(label := ident, lang := ...)` 紧跟 `#page`, 可选的 `(title := "...")` 紧跟关键字; 缺省 `title` 时不渲染图注. 导出的组件以 `source: { lang, code }` 保存 LaTeX 源码, 翻面视图即展示该源码:

```lean
#page (label := «commutative-diagram») latex (title := "交换图") r#"
\begin{tikzpicture}
  \draw[->] (0,0) -- (1,0);
\end{tikzpicture}
"#
```

### 任意 SVG

`#page svg` 直接接收 SVG 字符串并导出, 不调用 TeX 工具链. 它与 `#page latex` 使用相同的 `(label := ..., lang := ...)` 与 `(title := "...")` 约定, 并采用相同的媒体渲染方式:

```lean
#page (label := «square») svg (title := "正方形") r#"
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 40 40">
  <rect x="4" y="4" width="32" height="32" fill="none" stroke="black" stroke-width="2"/>
</svg>
"#
```

### 图片资源

`#page figure` 接收包含后缀的相对图片资源路径. ProofScript 只导出路径和扩展名, 不读取或复制文件:

```lean
#page (label := «architecture») figure "assets/architecture.png" (title := "架构图")
```

### 自定义页面组件

使用 `page_component` 定义页面组件命令（由 `import ProofScript` 或
`import ProofScript.Page.Component.Command` 提供）：

```lean
open Lean ProofScript

page_component "myWidget" &"myWidget" source:str => do
  when_page_build
    let value := json% { "text": $(source.getString) }
    commitPageComponent value

#page myWidget "Hello"
```

`page_component` 之后的字符串是组件的 kind，会写入导出的组件记录；其后的参数使用原生 `syntax` / `elab` 语法，包括可选参数、重复参数和 `sepBy`。
字面关键字写作 `&"name"`，例如 `&"myWidget"` 即为 `#page` 后的组件名称。组件名不会额外成为普通
Lean 标识符的保留字；相同或重叠的语法仍沿用原生 `elab` 的重载和解析规则。

每个 `page_component` 都接受紧跟 `#page` 的可选 `(label := ..., lang := ...)`，例如 `#page (label := myLabel) myWidget "Hello"`。
这部分元数据由框架解析并交给 `commitPageComponent`，由它记录 label 与语言，组件体本身不处理元数据。

`=>` 后的代码类型为 `CommandElabM Unit`，会在两种模式下执行。`when_page_build` 是组件
定义上下文专用的 `doElem` 语句，只有它的缩进块在页面模式下执行，退回外层缩进后继续普通代码。
块内开头的纯计算也会被延迟；块内局部变量不能在块外使用。例如：

```lean
page_component "myFigure" &"myFigure" path:str => do
  when_page_build
    let value := json% { path: $(path.getString) }
    commitPageComponent value
```

页面专用的校验与 JSON 构造应放进 `when_page_build`。页面模式中组件、标签和 Info 请求一起持久化，资源由模块导出器写出；任何合法命令位置都能添加组件或 Info。`pageBuild = false` 时不登记组件，重新开启不会补录此前跳过的组件。

`figure`、`latex`、`text`、`references`、`#page computation`、`#page theorem` 和 `#page lemma`
使用统一的组件登记入口，各自保留字段校验及证明/计算逻辑。自定义组件可向 `commitPageComponent` 传入分别列出 `decls` 和 `scripts` 的 `InfoRequests`；模块编译完成后才固化请求。参见[组件接口](ProofScript/Page/Core.lean)和 [Info 请求接口](ProofScript/Info/Freeze.lean)。

组件默认在 `source` 中保存其命令的原文（从关键字到命令结束），不需要保存时为 `null`。`commitPageComponent` 接受 `keepSource : Bool := true` 参数，传入 `(keepSource := false)` 即存为 `null`。内置的 `figure`、`code`、`title` 和 `latex` 组件不保存命令原文；`latex` 将 LaTeX 源码显式记录为 `value.source = { lang, code }`，翻面视图展示的即是这段源码。

需要嵌入式计算时，优先使用内置 `#page computation`：它接收可选标题、下游 renderer ID、Lean 函数声明和
renderer 专用的 JSON manifest：

```lean
def chooseOffset (large : Bool) : Nat := if large then 128 else 112

#page (label := «finite-computation») computation {
  renderer := "my-renderer/table-v1",
  function := chooseOffset,
  payload := r#"{"execution":{"backend":"table"},"results":[112,128]}"#
} (title := "有限计算")
```

输出包含声明全名、可读类型、函数实现体和结构化 Lean 表达式表。这些字段是来源信息和中间产物，
不承诺 Lean 编译器内部 IR 的浏览器 ABI；实际执行方式由版本化 renderer ID 和 manifest 共同决定。
详见 `docs/Frontend-Computation-Handoff-zh.md`。

函数来源信息使用带标量 `MData` 的原生表达式和独立的纯编码边界。默认命令及 `ComputationFunction.encode` / `ComputationComponent.encode` 输出函数自有表达式节点表。声明名称和可读类型是该 recorder 明确输出的普通字段。finalizer 保留完整 function 数据，并提供 JSON 字符串调用所需的资源。

`ComputationFunction` 分别保存声明、可读类型、函数表达式及实现，不使用 `RecordedValue` 包装；它拥有独立的表达式表及根路径。函数和组件均通过返回 `Except String Json` 的 `.encode` 校验后完整导出，不提供绕过校验的 `ToJson` 实例。证明与函数导出分别对照 `docs/schema/recording-proof.schema.json` 和 `docs/schema/recording-function.schema.json`。

计算入口必须形如 `α → β` 或 `α → Except String β`，并存在 `Lean.FromJson α` 与
`Lean.ToJson β`。命令将 `String → String` wrapper 和构建描述持久化到 `.olean`；设置与项目 Lean 版本匹配的 `PROOF_SCRIPT_LEAN_WASM_PREFIX` 后，`lake build MyLibrary:proofscriptExport` 会在模块发布前构建、封存可执行 Wasm，并将页面 execution 更新为 `ready`。`ps4html` 只渲染已完成的资源。前端实现参见 `docs/Frontend-Computation-Handoff-zh.md`。

当前计算构建流程与 renderer API 参见 `docs/Frontend-Computation-Handoff-zh.md`。

## 统一 Info 配置

各命令的全部保留字段、默认值、模板语法和完整示例见 [Info 命令使用手册](docs/Info-Commands-zh.md)。

Info 命令在普通构建和 IDE 中仍校验字段与声明目标；只有持久化更新、页面请求和组件登记受 pageBuild 控制。字段补全、跳转和悬浮在两种模式均可用。页面模式下，各命令共用强类型模型、字段解析、增量更新和导出协议：

| 命令 | 模型（`ProofScript`） | 目标 |
| --- | --- | --- |
| `theorem_info` | `DeclInfo` | 已声明的 Lean 定理名 |
| `script_info` | `ScriptInfo` | 已注册的完整脚本 ruleId，或本模块的注册 ID |
| `decl_info` | `DeclInfo` | 已声明的 Lean 常量 |

所有 Info 命令都可重复执行，只更新写出的字段；已知字段的类型错误、同命令重复字段及未知嵌套字段会报错。未知顶层字段保存到 `extra`，支持字符串、数值、布尔、null、数组和对象。

```lean
script_info «rfl» { display := true, reviewed := true }
decl_info Nat { var_name := "n" }
```

定理导出的项目身份仍由 Lake package 与 `lean_lib` 共同确定；命名空间和 `open` 不改变其归属。站点展示信息由 PS4HTML 的 TOML 文件提供。

`decl_info` 没有必填字段：`{}` 保留已有设置。所有声明共用一条配置记录，包含 kind（默认 `basic`）、多语言 `names` 和有序的多语言 `tags`。`theorem_info` 必须带字段块（可以是 `{}`），展开为附加 `kind := «theorem»` 的 `decl_info`，接受相同的字段，仅适用于原生 Lean 定理。名称按当前语言、无语言、英语、Lean 声明名回退；原生定理回退显示末尾分量，普通声明回退显示完整名称。`names` 和 `tags` 整字段替换，也支持 `decl_info names/tags <声明> +/- [...]` 增删列表；标签暂不展示。原生定理不使用声明模板。普通常量未配置时使用完整 Lean 名称，原生零参数常量可使用零参数模板。`var_name` 控制该声明类型下匿名变量的前缀。前缀为空时取声明名最后一个分量的首字母。`Nat/Int → n`、`Rat → q`、`Real → x` 等前缀由页面或用户配置模块明确设置。证明变量固定使用 `h`。可用名称始终保留；自动名称按前缀共享计数、从 1 开始，显示为 `\textcolor{gray}{n_{1}}`；未赋值元变量显示为 `\textcolor{gray}{?}`。类型描述、绑定身份和模板消费方式详见[变量系统说明](tools/ps4html/Variable-System.md)。

省略字段保留已有值；`none` 是 Option 字段的空值。`reset script_info <ID>`、`reset decl_info <名称>` 将目标的所有字段恢复默认值，并清除附加键；无默认值的必填字段恢复为未提供。decl_info 和 script_info 的 `templates` 根字段均整体替换。`extra` 按键更新。多语言 `forall` 短语由 PS4HTML 内置。

Lean 按实际导入图合并：同模块后写覆盖前写，后代覆盖祖先，独立分支的不同字段可合并；decl_info 的同一普通根字段存在独立写入时，即使值相同也在固化时报冲突；extra 和其它 Info 域保留原有合并规则，不能靠调整导入顺序选值。模块导出只固化页面请求的 Info；完整库导出还会在库级共同导入视图中固化本库全部已写入配置，未请求项的冲突或无效配置也会使库导出失败。

### 模块与查询接口

`import ProofScript` 提供脚本和页面接口，不安装数学表达式展示预设；内置脚本的 Info 只在页面构建时登记。按需导入可以使用 `ProofScript.Info.Decl.Commands`（声明与定理 Info 命令）、`ProofScript.Info.Script.Commands`（脚本 Info 命令）、`ProofScript.Script.Registry`（纯注册）、`ProofScript.Script.Command`（脚本声明）、`ProofScript.Builtin.Scripts`（基础与 Mathlib 策略的执行、注册、记录器与展示）、`ProofScript.Page.Component.Theorem`（页面定理与引理）、`ProofScript.Page.Core`（组件声明）。

模型使用 `ProofScript.DeclInfo`、`ProofScript.ScriptInfo` 等完整名称。查询不能恢复普通模式跳过的配置。使用 `#preview theorem_info <声明>`、`#preview decl_info <声明>` 或 `#preview script_info <ID>` 可查看命令位置的有效配置，且不修改记录或请求清单。站点配置使用 `ps4html config check` 校验。以下显式 API 展示当前模块的 `Nat` 配置：

```lean
open Lean Elab Command ProofScript
run_cmd do
  let env ← getEnv
  match freezeDeclInfo env env.mainModule `Nat with
  | .ok (value, _) => logInfo (toJson value).pretty
  | .error error => throwError error
```



## 页面导出

`lake build MyLibrary:proofscriptExport` 以页面模式编译，并在每个模块成功后独立固化 Info、生成 JSON、复制图片和构建可执行 Wasm；完整库目标还在所有模块完成后统一固化所有已配置声明和脚本，发布 `.ProofScript/<库名>-info.json`，有冲突或无效配置则库目标失败。页面标签重复，以及同一标签、同一语言的翻译在库内多个模块中重复，都会以警告形式写入 `labelWarnings`，不会使导出失败，但 PS4HTML 发现非空的 `labelWarnings` 时拒绝渲染该库。`lake build MyLibrary:ps4html` 等全部模块导出成功才启动 Python 渲染。已移除单模块目标 `+Project.Module:proofscriptExport` 与 `+Project.Module:ps4html`，ProofScript 不再提供单模块导出或单页预览；导出与渲染均以库为单位，使用 `lake build <库名>:proofscriptExport` 与 `lake build <库名>:ps4html`。格式变化后需重新构建导出产物。`.ProofScript/manifests/modules/` 中的完成清单记录各模块文件与 SHA-256，`manifests/targets/` 定义本次渲染范围。`info`、`pages`、`proofs`、`resources` 按 Lean 模块路径组织，纯配置模块没有模块级 Info 或页面 JSON。模块固化或资源构建失败时保留旧模块输出，其他成功模块不回滚，但本次不会启动渲染。`ps4html make --cache` 只用已完成的库目标清单重新渲染，不调用 Lean。见[导出布局说明](docs/ProofScript-Export-Layout-zh.md)。

## 环境要求

### 必需环境

已完整安装 Lean + Lake + Elan

### 可选 LaTeX 环境

如果需要使用页面组件 `#page latex` , 系统 `PATH` 中还必须存在:

```bash
latex --version
dvisvgm --version
```

## 当前限制

- `#page theorem` 和 `#page lemma` 目前不为 `mutual` block 中的声明提供页面语义；请使用独立的非 mutual 声明。mutual 页面定理不在当前支持的语法边界内。
- `script` 只允许带 `script_` 前缀的已注册策略，不支持任意 Lean tactic，也不支持 bullet `·`。
- 原生 `:= by` 使用普通 Lean tactic mode，不会隐式启用 ProofScript script tactics；需要 recorded script steps 时必须使用 `:= script`。
- 仅使用 V0 时不导出参数或目标快照；需显式声明 `script_recorder <id> => do ...` 来记录参数、目标和上下文。
- `complete_induction` 当前是自然数强归纳模板。
- 文献列表展示已注册 `theorem_info` 元数据的声明。自动引用来自完成后的证明；参数和值的录制不产生文献引用。
- ProofText 引用在 elaboration 时只检查语法，不验证引用目标一定存在；跨页面索引应由下游消费者建立。
- ProofText 是小型专用语言，不提供完整 Markdown/Typst 能力。
- LaTeX 组件要求本机 `latex`、`dvisvgm` 和相应 TeX 宏包，且编译失败会中断 Lean elaboration。
- 页面 source 路径当前通常为绝对路径。
- Lean 表达式 JSON 与 Lean 内部 AST 紧密相关，仍属于可扩展接口，跨 Lean 版本使用时应谨慎。
- 当前 universe level 的 `max`/`imax` 序列化实现存在重复键问题，不应依赖其左右操作数能够被完整区分。

## 相关文档

- [English README](README.md)
- [ProofText 中文语法](docs/ProofText-Syntax-zh.md)
- [ProofText English syntax](docs/ProofText-Syntax.md)
- [录制证明 JSON Schema](docs/schema/recording-proof.schema.json)
- [录制函数 JSON Schema](docs/schema/recording-function.schema.json)
- [模块导出布局](docs/ProofScript-Export-Layout-zh.md)
- 当前导出按模块输出固化的 Info JSON，不再生成旧版快照 Schema。

## PS4HTML 站点生成器

PS4HTML 已作为站点生成工具集成在本仓库的 [`tools/ps4html/`](tools/ps4html/) 中。它消费 ProofScript 导出的页面、证明树和资源；证明本身仍由 Lean 检查。主要功能包括：

- 按 Lean 模块生成 HTML 页面、项目入口、模块导航、跨页引用、定理依赖导航和分组文献。
- 渲染 ProofText、定理与引理、结构化证明步骤和分支、源码视图、代码高亮、图片及 LaTeX 导出的 SVG；未知规则或资源错误有可见的回退与诊断。
- 通过 Lean2TeX 将表达式转换为 TeX，并配置声明宏和变量命名；支持中英文证明文本、KaTeX 公式显示及变量联动高亮。
  - 编排 Lean 和嵌入式 Lean/Wasm 计算构建，提供浏览器 Worker 组件、本地预览服务器与 `lean2tex-report.json` 诊断报告。策略用 `script_info` 设置展示，产物清单为 proof 选择冻结配置和实际调用契约；PS4HTML 据此排版，缓存渲染不执行 Lean。例如 `script_info «renderCalc» { renderer := «calc» }` 选择计算链渲染器。

在仓库根目录执行 `python3 -m pip install -e ./tools/ps4html`（Python 3.11+），然后到 Lean 项目中运行 `lake build MyLibrary:ps4html`，使用 `ps4html serve` 预览 `.PS4HTML/build/`。`ps4html make --cache` 可直接渲染已有导出，不重新编译 Lean。计算工具链要求与现有限制详见 [PS4HTML 使用说明](tools/ps4html/README.md)。
