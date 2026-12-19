# Info 命令使用指南

Info 命令决定 ProofScript 页面上**怎样展示**已有的定理、证明步骤和数学表达式，不改变 Lean 声明，也不改变证明是否成立。你不需要开发 ProofScript 才能使用它们：最常见的工作只是给定理起一个中文名，或给某个运算符指定页面上的写法。

本文先介绍可以直接照着使用的配置，再介绍模板、录制数据和跨模块配置等进阶内容。关于如何建立 ProofScript 项目和页面，请先看 [README 快速开始](../README-zh.md#快速开始)。

## 先从这里开始

### 选对配置位置

| 你想改变的内容 | 使用 | 写在哪里 |
| --- | --- | --- |
| 整个站点的标题、作者、渲染语言列表 | `ps4html-config.toml` | Lake 项目根目录，与 `lakefile.toml` 或 `lakefile.lean` 同级 |
| 一条定理在页面上的名称、标签 | `theorem_info` | Lean 文件中，定理声明之后 |
| 某种证明步骤的文字、颜色、仪表盘 | `script_info` | Lean 文件中，脚本规则注册之后 |
| 数学对象的名称、符号、表达式排版 | `decl_info` | Lean 文件中，声明之后；也可配置已导入的声明 |

前三种 Lean 命令配置的是**已有目标**，不会创建定理或脚本规则。`theorem_info` 是定理专用的 `decl_info` 简写；`script_info` 的目标是规则的**注册 ID**，不是证明里键入的策略名称。`import ProofScript` 提供这些命令，但不会自动安装数学表达式的展示预设。

### 一个最小例子

```lean
import ProofScript

#page theorem add_self (n : Nat) : n + n = 2 * n := by omega

theorem_info add_self {
  names := [{ lang := zh, value := "自身相加" }],
  tags := [{ lang := zh, value := "自然数" }]
}
```

`names` 决定定理标题，`tags` 保存分类标签（目前尚无标签 UI）；最后一行让加法在表达式中显示为中缀 `+`。字段间用逗号隔开；语言写 `zh`、`en`，**不加引号**。名称碰到 Lean 关键字时可用 `«...»` 转义。

在项目根目录运行 `lake build MyLibrary:ps4html`（把 `MyLibrary` 换成实际库名），再用 `ps4html serve` 本地查看页面。普通 `lake build` 和 IDE 默认只检查而不登记展示配置；它们仍可能报告字段或目标错误。修改 Lean 中的 Info 后，要重新运行 Lake 页面构建；只运行 `ps4html make --cache` 不会更新导出的配置。只修改 TOML 时则重新渲染即可。

如果只想在当前模块试验，可在配置之前写 `set_option pageBuild true`；这不会补录已经按普通模式编译的导入模块。

## 站点信息：`ps4html-config.toml`

站点标题等信息不写在 Lean 的 Info 命令中，而由 PS4HTML 在渲染时读取项目根目录的可选 TOML 文件。一个项目内的所有库共用这份配置：

```toml
[site]
title = "微积分笔记"
authors = ["Alice", "Bob"]
keywords = ["calculus", "Lean"]
description = "形式化课程笔记"
year = "2026"
license = "CC-BY-4.0"
base_url = "https://example.org/calculus/"

[render]
languages = ["zh", "en"]
```

文件及各字段均可省略；标题默认使用 Lake package 名，语言列表默认为 `["en"]`。`base_url` 是整个 `.PS4HTML/build/` 的公开部署根地址，而非某个页面的地址。可用 `ps4html config check` 在不构建 Lean 的情况下检查文件。所有字段的类型和地址规则见[站点配置契约](PS4HTML-Config-Contract-zh.md)。

## 定理名称与标签：`theorem_info`

先声明定理，再给它添加展示信息；`#page theorem` / `#page lemma` 的页面定理也同样适用：

```lean
#page theorem add_comm_example (m n : Nat) : m + n = n + m := by omega

theorem_info add_comm_example {
  names := [
    { lang := zh, value := "自然数加法交换律" },
    { lang := en, value := "Commutativity of natural-number addition" }
  ],
  tags := [{ lang := zh, value := "自然数" }, { lang := zh, value := "加法" }]
}
```

- `names`：每种内置语言最多一个名称；必须显式写出语言。`value` 不能为空。
- `tags`：同一语言可有多个甚至重复标签；语言也必须显式写出。目前只保存和导出，不在界面显示。
- 找不到当前语言的名称时，依次尝试英文名称和 Lean 名称。原生定理/引理的 Lean 回退名称只显示末尾分量。

字段块必须保留，`theorem_info add_comm_example {}` 也是合法写法。它只能用于原生 theorem，内部会设置 `kind := «theorem»`；因此不要在同一字段块再写 `kind`。它也接受下面介绍的 `decl_info` 字段，但原生定理不会使用普通声明的表达式模板。Info 不能改变定理所属模块或项目。

再次设置 `names` 或 `tags` 会替换整个列表，而不是增加一个条目。需要增删条目时使用[列表简写](#多次配置与列表增删)。

## 证明步骤：`script_info`

`script_info` 控制 ProofScript *script* 步骤的展示。配置自定义规则时，用 `script_macro` / `script_elab` 的注册 ID；修改导入模块的规则时用完整 ID。内置规则也可配置，例如 `«exact»`。下例假定 `finishDoc` 已注册，并且它的录制器确实记录了 `proof` 字段：

```lean
script_info «finishDoc» {
  templates := [
    { lang := zh, tag := "完成证明", content := "${proof}" },
    { lang := en, tag := "Finish", content := "${proof}" }
  ]
}
```

普通步骤模板的 `lang`、`tag`、`content` 都要填写；`tag` 和 `content` 可以是空字符串。同一列表不能有重复语言。`${proof}` 是从该步骤的**录制数据**中取值，不是 Lean 局部变量；如果没有录制这个字段，渲染时会报错。详情见[占位符与录制数据](#占位符与录制数据)。

| 字段 | 默认值 | 用途 |
| --- | --- | --- |
| `templates` | `[]` | 各语言的步骤文字；再次赋值会替换整个列表 |
| `renderer` | `default` | 使用模板，或指定专用渲染器 |
| `display` | `true` | 为 `false` 时隐藏整个步骤及分支 |
| `color` | 三项均为 `none` | 标签、边框、背景色 |
| `board` | `[]` | 普通步骤展开后显示的附加录制字段 |

例如给内置步骤设置颜色和中文模板：

```lean
script_info «exact» {
  templates := [{ lang := zh, tag := "直接得到", content := "由 ${value_before} 可得" }],
  color := { tag := some "#166a80", border := some "#9ac7d0" }
}
```

使用 `${value_before}` 前，应确认该规则实际记录了它。颜色也可以写为 `(标签, 边框, 背景)` 三元组，例如 `(some "#166a80", none, none)`；支持 `#RGB`、`#RGBA`、`#RRGGBB`、`#RRGGBBAA`。重新设置 `color` 会替换整个颜色对象，未写的分量回到 `none`。

内置的专用渲染器可写为 `renderer := «calc»`、`«infer»`、`«stage»`、`«remark»` 或 `«admit»`；相应规则仍须录制渲染器要求的数据。例如 `stage` 需要 `label` 字段，即被嵌入的 `#stage` 组件标签，渲染时使用该组件的页面表现。未另行配置的普通规则会使用默认的中文空正文模板；如果显式创建 `display := true` 且 `renderer := «default»` 的配置，则须提供模板。`display := false` 时可不提供模板；`admit` 的理由为空时仍显示标注。

### 占位符与录制数据

`${字段}` 仅按完整字段名读取录制器输出；例如 `${rules}` 读取重写规则表达式列表，`${foo.bar}` 只读取字面名称为 `foo.bar` 的字段，不会递归解析对象或数组。模板不能凭空创建字段，也不会读取 Lean 的局部变量。Lean 保存模板字符串；PS4HTML 在渲染实际步骤时检查非空且闭合的占位符，字段缺失会报错。编写模板前，可查看[录制 API 示例](../README-zh.md)与[内置脚本配置](../ProofScript/Builtin/Scripts.lean)。

### 步骤仪表盘：`board`

页面中点击普通步骤的标题，可以展开记录前后的目标、上下文和附加字段；再次点击或按 Enter / 空格收起。`board` 只配置下方的**附加字段**，格式为 `(页面展示名, recorder 字段名)`：

```lean
script_info snapshotRule {
  board := [("使用的证据", "evidence"), ("记录标签", "label")]
}
```

第二项是录制对象的完整字面键名，`"foo.bar"` 不表示嵌套路径。字段顺序就是展示顺序，允许重复展示名或重复引用同一字段；字段缺失显示“未记录”，录制值为字符串 `"completed"` 只在目标状态字段表示完成；其他 `plain` JSON（如 `null`）按 JSON 代码展示。`board := []` 清空并隐藏下方区域。手写录制器可用 `record_param "evidence" h`、`record_value "label" "captured"` 等记录对应值。

仪表盘左右侧的上下文分别取 `$context_before` / `$context_after`，每个字段都是与定理表述相同形状的对象：`parameters` 保存变量、类型和 `instance` 标记，`conditions` 保存命题条件。参数通过统一的 `parameter_template` 渲染；条件只显示表达式，不显示 Lean 局部变量名。目标取 `$target_before` / `$target_after`。自动录制器会在录制目标前后同步录制上下文；手写录制器仍使用 `record_context_before` 或 `record_context_after`（也可加 `(goal := `标签)`）。未记录上下文时不显示该侧上下文；空上下文是两个空数组。目标缺失显示“未记录”，目标值为 `"completed"` 才显示“✓目标已完成”。当前只有普通 script 的自动模板步骤支持仪表盘；`unknown`、`calc`、`infer`、`introducer` 等特殊步骤暂不支持，即使在相应配置上写了 `board` 也不会显示。

### 分支策略模板（进阶）

对 `split_and` 一类产生分支的策略，模板还要描述分支。**静态分支**逐一写 `cases`，每项的 `name` 必须与录制的分支名一致，`tag` 和 `title` 也必填；数组顺序就是页面顺序：

```lean
script_info «splitAnd» {
  templates := [{
    lang := zh, tag := "分别证明",
    introducer := { tag := "目标拆解", content := "证明合取的两部分" },
    cases := [
      { name := "left", tag := "第一部分", title := "左侧命题" },
      { name := "right", tag := "第二部分", title := "右侧命题" }
    ]
  }]
}
```

`introducer` 可放在策略整体或单个 case 上，且需要 `tag`、`content`。`inline := true` 只允许一个 case，并要求该 case 的 `tag`、`title` 均为空。普通步骤模板与策略模板不可混用于不相符的注册类型。

**动态分支**不预先列出 `name`，而是按录制的 `$branches` 顺序重复一个 `case`：

```lean
script_info «splitAnd!» {
  templates := [{
    lang := zh, tag := "递归拆分合取",
    case := { tag := "子目标 ${index'}", title := "" }
  }]
}
```

动态 case 的 `tag`、`title` 必填，`introducer` 可选；不写 `name` / `inline`。`${index}` 和 `${index'}` 分别从 0、1 开始计数，会展示为支持数字记法切换的数字节点，优先于同名录制字段。顶层 `tag` / `introducer` 仍只读取录制数据；静态模板没有上述序号特例。动态 case 的其他占位符读取策略步骤记录的字段，不会自动取得当前分支的 `name`。各语言可分别采用静态或动态模板；动态策略未配置时使用通用动态模板。

## 数学对象与表达式：`decl_info`

`decl_info` 配置已存在的 Lean 声明。最简单的用途是给它取页面名称或为匿名变量指定前缀：

```lean
decl_info Nat {
  names := [{ lang := zh, value := "自然数" }, { lang := en, value := "Natural numbers" }],
  var_name := "n"
}
```

如果要把声明渲染为符号，直接手写 `templates`；运算符与关系符没有专门的简写命令：

```lean
decl_info Eq { calc_symbol := "=", templates := [
  { label := "=", content := template%:45 ${ arg:46(0) " = " arg:46(1) }$ } ] }

decl_info LE.le { calc_symbol := "≤", templates := [
  { label := "\\le", content := template%:45 ${ arg:46(0) " \\le " arg:46(1) }$ } ] }

decl_info Neg.neg { templates := [
  { label := "-", content := template%:68 ${ "- " arg:69(0) }$ } ] }

decl_info HAdd.hAdd { templates := [
  { label := "+", content := template%:65 ${ arg:65(0) " + " arg:66(1) }$ } ] }

decl_info Nat.factorial { templates := [
  { label := "!", content := template%:105 ${ arg:106(0) " !" }$ } ] }
```

空格需要写在模板字面量中，例如 `" = "`。括号由节点优先级与槽位数字决定；结合性也由槽位数值表达：左结合为左槽位 `p`、右槽位 `p + 1`，右结合为左槽位 `p + 1`、右槽位 `p`，非结合两侧都是 `p + 1`（见“优先级”一节）。关系符若要参与 calc 连接，需显式设置 `calc_symbol`：它是非空连接符，未设置时按语言选名称。连接符的渲染模式跟随所选模板的 `mode`，formula 模式下按公式显示，text 模式下按纯文本显示。

### 自定义表达式模板

需要多个样式或多语言时，给 `templates` 一个列表。`label` 是读者可选择的样式名；列表顺序即默认顺序，未经选择时使用第一个可用的 label：

```lean
def interval (a b : Nat) : Nat × Nat := (a, b)

decl_info interval {
  templates := [
    { label := "pair", content := template%:100 ${ "(" arg(0) "," arg(1) ")" }$ },
    { label := "description", lang := zh,
      content := template% { "从" arg(0) "到" $ arg(1) $ "的区间" } }
  ]
}
```

`template% { ... }` 是文本模板，`template% ${ ... }$` 是公式模板；示例中的 `arg(0)`、`arg(1)` 插入第一个和第二个**显式参数**。字符串片段原样输出，字符串外的空格和换行只为排版源码。文本模板内部用 `$ ... $` 暂时切换到公式模式，公式模板内也可反向切换；切换片段必须成对且非空，不能嵌套。目前字符串片段不接受美元符号。完整内容必须使用 `template%` 专属字面量，不能使用旧式字符串模板。

每项模板都需要非空、可打印 ASCII 的 `label` 和非空 `content`；`lang` 可不写（表示语言无关），同一 `(label, lang)` 不能重复。`formula` 是普通 label，不是强制字段。`template%:70` 设置节点优先级（1 到 125；公式模板必须写出，省略会报错；文本模板不能写 `:N`，写了会报错，其优先级固定为 100）；`template%:70 raw ${ ... }$` 将编号方式改为包含隐式、严格隐式和实例参数的**所有原始参数**；`template%:70 2 ${ ... }$` 保持显式参数编号，并额外吸收 `arg(0)` 到 `arg(2)`。`raw` 与吸收数字是两个独立的标记，可以组合为 `template% raw 3 ${ ... }$`（原始参数编号，并吸收 `arg(0)` 到 `arg(3)`）。吸收数字 `n` 指包含在内的最后一个下标，共消耗 `n + 1` 个参数，要求 `n` 不小于模板引用的最大参数，未引用的吸收参数被丢弃；`n` 可以大于原生参数数量。参数模板只接受 `raw`，不接受吸收数字。模板对象中不再填写 `precedence`、`auto_arity` 或旧的 `isolated_args`。

| 片段 | 用途 |
| --- | --- |
| `arg(0)`、`arg(1)` | 插入本模板编号方式下的参数，可跳过或重复，不能越界 |
| `binder(0, 1)` | 取参数 0 的第一层 lambda 绑定变量（层号从 1 开始） |
| `body(0, 0)`、`body(0, 2)` | 取参数 0 的完整表达式，或去除前两层 lambda 后的正文（深度从 0 开始） |
| `arg:0(0)`、`body:0(0, 1)` | 槽位为 0，该位置永不加括号；`binder` 始终不添加括号 |
| `arg:N(0)`、`body:N(0, 1)` | 为该参数位置指定槽位优先级 N（0 到 125），省略时为节点优先级加一 |

`binder` / `body` 还决定模板所要求的最少连续 lambda 层数；条件不符时尝试其他模板。字符串中的 `#0`、`@0` 不代表参数。

**模板所需参数数**：由模板实际引用的最大 `arg` / `binder` / `body` 下标加一，以及吸收数字给出的 `n + 1`，二者取较大者，与常量的全部参数数无关。应用时参数数不少于所需数即可匹配；多出的参数不影响匹配，按全局应用样式（`call` 或 `juxtaposed`）拼接在模板结果之后。非 raw 模板的多出参数只拼接显式参数，隐式参数不显示。例如模板只需两个参数、应用了三个参数时，`call` 样式渲染为“模板结果 `(c)`”，`juxtaposed` 样式渲染为“模板结果 `\,c`”（模板结果本身仍按其优先级决定是否加括号）。不引用任何参数且不写吸收数字的模板所需参数数为 `0`，可匹配任何应用。

**选择顺序**：页面中每个常量有一个前移列表，记录读者最近切换过的模板序数。渲染时先按前移列表依次尝试，列表之外的 label 按声明顺序排在其后；同一 label 只出现一次。每个 label 依次试当前语言、无语言、英语，并检查对应版本的参数数与 lambda 结构。都不匹配时退回普通函数应用。前移列表通过 URL 在整个站点的页面之间携带，因此切换一次后，该常量在整个站点中都使用该模板。原生 theorem/lemma 不使用这些模板。

只有声明**完整应用**、参数数目与原生声明相符并且模板可用时，普通常量才会使用模板；缺参、多参会回退普通应用并保留全部参数。参数个数只数声明类型最外层连续绑定，不展开返回类型的别名；零参数常量可以使用零参数模板。裸函数和回退应用的头部也会按当前语言选择 `names`。

优先级决定嵌套表达式是否加括号。节点优先级取 1 到 125，与 Lean parser 无关；每个参数位置的槽位是 0 到 125 的整数。子节点优先级严格小于槽位时加括号，否则不加。结合性由槽位数值表达：左结合为左槽位 `p`、右槽位 `p + 1`，右结合为左槽位 `p + 1`、右槽位 `p`，非结合两侧都是 `p + 1`。文本模板的优先级固定为 100，槽位恒为 0；跨文本/公式同样比较优先级。详见 `docs/Precedence-System-zh.md`。

### wrapper、alias、变量和 calc

少数声明本身只是展示上的包装或别名：

```lean
decl_info wrapper OfNat.ofNat 1
decl_info wrapper Nat.cast 2

-- 假定 MyEqual 已声明
decl_info Eq { calc_symbol := "=", templates := [
  { label := "=", content := template%:45 ${ arg:46(0) " = " arg:46(1) }$ } ] }
decl_info alias MyEqual → Eq
-- 也可使用 ASCII 箭头：decl_info alias MyEqual -> Eq
```

wrapper 显示指定的原始参数（索引从 0 开始，**包含隐式参数**），要求完整应用；alias 将展示转发到已有声明，不展开 Lean 定义。alias 只转发目标声明的非 raw 模板（`auto_arity` 为 true）：模板中的 `arg(k)` 指 alias 的第 k 个显式参数，按显式参数位置对应，不要求两端的隐式参数布局一致。模板引用的显式参数数超过 alias 的显式参数数时，该模板对 alias 不可用；吸收数字同样按 alias 的显式参数计数，超出部分对应 alias 之后的多出参数。raw 模板（即使带吸收数字）从不通过 alias 转发。alias 没有可用模板时按普通应用显示。alias 可以指向尚未配置展示信息的声明，但不能指向不存在的声明或构成环。这两类声明不使用自身模板；对应活动字段 `wrapper_index`、`alias_target` 缺失或无效会报错。原生 theorem 仍按定理名称显示，不转发不活跃的 alias 配置。

`calc_symbol` 是 calc 块中的非空连接符；未设置时按语言选名称。其显示模式跟随最终目标被选中模板的 `mode`：formula 模式下按 TeX 公式渲染，text 模式下按纯文本转义显示。alias 使用最终目标的 `calc_symbol` 或名称，而不是自身的这两个字段。

`var_name` 是该类型的匿名变量前缀。`parameter_template` 可以给定理参数提供单条或多语言描述，使用同样的 `template%` 字面量语法（外层为 `{ ... }` 文本模式或 `${ ... }$` 公式模式，内部可用 `$ ... $` 切换模式，可选 `raw` 切换为包含隐式参数的全部原始参数编号）：

```lean
decl_info Nat {
  var_name := "n",
  parameter_template := template% ${ var "\\in " type }$
}

decl_info Fin {
  var_name := "k",
  parameter_template := [
    default => template% ${ var "\\in " type }$
    zh => template% { "小于 " $ arg(0) $ " 的自然数 " $ var $ }
    en => template% { "natural number " $ var $ " less than " $ arg(0) $ }
  ]
}
```

其中 `var` 指参数本身，`type` 指完整类型，`arg(N)` 按该模板的参数编号方式（默认显式参数，`raw` 时为全部原始参数）引用类型实参；不支持 `:优先级`、`arg:N(i)`、`binder` 或 `body`，普通表达式模板 `templates` 中也不能使用 `var` 和 `type`。同一列表中每种语言（及无语言的 `default`）最多配置一条，渲染时按“当前语言 → `default`（无语言）→ `en`”回退。更多变量命名规则见 [Lean2TeX 说明](../tools/ps4html/Lean2TeX/README.md)。

### 字段速查

| `decl_info` 字段 | 默认值 / 说明 |
| --- | --- |
| `names` | `[]`；每种内置语言最多一个非空名称 |
| `tags` | `[]`；允许同语言多个标签，目前不显示 UI |
| `kind` | `basic`；还可为 `wrapper`、`«alias»`、`«theorem»`（最后一种仅适用于原生 theorem） |
| `var_name` | `""`；匿名变量前缀 |
| `templates` | `[]`；完整的表达式模板列表 |
| `wrapper_index`、`alias_target` | `none`；相应 kind 的必要字段 |
| `calc_symbol` | `none`；calc 中的连接符；渲染模式跟随模板 |
| `parameter_template` | `[]`；多语言定理参数描述模板列表（也支持直接写单条 `template%`） |
| `extra` | 附加信息按键合并；未知根字段也保存于此 |

## 多次配置与列表增删

同一目标可以多次配置：**没写的字段保留旧值，写出的普通根字段整体替换**。因此再次写 `templates := [...]` 不会只追加一种语言；`names`、`tags`、`parameter_template`、`board`、`color` 同理。想在当前可见列表中增删条目，可使用简写：

```lean
decl_info names Nat + [{ lang := en, value := "Natural numbers" }]
decl_info names Nat - [en]
decl_info tags Nat + [{ lang := zh, value := "算术" }]
decl_info tags Nat - [{ lang := zh, value := "算术" }]
decl_info parameter_template Nat + [zh => template% { "自然数 " $ var $ }]
decl_info parameter_template Nat - [zh]

script_info templates «exact» + [{ lang := en, tag := "Exact", content := "${value_before}" }]
script_info templates «exact» - [en]
script_info board snapshotRule + [("附加标签", "label")]
script_info board snapshotRule - [("附加标签", "label")]

decl_info templates Eq + [
  { label := "call", content := template%:90 ${ "\\operatorname{Eq}(" arg(0) "," arg(1) ")" }$ }
]
decl_info templates Eq - [("call", none)]
```

`names -` 按语言删除；`tags -` 按 `(lang, value)` 删除一个匹配项；脚本模板按语言增删。`board +` 依次追加，`board -` 按完整二元组逐项删除最早的一处。声明模板按 `(label, lang)` 增删，新增项在列表末尾；已有身份、重复项或删除不存在的项会报错。普通模板不能用 `+` 替换已有项，须整体重写根字段。

这些增删命令读取当前**完整可见列表**，再写回完整列表，并非跨模块按条目自动合并。独立模块各自改同一个列表仍可能冲突；有导入冲突时，先在下游显式赋值完整根字段来解决。

## 预览、冲突与常见问题

在 Lean 文件中可查看当前位置可见的配置，或把目标恢复默认值：

```lean
#preview theorem_info add_self
#preview decl_info Nat
#preview script_info «exact»

reset decl_info Nat
reset script_info «exact»
```

预览会检查并展示当前配置，但不会修改记录或页面请求；完整导出使用模块的最终状态。`reset` 清空该目标的展示字段与附加键，声明的 `kind` 回到 `basic`。定理的 Info 也存于声明配置中。

Info 随 Lean 模块的 import 关系传播：同模块后写可覆盖先写；依赖关系中下游可覆盖上游；互不依赖的模块写入**同一个普通根字段**，即便值相同也会在固化时报冲突。不同字段通常可合并，`extra` 按键合并。完整库导出还可能检查未被某页面引用的配置，因此错误不一定出现在正在查看的页面。不要靠调换 import 顺序解决冲突；在共同的下游模块明确写出最终字段值。

| 现象 | 优先检查 |
| --- | --- |
| 页面上看不到新名称或模板 | 是否运行 `lake build MyLibrary:ps4html`；是否只运行了普通构建或 `ps4html make --cache`；配置是否写在声明/注册之后 |
| `${...}` 渲染报错 | 录制器是否真的输出同名完整字段；点号是字段名的一部分，不是对象路径 |
| 表达式没有采用模板 | 声明是否完整应用，参数数目、语言和 lambda 层数是否符合模板要求 |
| 添加一种语言后其他语言消失 | 是否把整个 `names` / `templates` 列表重新赋值了；需要时使用增删简写或写完整列表 |
| 导入后提示配置冲突 | 是否有两个独立模块更新同一普通根字段；在下游明确指定最终值 |
| 站点标题未变化 | 标题应写入项目根目录的 `ps4html-config.toml`，可运行 `ps4html config check` |

旧命令、旧嵌套字段与旧式字符串模板需要迁移 Lean 源码并重新运行 Lake 页面导出；仅重新渲染缓存不会转换格式。格式变化后还应清理旧 `.ProofScript` 产物。更多可运行示例见[经典数学公式](../Test/ClassicalFormula.lean)、[表达式交互](../Test/PageTheoremExpressionInteractions.lean)、[边界示例](../Test/PageTheoremExpressionBoundaries.lean)和 [Info 源码](../ProofScript/Info/)。
