# 重构方案：统一 `#stage` 与证明内 `stage` 脚本

本文记录把证明脚本 `svg` / `latex` 统一为页面组件体系的完整方案。目标是让 SVG 与 LaTeX 只有一种定义方式，即 `page_component`，并通过新的 `#stage` 命令与 `stage` 证明脚本在证明中复用。

## 1. 背景与现状

当前项目存在两套 SVG / LaTeX 实现：

- **页面组件**：`#page svg`、`#page latex`，由 `page_component` 定义，经 `commitPageComponent` 写入 `pageComponentExt`，导出到模块的 `components`，再由 PS4HTML 的 `page.py` 渲染。
- **证明脚本**：`svg`、`latex` 证明脚本，使用 `script_macro` / `script_elab (kind := metadata)` 与 `script_recorder` 把 `metadata_title`、`metadata_label`、`code`、`source_*` 录入证明 JSON。`latex` 在录制时调用 TeX 工具链编译。

两套实现在 PS4HTML 中分散在多处：

- `render_rules.py`：`SPECIAL_RENDERERS["svg"]`、`RENDERER_FIELDS["svg"]`，以及 `validate_record` 中的 svg 分支。
- `schema.py`：`BUILTIN_RECORDING_COLUMNS` 中的 `svg` / `latex` 条目，以及 `metadata` / `source` 列校验。
- `Rules/media.py`：证明专用的 `render_svg`。
- `Templates/latex.html` 与 `assets/css/media.css`：`.page-media-latex` 相关样式。

Lean 侧还有一组只为证明脚本服务的转接函数：`ScriptMetadata`、`parseScriptMetadata`、`addScriptMetadataInfo`，以及 `parseMetadataEntries` 的 `allowTitle` 参数。

此外，现有 `#page latex` 的 `source` 字段保存的是整条 `#page` 命令文本，而不是纯 LaTeX 代码。翻面查看时显示的内容因此包含包装语法。本次重构顺便修正这一点。

## 2. 目标

1. SVG / LaTeX 只通过 `page_component` 定义一次，同时生成 `#page` 与 `#stage` 两个命令。
2. `#stage` 与 `#page` 的语法、参数、`i18n` 支持完全一致，但不直接进入页面流，而是供证明嵌入。
3. 新增证明脚本 `stage <label>`，在证明中插入指定标签的页面组件。
4. 删除 `svg` / `latex` 证明脚本及其录制、渲染、校验代码。
5. PS4HTML 在证明中插入组件时复用页面组件的渲染与样式，保留 LaTeX 源码翻面。
6. 删除为旧架构服务的转接函数。

## 3. 已确定的决策

| 编号 | 议题 | 决策 |
| --- | --- | --- |
| D1 | 证明脚本名称 | `stage <label>` |
| D2 | 同一 stage 多次嵌入 | 允许。锚点 `figure-<label>` 仅在第一次出现时设置，后续出现只渲染内容 |
| D3 | 标签空间 | `#page` 与 `#stage` 共享同一标签空间，同一 label 不得重复使用 |
| D4 | LaTeX 源码翻面 | 保留，由组件中显式的源码字段驱动，样式尽量与页面组件一致 |
| D5 | 兼容性 | 允许破坏性更新，不考虑旧版本导出与旧语法的兼容 |

## 4. 语法设计

### 4.1 `#stage`

`#stage` 与 `#page` 的语法完全一致：

```lean
#stage (label := «square») svg (title := "正方形") r#"
<svg ...>
"#

#stage (label := «commutative-diagram») latex (title := "交换图") r#"
\begin{tikzcd} ... \end{tikzcd}
"#

add_i18n svg «square» [
  en => (title := "Square") r#"<svg ...>...</svg>"#
]
```

- 所有 `page_component` 定义的组件都自动获得 `#stage` 形式。
- `(label := ..., lang := ...)` 与 `(title := "...")` 的规则不变。
- `add_i18n <组件关键字>` 同时适用于 `#page` 与 `#stage`，因为两者共享标签。

### 4.2 `stage` 证明脚本

```lean
  stage «square»
```

- 参数只有一个标识符 `label`。
- 脚本展开为 `(tactic| skip)`，不改变证明状态，与原 `svg` 脚本一致。
- 展开阶段检查：`label` 必须存在于 `allStageComponents env` 中，且 `#stage` 的种类与 `stage` 的使用场景匹配。与 `add_i18n` 的检查方式一致。
- 证明中的其它上下文记录（`$target_before`、`$context_before` 等）沿用标准 `script_recorder` 机制。

## 5. Lean 侧设计

### 5.1 组件存储

新增 `stageComponentExt`：

- 与 `pageComponentExt` 并列，使用相同的 `Component` 结构。
- `page_component` 展开后，`#page` 写入 `pageComponentExt`，`#stage` 写入 `stageComponentExt`。
- 新增 `allStageComponents env`，与 `allPageComponents` 对称。

实现上，`withPageComponentScope` 与 `commitPageComponent` 需要接收放置位置参数（页面或 stage），由 `page_component` 宏生成两条命令。

### 5.2 标签唯一性

`LabelCheck.labelWarnings` 的输入改为同时包含页面组件与 stage 组件。同一库内，所有带 `label` 的组件（页面组件与 stage）共用同一标签空间。

### 5.3 导出结构

模块导出的 `pages/<模块>.json` 中：

- `components`：仅包含 `#page` 组件。
- `stages`：新增数组，包含 `#stage` 组件，结构与 `components` 元素相同（`kind`、`label`、`lang`、`source`、`value`）。

`i18n` 导出按标签聚合，每个语言的翻译为完整组件值的对象，因为页面与阶段共享标签，自然覆盖 stage。

### 5.4 源码字段显式化

SVG 与 LaTeX 组件的 `value` 统一包含：

- `title`（可选）
- `svg`：SVG 资源引用，或内联字符串（i18n 翻译时）
- `source`（可选）：`{ "lang": "latex", "code": "..." }`，仅 LaTeX 组件存在

`source` 字段不再用于保存命令原文。组件结构中的 `source` 原文字段保留，但渲染时不再把它当作 LaTeX 源码。

### 5.5 删除清单（Lean）

- `ProofScript/Builtin/Scripts/Svg.lean`：整文件删除。
- `ProofScript/Page/Component/LaTeX.lean`：删除 `script_elab`、`script_recorder`、`script_info` 及相关 `latex` 证明脚本代码，保留 `compileLatexToSvg` 与 `page_component` 定义。
- `ProofScript/Page/Core.lean`：删除 `ScriptMetadata`、`parseScriptMetadata`、`addScriptMetadataInfo`；`parseMetadataEntries` 去掉 `allowTitle` 参数，统一为一种解析。
- `ProofScript/Builtin/Scripts.lean`、`ProofScript/Builtin/i18n.lean`：删除 `svg` / `latex` 证明脚本的文档条目，补充 `stage`。

## 6. PS4HTML 侧设计

### 6.1 加载 stage

- 与 `i18n` 的加载方式一致，在 bundle 初始化时读取全库所有模块的 `stages`。
- 建立 `label → stage 组件` 索引，供证明渲染查询。
- 对于标签不存在或种类不符的情况，给出明确的诊断信息。

### 6.2 `stage` 渲染器

- 在 `render_rules.py` 中新增 `SPECIAL_RENDERERS["stage"]`，替代原 `svg` 渲染器。
- 渲染器查找 label 对应的 stage 组件，然后调用页面组件的同一套分发逻辑（`_media`）。
- 第一次出现时设置锚点 `figure-<label>`，之后的出现不设置锚点（D2）。
- `RENDERER_FIELDS["stage"]` 仅需要 `label` 字段，`validate_record` 中相应校验同步调整。

### 6.3 删除清单（PS4HTML）

- `Rules/media.py`：删除 `render_svg`；保留页面组件使用的 `render_latex` / `render_page_svg`（统一为 `_render_svg_component`）。
- `render_rules.py`：删除 `svg` 的 `SPECIAL_RENDERERS`、`RENDERER_FIELDS`、`validate_record` 分支。
- `schema.py`：删除 `BUILTIN_RECORDING_COLUMNS` 中 `svg` / `latex` 条目，以及 `metadata` / `source` 列的校验代码块。

### 6.4 样式统一（D4）

- 页面组件与证明内嵌组件使用同一份 HTML 模板（`media.html`）与同一套 CSS 类，保证样式一致。
- 证明内嵌增加一个容器类 `.proof-stage`，仅负责间距与对齐，不重复定义媒体样式。
- `Templates/latex.html` 的翻面结构并入统一模板：当组件带有 `source` 时输出翻面结构，否则不输出。
- `media.css` 中的 `.page-media-latex` 规则改为通用的媒体翻面规则，不再依赖证明场景。`code-flip.js` 中的选择器 `.page-media-latex` 同步改为统一的选择器。
- 放弃为证明内 svg/latex 专门编写的样式（删除 `render_svg` 时一并移除）。

### 6.5 翻面源码

- 翻面背面的高亮代码取自组件的 `source.code`，不再取整条命令文本（修复 1.节所述问题）。
- 复制按钮复制 `source.code`。

## 7. 文档更新

需要同步修改：

- `README.md`、`README-zh.md`：删除证明内 `svg` / `latex` 章节，新增 `#stage` 与 `stage` 的说明；更新 `#page svg`、`#page latex` 的描述（提及可用 `#stage` 嵌入证明）。
- `docs/ProofScript-Export-Layout-zh.md`：新增 `stages` 字段说明，删除证明中 `metadata_*`、`source_*` 字段。
- `tools/ps4html/README.md`：更新渲染说明。
- `ProofScript/ProofText/Doc.lean`：更新与 `#page latex` 相关的说明。
- `ProofScript/Builtin/Scripts.lean`、`ProofScript/Builtin/i18n.lean`：同步证明脚本列表。

## 8. 测试计划

新增 `Test/Stage/` 目录，覆盖：

1. `#stage svg` 与 `#stage latex` 的定义与导出，检查 `stages` 字段结构。
2. 证明中使用 `stage «label»` 嵌入，检查 PS4HTML 输出包含组件，锚点仅出现一次。
3. 同一 stage 在多个证明中嵌入，检查只有第一次出现带锚点。
4. 跨模块引用：stage 定义在模块 A，证明在模块 B 中引用。
5. `add_i18n` 对 stage 的翻译生效。
6. 错误用例（使用 `#guard_msgs` 检查报错）：
   - 未知 label；
   - label 种类不匹配；
   - 标签重复（`#page` 与 `#stage` 共用标签）。
7. LaTeX 翻面：背面高亮的是纯 LaTeX 源码，复制按钮复制的是源码。
8. 样式回归：页面组件与证明内嵌组件的 DOM 结构和类名一致。

## 9. 实施顺序

1. **Lean 组件层**：新增 `stageComponentExt`、`#stage` 生成、`allStageComponents`、`stages` 导出、`LabelCheck` 扩展。
2. **Lean 证明层**：新增 `stage` 脚本及 label 检查；删除 `svg` / `latex` 证明脚本；清理转接函数。
3. **PS4HTML**：stage 加载与索引、`stage` 渲染器、删除旧证明 svg/latex 的渲染与 schema、统一模板与样式。
4. **文档**：按第 7 节更新。
5. **测试**：按第 8 节新增测试，运行 `lake build` 相关测试库，运行 `ps4html` 渲染，并在浏览器中检查证明内嵌效果。

## 10. 风险与注意事项

- **破坏性变更**：证明内 `svg` / `latex` 语法被删除，旧的 `.ProofScript` 导出（无版本字段）必须整体重建。
- **顺序约束**：`#stage` 必须在引用它的证明之前声明，遵循 Lean 环境的先后顺序。
- **编译时机**：LaTeX 编译从录制时移至 `#stage` 命令处，错误会更早暴露。
- **跨库引用**：本方案只支持库内或 Lean 导入可见的引用，跨库需另行设计。
- **锚点唯一性**：多次嵌入时依赖"仅首次设置锚点"的规则，实现时需要在渲染器中维护已渲染标签的状态。
