# Title Components

Import `ProofScript.Extensions.Title` (also included by `ProofScript`) to use independent page titles with `{...}` (or `#{...}#`) inline ProofText DSL syntax:

```lean
#page title (label := introduction, lang := en) { Introduction }
#page text { See\ \title{details}. }
#page sub title (label := details) { A\ subtitle\ with\ \b{strong\ text}\ and\ $x^2$ }
#page sub sub title { Level\ three }
```

Each `sub` before `title` adds one level, without a depth limit. Levels one through five use
progressively smaller type. Each level beyond five adds one `→` to the left while retaining the
level-five size. JSON retains the full `level`; HTML uses `aria-level` for levels beyond five.

Optional `(label := <ident>, lang := <lang>)` metadata precedes the title body `{...}` (either field may be omitted).
`label` takes an identifier (such as `label := introduction` or `label := «title-main»`), must match `[A-Za-z][A-Za-z0-9_-]*`,
and must be globally unique across the library. `lang` defaults to `Language.en`. ProofText's `\title{name}` resolves these components, including
forward and cross-page references. The `heading-name` anchors and reference JSON kind
are retained. Multi-language translations can be provided in a sibling `i18n.lean` file via `add_i18n title <label> [ zh => {...} ; en => {...} ]`.

Title text is parsed with ProofText's inline rules, including styles, fonts, math, links, and
references. Block syntax is not allowed inside a title.

Title parsing and registration run only during page builds. A title can appear at any valid command position.
