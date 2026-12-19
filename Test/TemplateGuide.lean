import ProofScript.Info.Decl.Commands
import Mathlib


/-!
# 声明模版配置 `template%` 语法指南

`template%` 是 `decl_info` 的配置字面量，由配置解码器读取。配置影响
ProofScript 的展示，不改变 Lean 的定义、记号、化简和证明行为。
-/


/-!
## 1. 最小配置：一个没有参数的数学对象

`template% ${ ... }$` 的外层模式是公式；`template% { ... }` 的外层模式是文本。
下例将自然数类型显示为 ℕ，不需要任何参数选择器。

`:125` 是整个模板的节点优先级，取值范围为 1 到 125。原子式数学符号适合最高优先级 125，
它永远不会被加括号。
普通 Lean 字符串中的反斜线需要转义，所以 LaTeX 的 `\mathbb` 写成 `"\\mathbb"`。
-/

decl_info templates Nat + [{
  label := "formula", content :=
  template%:125 ${ "\\mathbb{N}" }$
}]


/-!
## 2. `arg(n)`：按显式参数编号插入表达式

编号从 0 开始，默认只数声明的显式参数，跳过隐式参数和实例参数。
例如 `Eq` 的形状为 `{α : Sort u} → α → α → Prop`：
`arg(0)` 是等号左边，`arg(1)` 是等号右边，不是类型 `α`。
如需使用隐式参数和实例参数请见第六章。

源码中片段之间的空格、换行不进入输出；需要输出的空格应写进字符串。
选择器可以重复、重排，也可以不引用某些参数，但不能引用不存在的编号。
忽略一个参数不等于忽略它在 Lean 中的数学意义，应确保展示没有歧义。

下面三种写法分别展示等式、交换左右顺序的文字描述，以及重复引用左端的描述。
每种语言下，同一个 `(label, lang)` 身份只能出现一次。
-/

decl_info templates Eq + [{
  label := "formula", content :=
  template%:45 ${ arg(0) " = " arg(1) }$
}, {
  label := "reverse", lang := zh, content :=
  template% { $ arg(1) $ "等于" $ arg(0) $ }
}, {
  label := "repeat", lang := zh, content :=
  template% { $ arg(0) $ "与" $ arg(1) $ "相等；左端是" $ arg(0) $ }
}]


/-!
## 3. 文本、公式及局部模式切换

外层文本模板中的 `$ ... $` 临时切换到公式；
外层公式模板中的 `$ ... $` 临时切换到文本。
切换结束后回到外层模式。切换片段必须非空、成对闭合，不能嵌套。

`Set.Icc a b` 表示闭区间 `{x | a ≤ x ∧ x ≤ b}`，其显式参数就是两个端点。

注意：字符串内容中不应出现美元符号，即使写成 Lean 原始字符串也一样。
不要写 `"$...$"`；应使用字符串外的 `$ ... $`。
-/

decl_info templates Set.Icc + [{
  label := "formula", content :=
  template%:120 ${ "[" arg:0(0) ", " arg:0(1) "]" }$
}, {
  label := "description", lang := zh, content :=
  template% { "从" $ arg(0) $ "到" $ arg(1) $ "的闭区间" }
}, {
  label := "description", lang := en, content :=
  template% { "the closed interval from " $ arg(0) $ " to " $ arg(1) $ }
}]


/-!
## 4. 优先级与自动括号

公式模板的 `template%` 后必须写 `:数字` 表示节点优先级，取值为 1 到 125；未写会报错。
文本模板（`template% { ... }`）没有优先级：其节点优先级固定为 100，所有槽位固定为 0；写 `template%:N { ... }` 会报错。
因此文本嵌入文本、公式嵌入文本永不加括号；文本嵌入槽位优先级大于 100 的公式时加括号。

每个参数位置都有一个槽位优先级，写作 `arg:N(i)`。括号判定只有一条规则：
子节点的节点优先级严格小于所在槽位的优先级时加括号。
未写槽位数字的 `arg(i)` 取 `节点优先级 + 1`，即同级子节点一律加括号。

结合性不需要单独声明，由槽位数值表达：
- 左结合：左槽位与节点优先级相同，右槽位加 1；
- 右结合：左槽位加 1，右槽位与节点优先级相同；
- 非结合：两侧都加 1。

这些规则体现在手写的槽位数字上。例如左结合的加法写作 `template%:65 ${ arg:65(0) " + " arg:66(1) }$`：节点优先级为 65，左槽位为 65，右槽位为 66。
-/

decl_info templates HMul.hMul + [{
  label := "formula", content :=
  template%:75 ${ arg:75(0) " \\cdot " arg:70(1) }$
}]


/-!
## 5. `arg:0(i)`：永不加括号的槽位

槽位数字 0 表示该位置永不加括号，适合分式的分子与分母、根号内部，以及已经分组的下标或指数。
旧的 `arg!` 语法已删除，统一写作 `arg:0(i)`。

例如 `(a + b) / (c + d)` 的分子和分母已由 `\frac{...}{...}` 包住，应使用 `arg:0`。
-/

decl_info templates HDiv.hDiv + [{
  label := "fraction", content :=
  template%:90 ${ r"\frac{" arg:0(0) "}{" arg:0(1) "}" }$
}]

decl_info templates HPow.hPow + [{
  label := "power", content :=
  template%:105 ${ arg:106(0) "^{" arg:0(1) "}" }$
}]

decl_info templates Real.sqrt + [{
  label := "root", content :=
  template%:92 ${ r"\sqrt{" arg:0(0) "}" }$
}]


/-!
## 6. `raw`：使用全部原始参数的编号

`raw` 改变该模板的参数编号方式：隐式、严格隐式、实例参数都占位置。

以笛卡尔积的有序对构造器 `Prod.mk` 为例：

    默认编号：arg(0) = 第一个分量，arg(1) = 第二个分量。
    raw 编号：arg(0) = α，arg(1) = β，arg(2) = 第一个分量，arg(3) = 第二个分量。

下面同一个声明的两个模板分别使用这两种编号方式。
`typed` 用下标标出所属类型。例如自然数对的类型是 `ℕ × ℕ`。
写 raw 模板前，可以用 `#check @Prod.mk` 查看参数顺序；实例参数也必须计数。

`raw` 与吸收数字是两个独立的标记，可以分别书写，也可以组合：

    template%:120 raw ${ ... }$     只切换为原始参数编号，不吸收
    template%:120 2 ${ ... }$       显式参数编号，吸收 arg(0) 到 arg(2)
    template% raw 3 ${ ... }$       原始参数编号，吸收 arg(0) 到 arg(3)

吸收数字 n 指包含在内的最后一个下标：从 arg(0) 到 arg(n) 的 n + 1 个参数都由该模板消耗，即使模板没有显示它们。
下面的 `second` 吸收全部四个原始参数（含两个类型参数），只显示第二个分量。
-/

decl_info Prod.mk { templates := [{
  label := "pair", content :=
  template%:120 ${ "(" arg:0(0) ", " arg:0(1) ")" }$
}, {
  label := "typed", content :=
  template%:120 raw ${ "(" arg:0(2) ", " arg:0(3) ")_{" arg:0(0) r"\times " arg:0(1) "}" }$
}, {
  label := "second", content :=
  template%:120 raw 3 ${ "\\operatorname{snd}(" arg:0(3) ")" }$
}] }


/-!
## 7. `binder(m, n)` 与 `body(m, n)`：展示 lambda 参数

这两个选择器用于“参数本身是一个函数表达式”的情形，从而支持在模版中添加与子表达式一致的 binder：

* `binder(m, n)` 取参数 m 的第 n 层 lambda 的绑定变量。
* `body(m, n)` 去掉前 n 层连续 lambda，取剩余正文（可能仍然是 lambda 函数）。
* `binder` 始终直接插入绑定变量，不添加括号；不存在 `binder` 语法。

例如参数为 `fun x => fun y => x + y` 时，第一层 binder 是 x，第二层是 y；
深度 1 的 body 是 `fun y => x + y`，深度 2 的 body 是 `x + y`。
绑定变量的最终显示名由渲染器处理，应使用 binder 选择器而不是硬编码 `"x"`。

模板要求的最少 lambda 层数，由该参数全部 binder/body 引用的最大深度决定。
语法接受一个层号，不等于应用时的参数一定具备这些 lambda 层；层数不足时渲染器将回退其他模版。

`body(m, n)` 同样可以指定槽位：`body:N(m, n)`。大型算子的正文通常取 70，使 `\sum a_i b_i` 不加括号，
而 `\sum (a_i + b_i)` 加括号。

### 7.1 有限求和

`Finset.sum` 的显式参数 0 是有限集合，参数 1 是求和函数。
对 `Finset.sum s (fun i => i + 1)`，可用 `binder(1, 1)` 取 i，
用 `body:70(1, 1)` 取 `i + 1`。下标已经分组，因此使用 `arg:0`。
-/

decl_info Finset.sum { templates := [{
  label := "sum", content :=
  template%:70 ${ r"\sum_{" binder(1, 1) r"\in " arg:0(0) "} " body:70(1, 1) }$
}, {
  label := "call", content :=
  template%:95 ${ r"\operatorname{sum}(" arg:0(0) ", " arg:0(1) ")" }$
}] }

/-!
### 7.2 集合描述式

`setOf (fun x => P x)` 的唯一显式参数是谓词。
模板可把 lambda 展开成 `{x | P x}`；整个集合表达式由花括号包围。
这里 `body:0(0, 1)` 对已处于集合定界符内部的谓词关闭额外括号。
-/

decl_info setOf { templates := [{
  label := "set-builder", content :=
  template%:120 ${ r"\{" binder(0, 1) r"\mid " body:0(0, 1) r"\}" }$
}] }
