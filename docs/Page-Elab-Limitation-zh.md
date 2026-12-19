# `#page elab` 块内语法不可用的问题调研

本文记录 `ProofScript/Page/Component/Theorem.lean` 编译失败的原因、`#page elab` 的当前实现限制、已做的验证，以及可选的修复方案。本文只是调研记录，没有修改任何源码。

## 1. 现象

执行 `lake build ProofScript.Page.Component.Theorem` 报两条错误：

```
error: ProofScript/Page/Component/Theorem.lean:198:39: unknown tactic
error: ProofScript/Page/Component/Theorem.lean:368:0: unexpected token '}'; expected command
```

- 第一条：第 198 行的 `` `(tactic| _record_theorem_statement) `` 无法解析。这个 tactic 语法是第 134 行用 `elab "_record_theorem_statement" : tactic` 定义的。
- 第二条：第 368 行的 `}` 是连带错误。第 13 行的 `#page elab {` 在第 198 行解析失败后提前结束，所以末尾的 `}` 变成了多余的 token。

`ProofScript.lean` 导入了 `Theorem`，因此整库构建也会失败。

## 2. 根本原因

`#page elab` 的实现位于 `ProofScript/Page/Component/Basic.lean` 第 48–63 行：

```lean
elab "#page" &"elab" "{" commands:command* "}" : command => do
  ...
  for command in commands do
    elabCommand command.raw
  ...
```

语法声明 `commands:command*` 要求 Lean 先把整个花括号内容解析成一组命令，然后才逐条 elaborate。因此：

- 块内用 `elab`、`syntax`、`macro` 等定义的语法，在解析同一个块里的后续命令时尚不存在。
- 解析失败时整个 `command*` 结束，之后的 `}` 会报 `unexpected token`。

这是 `#page elab` 的结构性限制，不是 `Theorem.lean` 写法本身的问题。

## 3. 受影响的代码

`Theorem.lean` 把整个文件实现包在 `#page elab { ... }` 中（第 13 行至第 368 行），其中有多处"先定义语法，后在同一块内使用"：

| 定义（块内） | 使用（块内） | 说明 |
| --- | --- | --- |
| 第 134 行 `elab "_record_theorem_statement" : tactic` | 第 198、211 行 `` `(tactic| _record_theorem_statement) `` | 当前报错的位置 |
| 第 276 行 `elab "script_page_impl "` | 第 356 行 `` `(command| script_page_impl ...) `` | 预计会在修完第一个错误后报错 |
| 第 282 行 `elab "native_page_prepare "` | 第 343 行 `` `(command| native_page_prepare ...) `` | 同上 |
| 第 289 行 `elab "native_page_postprocess "` | 第 346 行 `` `(command| native_page_postprocess ...) `` | 同上 |
| 第 299 行 `elab "scriptProof% "` | 第 360 行 `` `(term| scriptProof% ...) `` | 同上 |

"预计"部分是根据同样的解析机制推断的，尚未逐条验证。

其它使用 `#page elab` 包裹整文件的文件（`Expr.lean`、`SVG.lean`、`LaTeX.lean`、`Figure.lean`、`Info/Decl/Builtin.lean` 两处、`Test/PageComponent/ProofText.lean`）目前可以正常编译。`Expr.lean` 与 `SVG.lean` 已单独验证通过。它们的块内没有"定义后使用"的语法，因此不受影响。

## 4. 相关的上下文

- 工作区处于未提交的重构状态：`Theorem.lean`、`Basic.lean` 为未跟踪的新文件，`ProofScript/Page/Component/Declaration.lean` 等旧文件已删除。
- `Theorem.lean` 第 364–368 行的注释说明，原生定理通过宏展开来保留语言服务器的声明快照和 goals-accomplished 标记。这一设计依赖"顶层命令逐条被 Lean 前端处理"，与把整段实现包进单个命令的做法有冲突。
- `Theorem.lean` 第 40 行的 `private initialize nativePageBeforeExt` 在同一文件内被使用。这种 `initialize` 在同一模块编译期间通常不会执行，可能存在额外问题，尚未验证。

## 5. 原型验证

为验证"在单个命令内逐条解析、逐条 elaborate"的可行性，在临时目录 `…/T/opencode/proto/Blk.lean` 中写了一个最小原型，使用 Lean v4.32.0 编译。

核心思路：

```lean
elab_rules : command
  | `(#blk $s:str) => do
    let ctx := Parser.mkInputContext s.getString "<blk>"
    let mut mps : Parser.ModuleParserState := {}
    let mut msgs : MessageLog := {}
    repeat
      let scope ← getScope
      let pmctx : Parser.ParserModuleContext :=
        { env := ← getEnv, options := scope.opts, currNamespace := scope.currNamespace,
          openDecls := scope.openDecls }
      let (cmd, mps', msgs') := Parser.parseCommand ctx pmctx mps msgs
      mps := mps'
      msgs := msgs'
      if cmd.isOfKind ``Parser.Command.eoi then break
      elabCommand cmd
```

验证结果：

- 块内 `syntax "zzz" : term` 与 `macro_rules` 定义后，同一块内的 `(zzz : Nat) = 2` 可以正常通过。
- 块内的 `def foo := 3` 可以被块外的 `#eval foo` 使用，输出 `3`。
- 块内故意写错的命令能正确报错。

限制：

- 原型中报错位置是相对于字符串内部的，不是文件中的绝对位置。真正实现需要使用完整源码并把起始位置设为块内第一条命令的位置。这一点尚未验证。
- 原型只用字符串参数，没有验证原始文本扫描器的边界行为。
- `Lean.Parser.getParserModuleContext` 在该 Lean 版本中不存在，需要按上面的方式手动构造 `ParserModuleContext`。

## 6. 调研中遇到的工具问题

- 直接运行 `lean` 时，elan 会尝试下载其它版本的工具链（如 v4.37.1）并超时。应使用项目指定的工具链绝对路径：`/Users/zhoukexin/.elan/toolchains/leanprover--lean4---v4.32.0/bin/lean`。
- `lake env lean` 的效果与直接调用 `lean` 相同，同样可能触发下载。

## 7. 可选方案

### 方案 A：重构 `Theorem.lean`，不改宏

把"定义语法"和"使用语法"拆到不同的 `#page elab` 块中（每块只包含已定义语法的使用方），或者去掉整文件包裹，保留普通 Lean 代码。

- 优点：不改动共享的 `#page elab` 实现，风险最低，改动仅限 `Theorem.lean`。
- 缺点：`Theorem.lean` 的源码不再（或只以多块形式）被渲染为代码块；限制仍然存在，需要靠文档约定来避免。

### 方案 B：修改 `#page elab` 为逐条解析执行

用原始文本扫描器替代 `commands:command*`，并在 elaborator 中用上面的循环逐条解析、逐条 elaborate。

- 优点：块内定义的语法可以被后续命令使用，语义更直观。
- 缺点：
  1. **语言服务器行为改变。** 块内命令不再各自拥有快照，悬停、目标显示与增量重新 elaboration 的行为会改变。`Theorem.lean` 依赖的宏展开快照机制可能受影响。
  2. **依赖 Lean 内部 API。** `Parser.parseCommand`、`ModuleParserState`、`ParserModuleContext` 不是稳定公开接口，Lean 升级时需要重新适配。
  3. **需要自定义词法边界。** 原始文本扫描器必须与 Lean 的词法规则一致，包括 `x'` 这类标识符、`«»` 名字、`r#"..."#` 原始字符串与嵌套块注释。偏差会导致块边界错误，且可能静默出错。
  4. **错误位置与错误恢复需要重新设计**，并验证绝对位置。
  5. **维护成本高。** 项目中会多出一套手写的"类 Lean 前端"循环和一份自定义扫描器，需要随 Lean 版本一起维护。

### 方案 C：文档约定

在文档中明确"`#page elab` 块内定义的语法在同一块内不可用"，并在 `Theorem.lean` 中按方案 A 拆分。不改动任何核心代码。

## 8. 待验证事项

1. 方案 B 的绝对位置与错误恢复行为。
2. 方案 B 原始文本扫描器与 Lean 词法的一致性（尤其是 `x'`、`«»`、`r#"..."#`、嵌套块注释）。
3. 方案 B 对语言服务器快照与增量行为的影响，尤其是 `Theorem.lean` 的宏展开依赖。
4. `Theorem.lean` 中 `private initialize nativePageBeforeExt` 在同一文件内的可用性。
5. 整库构建时间与现有 `Test/` 中相关用例的回归结果。
