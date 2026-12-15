# 标题组件

`ProofScript.Page.Component.Title` 使用 `page_component` 定义独立的页面标题，`import ProofScript`
也会导入此模块。标题直接使用 `{...}`（或 `#{...}#`）ProofText 段内 DSL 语法：

```lean
#page (label := introduction, lang := zh) title { 引言 }
#page text { 正文参见 \title{details}。 }
#page (label := details) sub title { 包含 \b{粗体} 和 $x^2$ 的二级标题 }
#page sub sub title { 三级标题 }
```

`title` 前每增加一个 `sub`，层级增加一；没有 `sub` 时为一级，不限制层数。
第一至第五级使用逐渐减小的字号；第六级开始保持第五级字号，左侧显示 `层级 - 5` 个 `→`。
导出的 JSON 保留完整 `level`，深层标题的 HTML 使用 `aria-level` 保留真实层级。

元数据是可选的，紧跟 `#page`，位于 `sub` 前缀与 `title` 关键字之前，格式为 `(label := <ident>, lang := <lang>)`（两个字段均可单独省略，顺序任意）。标题没有 `title` 字段，标题文字即为花括号内的正文。
`label` 仅接收标识符（如 `label := introduction` 或 `label := «title-main»`），须满足
`[A-Za-z][A-Za-z0-9_-]*` 且在整个库范围内全局唯一；重复标签会在库级导出时记录为警告，PS4HTML 发现警告后拒绝渲染该库。`lang` 默认为 `Language.en`。
ProofText 中的 `\title{名称}` 引用该组件，支持向前引用和跨页面引用；`heading-名称` 锚点及引用 JSON 种类保持不变。
可在同目录的 `i18n.lean` 中使用 `add_i18n title <label> [ zh => {...} ; en => {...} ]` 为标题补充多语言翻译。

标题正文使用与 ProofText 相同的段内格式、字体、公式、链接和引用规则。
列表、引用块等块级语法禁止出现在标题中。

与其他页面组件相同，标题在页面构建时解析、登记并导出；普通验证跳过内容校验。
标题组件可在模块的任何合法命令位置添加；仅当 `pageBuild = true` 时记录到页面。
