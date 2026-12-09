# ProofText 语法

ProofText 是 ProofScript 内置的 TeX 风格标记语言 DSL，主要供 `#page text` 页面组件编写随 Lean 模块一同导出的语义化正文、块级结构和段内格式；同时，独立的页面标题组件 `#page title` 也复用 ProofText 的段内语法子集。

本文档描述当前 ProofText 解析器实际实现的完整语法规则。

## 1. `#page text` 顶层命令、外层定界与多语言元数据语法

`#page text` 采用 `{...}` 包裹的内建 DSL 语法，并支持可选的 `(label := <ident>, lang := <lang>)` 元数据。外层大括号两侧支持添加任意多数量相等的 `#`（如 `#{...}#`、`##{...}##`），以便在内部自由包含特殊字符或未配对的花括号：

- `#page text {...}`
- `#page text (label := <ident>, lang := <lang>) {...}`
- `#page text #{...}#`

```lean
#page text (label := IntroText, lang := zh) {
这是一段包含\ \b{重要内容}\ 和行内公式\ $x + y$\ 的文字。
}
```

- `label` 为可选标识符（如 `label := IntroText` 或 `label := «intro-text»`），名称须匹配 `[A-Za-z][A-Za-z0-9_-]*` 且在整个库范围内全局唯一；不指定 `label` 时，表示该文本块无多语言版本支持。
- `lang` 为该文本块内联编写的默认语言，缺省为 `Language.en`，可指定 100 种内建语言构造子（如 `lang := zh`、`lang := fr`）或 `lang := Language.custom "..."`。
- 页面模式下，每条成功的 `#page text` 命令都会向当前模块添加一个文本组件；关闭 `pageBuild` 时不记录组件。

## 2. 完整示例

```lean
#page text {
这一段包含\ \b{粗体}、\i{斜体}、\b{\i{粗斜体}}、\d{删除线}、\u{下划线}、
\h{高亮}、x\^{2}、a\_{n}、\rm{衬线体}、\sf{非衬线体}、\tt{等宽体}、
\code{行内代码}、\code#{a } b}#、$x + y$\ 和\ \link[https://example.com]{一个链接}。
另请参阅\ \title{overview}、\thm{Paper.Main.mainResult}、\def{Paper.Main.addOne}\ 和\ \fig{diagram}。

\-{第一项}
\-{第二项
  \+{嵌套有序子项}
}

\+{第一步}
\4{强制为第四步}
\+{自动成为第五步}

\"{一段带有\ \i{段内格式}\ 的引用文字。}

\[lean]{
theorem example : True := by
  trivial
}

\elab(expected := "Nat → Nat"){
fun x : Nat => x + 1
}
}
```

## 3. 空白字符、换行与段落规则

1. **普通空格忽略**：源码中的普通 ASCII 空格 `' '`、制表符 `'\t'`、回车 `'\r'`（在 `$...$`、`\code{...}`、`\[lang]{...}`、`\elab(...){...}`、`\link[url]` 之外）**均不产生空格输出**。
2. **显式空格 `\ `**：使用 `\` 后紧跟一个空格字符 `' '` 来输出一个空格 `" "`（其后紧邻的普通空格仍被忽略）。
3. **单次换行（换一行）**：在同一个段落内部，两行段内内容之间的单次换行 `\n` **自动转化为空一格 `" "`**，且不切换段落。容器开闭大括号 `{` 之后与 `}` 之前的首尾空白/换行不产生多余空格。
4. **连续换行（连换两行及以上）**：连续两次或更多次换行（即至少包含一个空行）将结束当前段落并开启下一段落；连续换更多行不会开启更多新段落。
5. **空段落**：若需要在两个段落之间插入一个空段落，可使用 `\ ` 单独占据一个段落（即前后均以空行分隔的 `\ `，生成 `.paragraph #[.text " "]`）。

## 4. 块级（段落元素）语法

段落元素必须位于块容器（如 `#page text {...}`、列表项或引用块）的起始处，或与前面的正文/元素**至少隔开一行（单次换行 `\n`）**。若与前文或后文处于同一行，或出现在段内命令内部，将在编译期直接报错。

### 4.1 列表与嵌套

1. **语法形式**：
   - 无序列表项：`\-{...}`（对应 `Block.unorderedList`）
   - 自动编号有序列表项：`\+{...}`（对应 `Block.orderedList`，该项 `ordinal := none`）
   - 强制序数有序列表项：`\<num>{...}`，其中 `<num>` 为十进制非负整数，如 `\1{...}`、`\4{...}`（对应 `Block.orderedList`，该项 `ordinal := some num`；若列表首项指定了 `<num>`，则 `orderedList.start` 为该数，否则为 `1`）。
2. **列表合并与空行拆分**：
   - 相邻的同类型列表项（同为无序 `\-`，或同为有序 `\+` / `\<num>`）若以**单次换行（`\n`）**分隔，则自动归并到同一个 `unorderedList` 或 `orderedList` 中。
   - 若两个列表项之间存在**空行（连换两行 `\n\n` 及以上）**，则拆分为两个独立的列表块。
   - 若相邻列表项类型不同（无序切换为有序，或反之），则开启新的列表块。
3. **递归嵌套（子段落）**：
   - `\-{...}`、`\+{...}`、`\<num>{...}` 的花括号内部递归解析为完整的 `Array Block`，因此列表项下可以包含多个子段落、嵌套的无序/有序列表、引用块、代码块及 elab 块：

```lean
#page text {
\-{父列表项第一段

  父列表项第二段
  \+{有序子项}
  \4{强制序号子项}}
\-{另一个同级列表项}
}
```

### 4.2 引用块

`\"{...}` 表示引用块（`Block.quote (content : Array Block)`）。花括号内部递归解析为完整的 `Array Block`，可包含多段落、列表、代码块、elab 块及嵌套引用块：

```lean
#page text {
\"{引用中的第一段。

  \+{引用中的有序列表项}
  \+{第二项}}
}
```

### 4.3 独立代码块

`\[lang]{...}` 或 `\[lang]#...#{...}#...#` 创建独立代码块（`Block.code (language : Option String) (source : String)`）：

- `[lang]` 内为语言名称；去除首尾空白后若为空（即 `\[]{...}` 或 `\[]#{...}#`），则 `language := none`，否则为 `some lang`。
- 大括号外侧可添加任意数量相等的 `#`：当 `#` 数量为 0 时，内部花括号按平衡匹配；当 `#` 数量 $k > 0$ 时，原样扫描至 `}` 后紧跟 $k$ 个 `#`。
- 多行代码内容会自动去除首尾空行及所有非空行的公共前导空格缩进（`stripIndent`）。

```lean
#page text {
\[lean]#{
def singleton (x : Nat) : List Nat :=
  {x}
}#
}
```

### 4.4 Elaboration 块与段内 Elab

`\elab(...){...}` 或 `\elab{...}` 用于在当前 Lean 环境中 elaboration 一个 Lean 表达式，并由 PS4HTML 的表达式渲染器渲染：

- 圆括号 `(...)` 为可选配置，支持逗号分隔的 `template := "..."` 和 `expected := "..."`。
- 花括号 `{...}` 内为 Lean 表达式（按 Lean 字符串、字符字面量、行注释 `--`、块注释 `/- ... -/` 及花括号平衡扫描）。
- **段落元素 vs 段内元素判定规则**：
  - 当通过连续换行（`\n\n`）开启新段落后（或处于块容器开头、或前一个块级元素结束后的新行开头）**立刻使用** `\elab(...){...}`，且其闭合 `}` 之后到行尾/容器末尾没有其它同行段内内容时，将其视为**段落元素**（`Block.elab`，公式模式渲染）。
  - 否则（例如：在普通段落文字之后仅换一行 `\n` 使用 `\elab{...}`、或在段内文本中间使用、或同行后面紧跟其它段内文本），将其视为**段内元素**（`Inline.elab`，行内模式渲染）。

## 5. 段内语法

### 5.1 文本样式与字体命令

ProofText 默认使用非衬线体（`sf`）。所有段内样式与字体命令均允许自由递归嵌套叠加（如 `\b{\i{...}}`），字体嵌套时内层覆盖外层：

| 语法 | 含义 | AST 节点 / 渲染结果 |
| --- | --- | --- |
| `\b{...}` | 粗体 | `Inline.strong` (`<strong>`) |
| `\i{...}` | 斜体 | `Inline.emphasis` (`<em>`) |
| `\u{...}` | 下划线 | `Inline.underline` (`<u>`) |
| `\d{...}` | 删除线 | `Inline.strike` (`<s>`) |
| `\h{...}` | 高亮 | `Inline.highlight` (`<mark>`) |
| `\^{...}` | 上标 | `Inline.superscript` (`<sup>`) |
| `\_{...}` | 下标 | `Inline.subscript` (`<sub>`) |
| `\rm{...}` | 衬线体 | `Inline.rm` (`<span class="proof-text-rm">`) |
| `\sf{...}` | 非衬线体 | `Inline.sf` (`<span class="proof-text-sf">`) |
| `\tt{...}` | 等宽体 | `Inline.tt` (`<span class="proof-text-tt">`) |

### 5.2 段内代码

`\code{...}` 或 `\code#...#{...}#...#` 创建原样段内代码（`Inline.code`）。外侧支持添加任意数量相等的 `#` 以包含未配对花括号；内部空格、反斜杠、`$` 等均原样保留。

### 5.3 行内公式

使用 `$...$` 表示行内公式（`Inline.math latex`）。在美元符号 `$...$` 内部，所有字符（包括空格、反斜杠 `\`、花括号 `{}` 等）均作为原始 LaTeX 文本原样保留，直到下一个 `$` 结束。

ProofText 不包含行间公式块；独立行间公式请使用 `#page latex` 组件。

### 5.4 Web 链接与语义引用

- **Web 链接**：`\link[url]{文本}`（`Inline.link`）。`[url]` 内为原样 URL（支持方括号平衡，不可跨行），`{文本}` 内递归解析为段内 ProofText。
- **语义引用**：
  - `\title{label}`：引用页面标题组件（`Inline.reference .heading label`，校验 `[A-Za-z][A-Za-z0-9_-]*`）
  - `\thm{name}`：引用定理（`Inline.reference .theorem name`，校验非空且由 `.` 分隔的合法标识符段）
  - `\def{name}`：引用定义或缩写定义（`Inline.reference .definition name`，校验规则同 `\thm`）
  - `\fig{label}`：引用图表或 LaTeX 组件（`Inline.reference .figure label`，校验规则同 `\title`）

### 5.5 普通字符、转义序列与独立大括号

- 除 `$`、`\`（以及用于命令/分组定界的 `{`、`}` 和空白/换行）之外的所有字符（如 `*`, `_`, `~`, `^`, `=`, `@`, `` ` ``, `[`, `]`, `-`, `+`, `>` 等）均当作普通字符直接输出。
- **转义序列**：
  - `\ `：输出单个空格 `' '`
  - `\$`：输出美元符号 `'$'`
  - `\\`：输出反斜杠 `'\\'`
  - `\{`：输出左大括号 `'{'`
  - `\}`：输出右大括号 `'}'`
  - 其它任何未知的 `\...` 命令或末尾悬空 `\` 均在编译期直接报错。
- **独立大括号**：正文中未紧跟在 `\cmd` 后的成对 `{...}` 正常平衡匹配并输出两侧的 `{` 与 `}`（内部仍按段内规则解析）。

## 6. 页面标题组件（`#page title`）

`#page title`（定义在 `ProofScript.Extensions.Title`）是与 `#page text` 并列的**独立顶层页面组件**，用于生成章节标题（HTML `<h1>`–`<h5>`）及可被 `\title{...}` 引用的锚点标签。

### 6.1 语法形式

`#page title` 同样采用 `{...}`（或 `#{...}#`）作为外层定界符，在 `title` 前每增加一个 `sub` 即提升一级标题深度，并支持可选的 `(label := <ident>, lang := <lang>)` 元数据声明：

```lean
#page title (label := introduction, lang := zh) { 引言 }
#page sub title (label := «section-details») { 包含\ \b{粗体}\ 与\ $x^2$\ 的二级标题 }
#page sub sub title { 三级标题 }
```

### 6.2 支持与不支持的 ProofText 语法

`#page title {...}` 的大括号内部直接按 **ProofText 段内（Inline）语法**解析（生成 `Array Inline`），而非块级文档：

- **支持的语法**：
  - 空白与单次换行规则：忽略普通空格、`\ ` 输出单个空格、单次换行 `\n` 自动转为空一格；
  - 全部文本样式与字体命令（`\b`、`\i`、`\u`、`\d`、`\h`、`\^`、`\_`、`\rm`、`\sf`、`\tt`）及其嵌套叠加；
  - 行内公式 `$...$` 与段内代码 `\code#* {...}#*`；
  - Web 链接 `\link[url]{...}` 与语义引用（`\title{...}`、`\thm{...}`、`\def{...}`、`\fig{...}`）；
  - 转义序列（`\ `、`\$`、`\\`、`\{`、`\}`）与独立成对 `{...}`。
- **不支持的语法**：
  - 连续换行分段（`\n\n`）：报错 `paragraph break is not allowed inside an inline element`；
  - 列表项（`\-{...}`、`\+{...}`、`\<num>{...}`）、引用块（`\"{...}`）、独立代码块（`\[lang]{...}`）：报错 `block command '\...' cannot be used as an inline element`；
  - Lean 表达式 `\elab{...}`：标题组件不关联表达式渲染表，`\elab` 仅在 `#page text` 中受支持。

有关标题层级渲染与标签校验的更多细节，参见[标题组件文档](Title-Component-zh.md)。

## 7. 多语言支持（`i18n.lean` 与 `add_i18n`）

对于带有 `label` 的 `#page text` 和 `#page title` 组件，可在所在目录旁创建 `i18n.lean` 文件，显式 `import` 同目录下的页面模块，并通过 `add_i18n text` 与 `add_i18n title` 补充多语言翻译：

```lean
import MyProject.Page

add_i18n title introduction [
  zh => { 引言 } ;
  en => { Introduction }
]

add_i18n text IntroText [
  zh => { 这是一段包含\ \b{重要内容}\ 和\ \elab{Nat.add 1 2}\ 的中文正文。 } ;
  en => { This\ is\ an\ English\ paragraph\ with\ \b{important\ content}\ and\ \elab{Nat.add 1 2}. }
]
```

- `[ ... ]` 中支持分号 `;` 分隔或换行缩进分隔。
- 语言键支持 100 种内建语言构造子（如 `zh`、`en`、`fr`、`ja` 等）以及 `Language.custom "..."`。
- `proofscriptExport` 与 `ps4html` 构建目标会自动发现目标模块同目录下的 `i18n.lean` 并导出至 `.ProofScript/i18n/`；渲染时按 `label` 自动合并多语言版本，缺失语言优先回退到英文（`en`），再回退到组件自身的默认语言。

## 8. 编译期诊断与错误定位

ProofText 解析器直接关联 `.lean` 源文件位置映射（`FileMap`），语法或 elaboration 错误会精确定位到对应的命令或表达式区间：

| 情形 | 典型诊断信息 |
| --- | --- |
| 末尾仅有反斜杠 | `dangling ProofText escape` |
| 未知反斜杠命令 | `unknown ProofText command '\...'` |
| 命令花括号未闭合 | `unclosed ProofText command '\...'` |
| 段内代码未闭合 | `unclosed inline code` |
| 行内公式未闭合 | `unclosed inline math` |
| `\link` 的 URL 未闭合 | `unclosed '\link' URL` |
| 引用标签不合法 | `invalid heading label '...'` / `invalid theorem reference '...'` 等 |
| 块命令出现在同行或段内上下文中 | `block command '\...' must be on a new line` / `block command '\...' cannot be used as an inline element` |
| 段落元素后紧跟同行内容 | `paragraph element must start on a new line` |
| 段内上下文出现空行分段 | `paragraph break is not allowed inside an inline element` |
| 代码块未闭合 | `unclosed code block` |
