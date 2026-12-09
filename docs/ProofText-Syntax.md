# ProofText Syntax

ProofText is ProofScript's built-in TeX-style markup DSL, used primarily by the `#page text` component to author semantic blocks and inline markup exported alongside a Lean module. The independent `#page title` component also reuses ProofText's inline syntax subset.

This document describes the complete syntax implemented by the current ProofText parser.

## 1. `#page text` Top-Level Command, Outer Delimiters, and I18n Metadata

`#page text` uses a native `{...}` DSL block and accepts optional `(label := <ident>, lang := <lang>)` metadata. You may place any equal number of `#` characters around the outer braces (such as `#{...}#` or `##{...}##`) when the body contains special characters or unbalanced braces:

- `#page text {...}`
- `#page text (label := <ident>, lang := <lang>) {...}`
- `#page text #{...}#`

```lean
#page text (label := IntroText, lang := en) {
This\ is\ \b{important}\ text\ with\ $x + y$\ inline.
}
```

- `label` is an optional identifier (such as `label := IntroText` or `label := «intro-text»`) whose name matches `[A-Za-z][A-Za-z0-9_-]*` and is globally unique across the library. When `label` is omitted, the component has no multi-language translations.
- `lang` is the default language of the inline body, defaulting to `Language.en`. You can specify any of the 100 built-in language constructors (such as `lang := zh` or `lang := fr`) or `lang := Language.custom "..."`.
- When `pageBuild` is enabled, each successful `#page text` command adds a text component to the current module; when `pageBuild` is disabled, no component is recorded.

## 2. Complete Example

```lean
#page text {
This\ paragraph\ contains\ \b{strong\ text},\ \i{emphasis},\ \b{\i{strong\ emphasis}},
\d{struck\ text},\ \u{underlined\ text},\ \h{highlighted\ text},\ x\^{2},\ a\_{n},
\rm{serif},\ \sf{sans-serif},\ \tt{monospace},\ \code{inline code},\ \code#{a } b}#,
$x + y$,\ and\ \link[https://example.com]{a\ link}.
See\ \title{overview},\ \thm{Paper.Main.mainResult},\ \def{Paper.Main.addOne},\ and\ \fig{diagram}.

\-{First\ item}
\-{Second\ item
  \+{Nested\ ordered\ child}
}

\+{First\ step}
\4{Forced\ fourth\ step}
\+{Automatic\ fifth\ step}

\"{A\ quoted\ paragraph\ with\ \i{inline\ markup}.}

\[lean]{
theorem example : True := by
  trivial
}

\elab(expected := "Nat → Nat"){
fun x : Nat => x + 1
}
}
```

## 3. Whitespace, Newlines, and Paragraph Rules

1. **Ordinary spaces are ignored**: Ordinary ASCII spaces `' '`, tabs `'\t'`, and carriage returns `'\r'` (outside `$...$`, `\code{...}`, `\[lang]{...}`, `\elab(...){...}`, and `\link[url]`) **do not produce spaces in output**.
2. **Explicit space `\ `**: A backslash `\` followed immediately by a space `' '` outputs a single space `" "` (any subsequent ordinary spaces are still ignored).
3. **Single newline**: Inside a paragraph or inline container, a single newline `\n` between two lines of inline content is **automatically converted into a single space `" "`**, without splitting the paragraph. Leading whitespace/newlines after `{` and trailing whitespace/newlines before `}` do not produce extra spaces.
4. **Consecutive newlines (blank lines)**: Two or more consecutive newlines (`\n\n` or more) end the current paragraph and start a new paragraph.
5. **Empty paragraph**: To insert an empty paragraph between two paragraphs, place `\ ` on its own paragraph separated by blank lines, producing `.paragraph #[.text " "]`.

## 4. Block-Level (Paragraph Element) Syntax

Paragraph elements must appear at the start of a block container (such as `#page text {...}`, a list item, or a quote block) or on a new line (`\n`) after preceding content. Putting a block command on the same line as preceding/trailing text or inside an inline element produces a compile-time error.

### 4.1 Lists and Nesting

1. **Syntax forms**:
   - Unordered list item: `\-{...}` (`Block.unorderedList`)
   - Auto-numbered ordered list item: `\+{...}` (`Block.orderedList` with `ordinal := none`)
   - Forced-ordinal ordered list item: `\<num>{...}`, where `<num>` is a non-negative decimal integer such as `\1{...}` or `\4{...}` (`Block.orderedList` with `ordinal := some num`; if the first item specifies `<num>`, `orderedList.start` is set to that number, otherwise `1`).
2. **Merging and splitting**:
   - Adjacent list items of the same kind (both unordered `\-`, or both ordered `\+` / `\<num>`) separated by a **single newline (`\n`)** are merged into the same `unorderedList` or `orderedList`.
   - A **blank line (`\n\n` or more)** between two list items splits them into two separate list blocks.
   - Switching between unordered and ordered items starts a new list block.
3. **Recursive nesting**:
   - The braces `{...}` of `\-{...}`, `\+{...}`, and `\<num>{...}` are recursively parsed as a full `Array Block`, allowing multiple sub-paragraphs, nested lists, quote blocks, code blocks, and elab blocks.

### 4.2 Block Quotes

`\"{...}` creates a quote block (`Block.quote (content : Array Block)`). Its braced body is parsed recursively as `Array Block`.

### 4.3 Code Blocks

`\[lang]{...}` or `\[lang]#...#{...}#...#` creates a code block (`Block.code (language : Option String) (source : String)`):

- `[lang]` is the language name; if empty after trimming whitespace (`\[]{...}`), `language := none`.
- Any equal number of `#` characters may surround `{...}` for verbatim brace scanning.
- Leading/trailing blank lines and common leading space indentation across non-blank lines are automatically stripped (`stripIndent`).

### 4.4 Block and Inline Elaboration

`\elab(...){...}` or `\elab{...}` elaborates a Lean expression in the current environment:

- Optional `(...)` supports comma-separated `template := "..."` and `expected := "..."`.
- `{...}` contains a Lean expression (scanned with balanced braces respecting Lean strings, characters, line comments `--`, and block comments `/- ... -/`).
- **Block vs. inline rule**:
  - When `\elab(...){...}` appears immediately at the start of a new paragraph (after `\n\n`, at the start of a block container, or on a new line after a preceding block element) and nothing else follows it on the same line, it is parsed as a **block element** (`Block.elab`).
  - Otherwise (e.g., after a single newline `\n` continuing a text paragraph, or with inline text on the same line, or inside an inline command), it is parsed as an **inline element** (`Inline.elab`).

## 5. Inline Syntax

### 5.1 Text Styles and Font Commands

ProofText defaults to sans-serif (`sf`). All inline style and font commands can be freely nested (e.g. `\b{\i{...}}`), with inner font commands overriding outer ones:

| Syntax | Meaning | AST Node / Rendered HTML |
| --- | --- | --- |
| `\b{...}` | Bold | `Inline.strong` (`<strong>`) |
| `\i{...}` | Italic / emphasis | `Inline.emphasis` (`<em>`) |
| `\u{...}` | Underline | `Inline.underline` (`<u>`) |
| `\d{...}` | Strikethrough | `Inline.strike` (`<s>`) |
| `\h{...}` | Highlight | `Inline.highlight` (`<mark>`) |
| `\^{...}` | Superscript | `Inline.superscript` (`<sup>`) |
| `\_{...}` | Subscript | `Inline.subscript` (`<sub>`) |
| `\rm{...}` | Serif (Roman) | `Inline.rm` (`<span class="proof-text-rm">`) |
| `\sf{...}` | Sans-serif | `Inline.sf` (`<span class="proof-text-sf">`) |
| `\tt{...}` | Monospace (Typewriter) | `Inline.tt` (`<span class="proof-text-tt">`) |

### 5.2 Inline Code

`\code{...}` or `\code#...#{...}#...#` creates verbatim inline code (`Inline.code`). Surrounding `#` characters allow unbalanced braces inside; spaces, backslashes, and `$` are preserved verbatim.

### 5.3 Inline Math

`$...$` creates inline LaTeX math (`Inline.math latex`). All characters inside `$...$` (including spaces, backslashes, and braces) are preserved verbatim until the closing `$`.

Display math is not part of ProofText; use the `#page latex` component instead.

### 5.4 Web Links and Semantic References

- **Web links**: `\link[url]{text}` (`Inline.link`). `[url]` is scanned verbatim with balanced brackets `[...]` on a single line, and `{text}` is parsed recursively as inline ProofText.
- **Semantic references**:
  - `\title{label}`: Heading reference (`Inline.reference .heading label`, matching `[A-Za-z][A-Za-z0-9_-]*`)
  - `\thm{name}`: Theorem reference (`Inline.reference .theorem name`, non-empty dot-separated identifier segments)
  - `\def{name}`: Definition reference (`Inline.reference .definition name`, same rule as `\thm`)
  - `\fig{label}`: Figure/media reference (`Inline.reference .figure label`, same rule as `\title`)

### 5.5 Ordinary Characters, Escapes, and Standalone Braces

- All characters other than `$`, `\` (plus `{`, `}` delimiters and whitespace/newlines)—such as `*`, `_`, `~`, `^`, `=`, `@`, `` ` ``, `[`, `]`, `-`, `+`, `>`—are treated as ordinary literal characters.
- **Escape sequences**:
  - `\ `: outputs `' '`
  - `\$`: outputs `'$'`
  - `\\`: outputs `'\\'`
  - `\{`: outputs `'{'`
  - `\}`: outputs `'}'`
  - Any other unknown `\...` command or trailing `\` reports a compile-time error.
- **Standalone braces**: Balanced `{...}` not immediately following a `\cmd` are preserved as literal `{` and `}` around their recursively parsed inline content.

## 6. Page Title Component (`#page title`)

`#page title` (defined in `ProofScript.Extensions.Title`) is an **independent top-level page component** separate from `#page text`. It renders section headings (HTML `<h1>`–`<h5>`) and registers optional anchors that can be referenced via `\title{...}`.

### 6.1 Syntax

`#page title` uses the same `{...}` (or `#{...}#`) outer delimiter as `#page text`. Each `sub` keyword before `title` increases the heading depth by one, and optional `(label := <ident>, lang := <lang>)` metadata registers a reference target and default language:

```lean
#page title (label := introduction, lang := en) { Introduction }
#page sub title (label := «section-details») { A\ subtitle\ with\ \b{strong\ text}\ and\ $x^2$ }
#page sub sub title { Level\ three }
```

### 6.2 Supported vs. Unsupported ProofText Syntax in Titles

The body inside `#page title {...}` is parsed using **ProofText's inline rules** (`Array Inline`), not as a block document:

- **Supported syntax**:
  - Whitespace and single-newline rules: ordinary spaces are ignored, `\ ` outputs a space, and a single newline `\n` converts to a space;
  - All inline style and font commands (`\b`, `\i`, `\u`, `\d`, `\h`, `\^`, `\_`, `\rm`, `\sf`, `\tt`) with arbitrary nesting;
  - Inline math `$...$` and inline code `\code#* {...}#*`;
  - Web links `\link[url]{...}` and semantic references (`\title{...}`, `\thm{...}`, `\def{...}`, `\fig{...}`);
  - Escape sequences (`\ `, `\$`, `\\`, `\{`, `\}`) and standalone balanced braces `{...}`.
- **Unsupported syntax**:
  - Blank-line paragraph breaks (`\n\n`): rejected with `paragraph break is not allowed inside an inline element`;
  - List items (`\-{...}`, `\+{...}`, `\<num>{...}`), quote blocks (`\"{...}`), and code blocks (`\[lang]{...}`): rejected with `block command '\...' cannot be used as an inline element`;
  - Lean expression elaboration `\elab{...}`: title components do not carry an expression table; `\elab` is supported only inside `#page text`.

See [Title Components](Title-Component.md) for further details on heading levels and label rules.

## 7. Multi-Language Support (`i18n.lean` and `add_i18n`)

For `#page text` and `#page title` components with a `label`, create an `i18n.lean` file in the same directory, explicitly `import` the sibling page modules, and use `add_i18n text` and `add_i18n title` to supply localized translations:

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

- Entries inside `[ ... ]` may be separated by semicolons `;` or indented newlines.
- Language keys accept the 100 built-in language constructors (e.g. `zh`, `en`, `fr`, `ja`) as well as `Language.custom "..."`.
- The `proofscriptExport` and `ps4html` targets automatically discover sibling `i18n.lean` modules and export them to `.ProofScript/i18n/`. During rendering, PS4HTML merges translations by `label` and falls back to English (`en`) and then to the component's default language when a translation is missing.

## 8. Compile-Time Diagnostics and Source Locations

The ProofText parser maps directly to the `.lean` source file's `FileMap`, reporting syntax and elaboration errors at the exact command or expression range:

| Condition | Typical diagnostic |
| --- | --- |
| Trailing backslash | `dangling ProofText escape` |
| Unknown backslash command | `unknown ProofText command '\...'` |
| Unclosed command braces | `unclosed ProofText command '\...'` |
| Unclosed inline code | `unclosed inline code` |
| Unclosed inline math | `unclosed inline math` |
| Unclosed `\link` URL | `unclosed '\link' URL` |
| Invalid reference label | `invalid heading label '...'` / `invalid theorem reference '...'`, etc. |
| Block command on same line or in inline context | `block command '\...' must be on a new line` / `block command '\...' cannot be used as an inline element` |
| Trailing content on same line after block element | `paragraph element must start on a new line` |
| Blank line inside inline context | `paragraph break is not allowed inside an inline element` |
| Unclosed code block | `unclosed code block` |
