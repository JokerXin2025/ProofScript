import ProofScript.Page.Component.Title
import ProofScript.Page.Component.ProofText
import ProofScript.Page.Component.Code

set_option pageBuild true


#page (label := ProofTextSyntax, lang := zh) title { ProofText 语法 }

#page (lang := zh) text ###{
ProofText 是 ProofScript 内置的 TeX 风格标记语言 DSL，主要供 \code{#page text} 页面组件编写随 Lean 模块一同导出的语义化正文、块级结构和段内格式；同时，独立的页面标题组件 \code{#page title} 也复用 ProofText 的段内语法子集。

本文档描述当前 ProofText 解析器实际实现的完整语法规则。
}###

#page (label := «sec-top-level», lang := zh) sub title { 1. \code{#page text} 顶层命令、外层定界与多语言元数据语法 }

#page (lang := zh) text ###{
\code{#page text} 采用 \code{{...}} 包裹的内建 DSL 语法，并支持可选的 \code{(label := <ident>, lang := <lang>)} 元数据。外层大括号两侧支持添加任意多数量相等的 \code{#}（如 \code{#{...}#}、\code{##{...}##}），以便在内部自由包含特殊字符或未配对的花括号：

\-{ \code{#page text {...}} }
\-{ \code{#page (label := <ident>, lang := <lang>) text {...}} }
\-{ \code{#page text #{...}#} }

}###

#page code ["lean"] r##"
#page (label := IntroText, lang := zh) text {
这是一段包含 \b{重要内容} 和行内公式 $x + y$ 的文字。
}
"##

#page (lang := zh) text ###{
\-{ \code{label} 为可选标识符（如 \code{label := IntroText} 或 \code{label := «intro-text»}），名称须匹配 \code{[A-Za-z][A-Za-z0-9_-]*} 且在整个库范围内全局唯一；不指定 \code{label} 时，表示该文本块无多语言版本支持。 }
\-{ \code{lang} 为该文本块内联编写的默认语言，缺省为 \code{Language.en}，可指定 100 种内建语言构造子（如 \code{lang := zh}、\code{lang := fr}）或 \code{lang := Language.custom "..."}。 }
\-{ 页面模式下，每条成功的 \code{#page text} 命令都会向当前模块添加一个文本组件；关闭 \code{pageBuild} 时不记录组件。 }
}###

#page (label := «sec-full-example», lang := zh) sub title { 2. 完整示例 }

#page (lang := zh) text ###{
以下示例展示 \code{#page text} 支持的段内元素与段落元素，其中包括引用块与段内 elab：
}###

#page code ["lean"] r##"
#page text {
这一段包含 \b{粗体}、\i{斜体}、\b{\i{粗斜体}}、\d{删除线}、\u{下划线}、
\h{高亮}、x\^{2}、a\_{n}、\rm{衬线体}、\sf{非衬线体}、\tt{等宽体}、
\code{行内代码}、\code#{a } b}#、$x + y$ 和 \link[https://example.com]{一个链接}。
另请参阅 \title{overview}、\thm{Paper.Main.mainResult} 和 \fig{diagram}。

\-{第一项}
\-{第二项
  \+{嵌套有序子项}
}

\+{第一步}
\4{强制为第四步}
\+{自动成为第五步}

\"{一段带有 \i{段内格式} 的引用文字。}

\elab{(fun x : Nat => x + 1 : Nat → Nat)}
}
"##

#page (lang := zh) text ###{
独立的 Lean 代码块不属于 ProofText 语法，而是使用顶层页面组件 \code{#page code} 编写（见第 4.3 节）：
}###

#page code ["lean"] r##"
theorem example : True := by
  trivial
"##

#page (label := «sec-whitespace», lang := zh) sub title { 3. 空白字符、换行与段落规则 }

#page (lang := zh) text ###{
\+{ \b{空白合并}：段内连续的空白字符（普通空格 \code{' '}、制表符 \code{'\t'}、回车 \code{'\r'}、换行 \code{\n}）在两个段内元素之间\b{至多输出一个空格}；单次换行与普通空格同样只输出一个空格。在 \code{$...$}、\code{\code{...}}、\code{\elab{...}}、\code{\link[url]} 之内，空白保持原样。 }
\+{ \b{显式空格 \code{\ }}：反斜杠后紧跟一个空格字符输出一个空格，该空格\b{不计入}上述合并计数；因此它与相邻的普通空白会各自输出空格，例如 \code{a\  b}（显式空格后紧跟一个普通空格）输出两个空格。 }
\+{ \b{单次换行（换一行）}：在同一个段落内部，两行段内内容之间的单次换行 \code{\n} 与其两侧的普通空白合并为一个空格，且不切换段落。容器开闭大括号之后与之前的首尾空白/换行不产生空格。 }
\+{ \b{连续换行（连换两行及以上）}：连续两次或更多次换行（即至少包含一个空行）将结束当前段落并开启下一段落；连续换更多行不会开启更多新段落。 }
\+{ \b{空段落}：仅含普通空白的段落不产生任何输出，若需要在两个段落之间插入一个空段落，应使用 \code{\ } 单独占据一个段落（即前后均以空行分隔的 \code{\ }，生成 \code{.paragraph #[.text " "]}）。 }
}###

#page (label := «sec-blocks», lang := zh) sub title { 4. 块级（段落元素）语法 }

#page (lang := zh) text ###{
段落元素必须位于块容器（如 \code{#page text {...}}、列表项或引用块）的起始处，或与前面的正文/元素\b{至少隔开一行（单次换行 \code{\n}）}。若与前文或后文处于同一行，或出现在段内命令内部，将在编译期直接报错。
}###

#page (label := «sec-lists», lang := zh) sub sub title { 4.1 列表与嵌套 }

#page (lang := zh) text ###{
\+{ \b{语法形式}：
  \-{ 无序列表项：\code{\-{...}}（对应 \code{Block.unorderedList}） }
  \-{ 自动编号有序列表项：\code{\+{...}}（对应 \code{Block.orderedList}，该项 \code{ordinal := none}） }
  \-{ 强制序数有序列表项：\code{\<num>{...}}，其中 \code{<num>} 为十进制非负整数，如 \code{\1{...}}、\code{\4{...}}（对应 \code{Block.orderedList}，该项 \code{ordinal := some num}；若列表首项指定了 \code{<num>}，则 \code{orderedList.start} 为该数，否则为 \code{1}）。 }
}
\+{ \b{列表合并与空行拆分}：
  \-{ 相邻的同类型列表项（同为无序 \code{\-}，或同为有序 \code{\+} / \code{\<num>}）若以\b{单次换行（\code{\n}）}分隔，则自动归并到同一个 \code{unorderedList} 或 \code{orderedList} 中。 }
  \-{ 若两个列表项之间存在\b{空行（连换两行 \code{\n\n} 及以上）}，则拆分为两个独立的列表块。 }
  \-{ 若相邻列表项类型不同（无序切换为有序，或反之），则开启新的列表块。 }
}
\+{ \b{递归嵌套（子段落）}：
  \-{ \code{\-{...}}、\code{\+{...}}、\code{\<num>{...}} 的花括号内部递归解析为完整的 \code{Array Block}，因此列表项下可以包含多个子段落、嵌套的无序/有序列表及引用块（示例见下方）： }
}
}###

#page code ["lean"] r##"
#page text {
\-{父列表项第一段

  父列表项第二段
  \+{有序子项}
  \4{强制序号子项}}
\-{另一个同级列表项}
}
"##

#page (label := «sec-quotes», lang := zh) sub sub title { 4.2 引用块 }

#page (lang := zh) text ###{
\code{\"{...}} 表示引用块（\code{Block.quote (content : Array Block)}）。花括号内部递归解析为完整的 \code{Array Block}，可包含多段落、列表及嵌套引用块（示例见下方）：
}###

#page code ["lean"] r##"
#page text {
\"{引用中的第一段。

  \+{引用中的有序列表项}
  \+{第二项}}
}
"##

#page (label := «sec-code-blocks», lang := zh) sub sub title { 4.3 独立代码块（\code{#page code}） }

#page (lang := zh) text ###{
独立代码块不属于 ProofText 语法：ProofText 已不再支持独段的 \code{\[lang]} 写法（出现时编译期报错），而是使用与 \code{#page text}、\code{#page latex} 并列的顶层页面组件 \code{#page code}：
}###

#page (lang := zh) text ###{
\-{ \b{语法}：\code{#page code ["<language>"] "..."}，其中方括号中的语言名称 \code{\["<language>"]} 可以省略；语言名称去除首尾空白后若为空，则代码框不显示语言名称。 }
\-{ \b{代码内容}：一个 Lean 字符串字面量。普通字符串中的反斜杠需要转义，原始字符串 \code{r#"..."#} 则原样保留内容，便于书写 LaTeX 等含反斜杠的代码。 }
\-{ 多行代码内容会自动去除首尾空行及所有非空行的公共前导空格缩进（\code{stripIndent}）。 }
\-{ \b{渲染}：无背景的代码框，左上角显示语言的标准打印形式（如 \code{latex}、\code{LaTeX} 统一显示为 $\LaTeX$，\code{Lean}、\code{lean} 统一显示为 L∃∀N），悬停时出现边框与复制按钮。 }
}###

#page code ["lean"] r##"
def singleton (x : Nat) : List Nat :=
  {x}
"##

#page (label := «sec-elab», lang := zh) sub sub title { 4.4 Lean 表达式：\code{#page elab} 与段内 \code{\elab} }

#page (lang := zh) text ###{
独立的 Lean 表达式使用顶层页面组件 \code{#page elab {...}}。它与 \code{#page code} 并列，在当前 Lean 环境中 elaboration 一个 Lean 项，并由 PS4HTML 渲染为独立的展示公式：
}###

#page code ["lean"] r##"
#page elab { fun x : Nat => x + 1 }
"##

#page (lang := zh) text ###{
\-{ \b{语法}：\code{#page elab {...}}，花括号内为一个 Lean 项，由 Lean 解析器读取，字符串、注释与嵌套花括号均由 Lean 处理。 }
\-{ \b{元数据}：\code{#page elab} 不接受 \code{label} 与 \code{lang}，表达式没有可翻译的文本，因此不参与 \code{i18n.lean} 的多语言支持。 }
\-{ \b{段内 \code{\elab}}：\code{\elab{...}} 可出现在段落中的任意位置，渲染为行内公式（\code{Inline.elab}），段落开头的写法同样是段内元素，与同段的其它内容组成段落。花括号内的 Lean 项按 Lean 字符串、字符字面量、行注释 \code{--}、块注释 \code{/- ... -/} 及花括号平衡扫描。 }
\-{ \b{类型标注}：\code{\elab} 不接受任何圆括号选项；需要指定目标类型时使用 Lean 类型标注 \code{(... : T)}，例如 \code{\elab{(fun x : Nat => x + 1 : Nat → Nat)}}。 }
}###

#page (label := «sec-inline», lang := zh) sub title { 5. 段内语法 }

#page (label := «sec-styles», lang := zh) sub sub title { 5.1 文本样式与字体命令 }

#page (lang := zh) text ###{
ProofText 默认使用非衬线体（\code{sf}）。所有段内样式与字体命令均允许自由递归嵌套叠加（如 \code{\b{\i{...}}}），字体嵌套时内层覆盖外层：

\-{ 语法：\code{\b{...}}
  \-{ 含义：粗体 }
  \-{ AST 节点与渲染结果：\code{Inline.strong}（\code{<strong>}） }
}
\-{ 语法：\code{\i{...}}
  \-{ 含义：斜体 }
  \-{ AST 节点与渲染结果：\code{Inline.emphasis}（\code{<em>}） }
}
\-{ 语法：\code{\u{...}}
  \-{ 含义：下划线 }
  \-{ AST 节点与渲染结果：\code{Inline.underline}（\code{<u>}） }
}
\-{ 语法：\code{\d{...}}
  \-{ 含义：删除线 }
  \-{ AST 节点与渲染结果：\code{Inline.strike}（\code{<s>}） }
}
\-{ 语法：\code{\h{...}}
  \-{ 含义：高亮 }
  \-{ AST 节点与渲染结果：\code{Inline.highlight}（\code{<mark>}） }
}
\-{ 语法：\code{\^{...}}
  \-{ 含义：上标 }
  \-{ AST 节点与渲染结果：\code{Inline.superscript}（\code{<sup>}） }
}
\-{ 语法：\code{\_{...}}
  \-{ 含义：下标 }
  \-{ AST 节点与渲染结果：\code{Inline.subscript}（\code{<sub>}） }
}
\-{ 语法：\code{\rm{...}}
  \-{ 含义：衬线体 }
  \-{ AST 节点与渲染结果：\code{Inline.rm}（\code{<span class="proof-text-rm">}） }
}
\-{ 语法：\code{\sf{...}}
  \-{ 含义：非衬线体 }
  \-{ AST 节点与渲染结果：\code{Inline.sf}（\code{<span class="proof-text-sf">}） }
}
\-{ 语法：\code{\tt{...}}
  \-{ 含义：等宽体 }
  \-{ AST 节点与渲染结果：\code{Inline.tt}（\code{<span class="proof-text-tt">}） }
}
}###

#page (label := «sec-inline-code», lang := zh) sub sub title { 5.2 段内代码 }

#page (lang := zh) text ###{
\code{\code{...}} 或 \code{\code#...#{...}#...#} 创建原样段内代码（\code{Inline.code}）。外侧支持添加任意数量相等的 \code{#} 以包含未配对花括号；内部空格、反斜杠、\code{$} 等均原样保留。
}###

#page (label := «sec-inline-math», lang := zh) sub sub title { 5.3 行内公式 }

#page (lang := zh) text ###{
使用 \code{$...$} 表示行内公式（\code{Inline.math latex}）。在美元符号 \code{$...$} 内部，所有字符（包括空格、反斜杠 \code{\}、花括号 \code{{}} 等）均作为原始 LaTeX 文本原样保留，直到下一个 \code{$} 结束。

ProofText 不包含行间公式块；独立行间公式请使用 \code{#page latex} 组件。
}###

#page (label := «sec-links-refs», lang := zh) sub sub title { 5.4 Web 链接与语义引用 }

#page (lang := zh) text ###{
\-{ \b{Web 链接}：\code{\link[url]{文本}}（\code{Inline.link}）。\code{[url]} 内为原样 URL（支持方括号平衡，不可跨行），\code{{文本}} 内递归解析为段内 ProofText。 }
\-{ \b{语义引用}：
  \-{ \code{\title{label}}：引用页面标题组件（\code{Inline.reference .heading label}，校验 \code{[A-Za-z][A-Za-z0-9_-]*}） }
  \-{ \code{\thm{name}}：引用定理（\code{Inline.reference .theorem name}，校验非空且由 \code{.} 分隔的合法标识符段） }
  \-{ \code{\fig{label}}：引用图表或 LaTeX 组件（\code{Inline.reference .figure label}，校验规则同 \code{\title}） }
}
}###

#page (label := «sec-escapes», lang := zh) sub sub title { 5.5 普通字符、转义序列与独立大括号 }

#page (lang := zh) text ###{
\-{ 除 \code{$}、\code{\}（以及用于命令/分组定界的 \code#{{}#、\code#{}}# 和空白/换行）之外的所有字符（如 \code{*}、\code{_}、\code{~}、\code{^}、\code{=}、\code{@}、\code{`}、\code{[}、\code{]}、\code{-}、\code{+}、\code{>} 等）均当作普通字符直接输出。 }
\-{ \b{转义序列}：
  \-{ \code{\ }：输出单个空格 \code{' '}，该空格不参与空白合并 }
  \-{ \code{\$}：输出美元符号 \code{'$'} }
  \-{ \code{\\}：输出反斜杠 \code{'\\'} }
  \-{ \code#{\{}#：输出左大括号 \code#{'{'}# }
  \-{ \code#{\}}#：输出右大括号 \code#{'}'}# }
  \-{ 其它任何未知的 \code{\...} 命令或末尾悬空 \code{\} 均在编译期直接报错。 }
}
\-{ \b{独立大括号}：正文中未紧跟在 \code{\cmd} 后的成对 \code{{...}} 正常平衡匹配并输出两侧的 \code#{{}#与 \code#{}}#（内部仍按段内规则解析）。 }
}###

#page (label := «sec-title-component», lang := zh) sub title { 6. 页面标题组件（\code{#page title}） }

#page (lang := zh) text ###{
\code{#page title}（定义在 \code{ProofScript.Page.Component.Title}）是与 \code{#page text} 并列的\b{独立顶层页面组件}，用于生成章节标题（HTML \code{<h1>}–\code{<h5>}）及可被 \code{\title{...}} 引用的锚点标签。
}###

#page (label := «sec-title-syntax», lang := zh) sub sub title { 6.1 语法形式 }

#page (lang := zh) text ###{
\code{#page title} 同样采用 \code{{...}}（或 \code{#{...}#}）作为外层定界符，在 \code{title} 前每增加一个 \code{sub} 即提升一级标题深度，并支持可选的 \code{(label := <ident>, lang := <lang>)} 元数据声明（示例见下方）：
}###

#page code ["lean"] r##"
#page (label := introduction, lang := zh) title { 引言 }
#page (label := «section-details») sub title { 包含 \b{粗体} 与 $x^2$ 的二级标题 }
#page sub sub title { 三级标题 }
"##

#page (label := «sec-title-subset», lang := zh) sub sub title { 6.2 支持与不支持的 ProofText 语法 }

#page (lang := zh) text ###{
\code{#page title {...}} 的大括号内部直接按 \b{ProofText 段内（Inline）语法}解析（生成 \code{Array Inline}），而非块级文档：

\-{ \b{支持的语法}：
  \-{ 空白规则：段内连续空白至多输出一个空格（单次换行同样输出一个空格）、\code{\ } 输出单个空格且不参与合并； }
  \-{ 全部文本样式与字体命令（\code{\b}、\code{\i}、\code{\u}、\code{\d}、\code{\h}、\code{\^}、\code{\_}、\code{\rm}、\code{\sf}、\code{\tt}）及其嵌套叠加； }
  \-{ 行内公式 \code{$...$} 与段内代码 \code##{\code#* {...}#*}##； }
  \-{ Web 链接 \code{\link[url]{...}} 与语义引用（\code{\title{...}}、\code{\thm{...}}、\code{\fig{...}}）； }
  \-{ 转义序列（\code{\ }、\code{\$}、\code{\\}、\code#{\{}#、\code#{\}}#）与独立成对 \code{{...}}。 }
}
\-{ \b{不支持的语法}：
  \-{ 连续换行分段（\code{\n\n}）：报错 \code{paragraph break is not allowed inside an inline element}； }
  \-{ 列表项（\code{\-{...}}、\code{\+{...}}、\code{\<num>{...}}）、引用块（\code{\"{...}}）：报错 \code{block command '\...' cannot be used as an inline element}； }
  \-{ 独立代码块 \code{\[lang]}：已不再是 ProofText 语法，报错 \code{ProofText has no code block syntax; use '#page code' instead}，请改用 \code{#page code}； }
  \-{ Lean 表达式 \code{\elab{...}}：标题组件不关联表达式渲染表，\code{\elab} 仅在 \code{#page text} 中受支持。 }
}

有关标题层级渲染与标签校验的更多细节，参见 \link[Title-Component-zh.md]{标题组件文档}。
}###

#page (label := «sec-i18n», lang := zh) sub title { 7. 多语言支持（\code{i18n.lean} 与 \code{add_i18n}） }

#page (lang := zh) text ###{
对于带有 \code{label} 的页面组件（\code{title}、\code{text}、\code{code}、\code{figure}、\code{latex}、\code{svg}、\code{computation}，以及它们的 \code{#stage} 形式），可在所在目录旁创建 \code{i18n.lean} 文件，显式 \code{import} 同目录下的页面模块，并通过 \code{add_i18n <组件关键字> <label> [ <语言> => <右半> ]} 补充多语言翻译。右半与组件中可翻译的部分相同：\code{title} 与 \code{text} 使用 ProofText 翻译体 \code{{...}}，\code{code} 使用字符串，\code{latex} 与 \code{svg} 使用可选标题加字符串，\code{figure} 与 \code{computation} 只使用可选标题 \code{(title := "...")}。组件的左半（如图片路径、计算函数）由页面提供，翻译不需要重复。翻译是完整的组件值，整体替换页面的值，而不是逐字段覆盖（示例见下方）：
}###

#page code ["lean"] r##"
import MyProject.Page

add_i18n title introduction [
  zh => { 引言 } ;
  en => { Introduction }
]

add_i18n text IntroText [
  zh => { 这是一段包含 \b{重要内容} 和 \elab{Nat.add 1 2} 的中文正文。 } ;
  en => { This is an English paragraph with \b{important content} and \elab{Nat.add 1 2}. }
]

add_i18n code ExampleCode [
  zh => "def f := 1"
]

add_i18n figure Plot [
  zh => (title := "示意图")
]

add_i18n latex Diagram [
  zh => (title := "交换图") "\\begin{tikzpicture} ... \\end{tikzpicture}"
]

add_i18n computation Table [
  zh => (title := "计算表格")
]
"##

#page (lang := zh) text ###{
\-{ \code{[ ... ]} 中支持分号 \code{;} 分隔或换行缩进分隔。 }
\-{ 语言键支持 100 种内建语言构造子（如 \code{zh}、\code{en}、\code{fr}、\code{ja} 等）以及 \code{Language.custom "..."}。 }
\-{ \code{latex} 与 \code{svg} 的翻译体是完整的源码或标记，会在编译期重新生成 SVG。\code{figure} 与 \code{computation} 的翻译只有可选标题，其余字段沿用页面，因此只有标题与页面不同。 }
\-{ 翻译语言不能与页面组件自身的语言相同，同一标签的同一语言也不能重复；违反时在 \code{add_i18n} 处立即报错。 }
\-{ \code{proofscriptExport} 与 \code{ps4html} 构建目标会自动发现目标模块同目录下的 \code{i18n.lean} 并导出至 \code{.ProofScript/i18n/<模块>.json}，每个条目以 \code{translations} 对象按语言保存 \code{source} 与 \code{value}。渲染时，某语言有对应翻译则使用它；否则若该语言是组件自身的语言，使用组件自身内容；否则回退到英文（\code{en}）翻译，英文翻译也缺失时使用组件自身内容。 }
}###

#page (label := «sec-diagnostics», lang := zh) sub title { 8. 编译期诊断与错误定位 }

#page (lang := zh) text ###{
ProofText 解析器直接关联 \code{.lean} 源文件位置映射（\code{FileMap}），语法或 elaboration 错误会精确定位到对应的命令或表达式区间：

\-{ 情形：末尾仅有反斜杠
  \-{ 典型诊断信息：\code{dangling ProofText escape} }
}
\-{ 情形：未知反斜杠命令
  \-{ 典型诊断信息：\code{unknown ProofText command '\...'} }
}
\-{ 情形：命令花括号未闭合
  \-{ 典型诊断信息：\code{unclosed ProofText command '\...'} }
}
\-{ 情形：段内代码未闭合
  \-{ 典型诊断信息：\code{unclosed inline code} }
}
\-{ 情形：行内公式未闭合
  \-{ 典型诊断信息：\code{unclosed inline math} }
}
\-{ 情形：\code{\link} 的 URL 未闭合
  \-{ 典型诊断信息：\code{unclosed '\link' URL} }
}
\-{ 情形：引用标签不合法
  \-{ 典型诊断信息：\code{invalid heading label '...'} / \code{invalid theorem reference '...'} 等 }
}
\-{ 情形：块命令出现在同行或段内上下文中
  \-{ 典型诊断信息：\code{block command '\...' must be on a new line} / \code{block command '\...' cannot be used as an inline element} }
}
\-{ 情形：段落元素后紧跟同行内容
  \-{ 典型诊断信息：\code{paragraph element must start on a new line} }
}
\-{ 情形：段内上下文出现空行分段
  \-{ 典型诊断信息：\code{paragraph break is not allowed inside an inline element} }
}
\-{ 情形：使用已移除的独段代码块语法 \code{\[lang]}
  \-{ 典型诊断信息：\code{ProofText has no code block syntax; use '#page code' instead} }
}
}###
