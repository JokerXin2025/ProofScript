import ProofScript
import ProofScript.Page.State

set_option pageBuild true

open Lean Elab Command ProofScript ProofScript.ProofText

-- Check the actual inline tree, including nested formatting, font commands, escapes, and adjacent text merging.
run_cmd do
  let check (source : String) (expected : Array Inline) : CommandElabM Unit := do
    let actual ← ofExcept (parseInline source)
    unless toJson actual == toJson expected do
      throwError m!"ProofText inline mismatch for {source}: {toJson actual}"
  -- Rule 1 & Rule 9: ordinary spaces ignored, `\ ` outputs space, single newline outputs space, legacy special chars are literal
  check "plain   中文\t\rpunctuation!*_~^=@`[]-+>"
    #[.text "plain中文punctuation!*_~^=@`[]-+>"]
  check "hello\\   world\nnext"
    #[.text "hello world next"]
  check " \\ "
    #[.text " "]
  -- Rule 7: inline style and font commands + nesting
  check "\\b{bold}\\ \\i{em}\\ \\b{\\i{both}}\\ \\d{strike}\\ \\u{under}\\ \\h{mark}\\ \\^{up}\\ \\_{down}\\ \\rm{roman}\\ \\sf{sans}\\ \\tt{mono}"
    #[.strong #[.text "bold"], .text " ", .emphasis #[.text "em"], .text " ",
      .strong #[.emphasis #[.text "both"]], .text " ", .strike #[.text "strike"],
      .text " ", .underline #[.text "under"], .text " ",
      .highlight #[.text "mark"], .text " ", .superscript #[.text "up"],
      .text " ", .subscript #[.text "down"], .text " ",
      .rm #[.text "roman"], .text " ", .sf #[.text "sans"], .text " ",
      .tt #[.text "mono"]]
  check "\\b{bold\\ \\i{nested}\\ and\\ \\rm{\\tt{font}}}"
    #[.strong #[.text "bold ", .emphasis #[.text "nested"], .text " and ",
      .rm #[.tt #[.text "font"]]]]
  -- Rule 5, 6, 8: inline code (with `#`), inline math, web link
  check "\\code{*literal*}\\ \\code#{a } b}#\\ $x_1 + y^2$\\ \\link[https://example.org/a?[q]=1]{\\b{link}}"
    #[.code "*literal*", .text " ", .code "a } b", .text " ",
      .math "x_1 + y^2", .text " ",
      .link #[.strong #[.text "link"]] "https://example.org/a?[q]=1"]
  -- Rule 8: semantic references
  check "\\title{proof-text}\\ \\thm{Nat.add_comm}\\ \\def{Demo.addOne}\\ \\fig{plot-1}."
    #[.reference .heading "proof-text", .text " ",
      .reference .theorem "Nat.add_comm", .text " ",
      .reference .definition "Demo.addOne", .text " ",
      .reference .figure "plot-1", .text "."]
  -- Rule 9: escapes and standalone balanced braces
  check "\\$\\ \\\\\\ \\{\\ \\}\\ {grouped\\ \\b{inner}}"
    #[.text "$ \\ { } {grouped ", .strong #[.text "inner"], .text "}"]
  -- Rule 4: inline elab
  check "inline\\ \\elab(expected := \"Nat\"){Nat.succ 0}"
    #[.text "inline ", .elab { options := { expected := some "Nat" }, source := "Nat.succ 0" }]
  check "" #[]

run_cmd do
  let checkError (source message : String) : CommandElabM Unit := do
    match parseInline source with
    | .error actual =>
        unless actual == message do
          throwError m!"expected {message}, got {actual} for {source}"
    | .ok _ => throwError m!"expected ProofText error for {source}"
  for (source, message) in #[
      ("\\", "dangling ProofText escape"),
      ("\\unknown{x}", "unknown ProofText command '\\unknown'"),
      ("\\*{x}", "unknown ProofText command '\\*'"),
      ("\\b{open", "unclosed ProofText command '\\b'"),
      ("\\i{open", "unclosed ProofText command '\\i'"),
      ("\\u{open", "unclosed ProofText command '\\u'"),
      ("\\d{open", "unclosed ProofText command '\\d'"),
      ("\\h{open", "unclosed ProofText command '\\h'"),
      ("\\^{open", "unclosed ProofText command '\\^'"),
      ("\\_{open", "unclosed ProofText command '\\_'"),
      ("\\rm{open", "unclosed ProofText command '\\rm'"),
      ("\\sf{open", "unclosed ProofText command '\\sf'"),
      ("\\tt{open", "unclosed ProofText command '\\tt'"),
      ("\\code{open", "unclosed inline code"),
      ("\\code#{open}", "unclosed inline code"),
      ("$open", "unclosed inline math"),
      ("\\link[https://example.org]{open", "unclosed ProofText command '\\link'"),
      ("\\link[open", "unclosed '\\link' URL"),
      ("\\title{open", "unclosed ProofText command '\\title'"),
      ("\\title{2bad}", "invalid heading label '2bad'"),
      ("\\title{}", "invalid heading label ''"),
      ("\\thm{}", "invalid theorem reference ''"),
      ("\\def{Bad..Name}", "invalid definition reference 'Bad..Name'"),
      ("\\fig{2bad}", "invalid figure label '2bad'"),
      ("\\-{item}", "block command '\\-' cannot be used as an inline element"),
      ("{open", "unclosed '{'"),
      ("extra}", "unexpected '}'"),
      ("line1\n\nline2", "paragraph break is not allowed inside an inline element")] do
    checkError source message

-- Check block-level parsing rules 1-9.
run_cmd do
  let checkBlocks (source : String) (expected : Array Block) : CommandElabM Unit := do
    let actual ← ofExcept (ProofScript.ProofText.parse source)
    unless toJson actual == toJson expected do
      throwError m!"ProofText block mismatch for {source}: {toJson actual}"
  -- Rule 1: single newline -> space, double/triple newline -> new paragraph, standalone `\ ` -> empty paragraph
  checkBlocks "first\nsecond\n\n\\ \n\n\nthird"
    #[.paragraph #[.text "first second"],
      .paragraph #[.text " "],
      .paragraph #[.text "third"]]
  -- Rule 2: list merging on single newline, splitting on blank line, switching kind, and recursive nesting
  checkBlocks "\\-{u1}\n\\-{u2\n\n  subpara\n  \\+{o1}\n  \\4{o4}}\n\n\\-{u3}\n\\+{after}"
    #[.unorderedList #[
        { ordinal := none, content := #[.paragraph #[.text "u1"]] },
        { ordinal := none, content := #[
            .paragraph #[.text "u2"],
            .paragraph #[.text "subpara"],
            .orderedList 1 #[
              { ordinal := none, content := #[.paragraph #[.text "o1"]] },
              { ordinal := some 4, content := #[.paragraph #[.text "o4"]] }]] }],
      .unorderedList #[
        { ordinal := none, content := #[.paragraph #[.text "u3"]] }],
      .orderedList 1 #[
        { ordinal := none, content := #[.paragraph #[.text "after"]] }]]
  -- Rule 3 & Rule 6: quote block and hash-delimited code block
  checkBlocks "\\\"{quoted\n\n  \\[lean]#{\n    def f := {x}\n  }#}"
    #[.quote #[
        .paragraph #[.text "quoted"],
        .code (some "lean") "def f := {x}"]]
  -- Rule 4: block elab vs inline elab after single newline vs double newline
  checkBlocks "\\elab{Nat.zero}\n\npara\n\\elab{Nat.succ 0}\n\n\\elab(expected := \"Nat\"){1 + 1}"
    #[.elab { source := "Nat.zero" },
      .paragraph #[.text "para ", .elab { source := "Nat.succ 0" }],
      .elab { options := { expected := some "Nat" }, source := "1 + 1" }]

  let checkBlockError (source message : String) : CommandElabM Unit := do
    match ProofScript.ProofText.parse source with
    | .error actual =>
        unless actual == message do
          throwError m!"expected {message}, got {actual} for {source}"
    | .ok _ => throwError m!"expected ProofText block error for {source}"
  for (source, message) in #[
      ("text\\-{item}", "block command '\\-' must be on a new line"),
      ("\\-{item1}\\-{item2}", "paragraph element must start on a new line"),
      ("\\-{item}trailing", "paragraph element must start on a new line"),
      ("text\\\"{quote}", "block command '\\\"' must be on a new line"),
      ("text\\[lean]{code}", "block command '\\[' must be on a new line")] do
    checkBlockError source message

#page title (label := «proof-text», lang := en) { ProofText\ gallery }

#page text (label := «proof-text-gallery», lang := en) {
  First\ paragraph:\ \b{strong},\ \i{emphasis},\ \b{\i{both}},\ \d{strike},\ \u{underline},\ \h{highlight}.
  Nested\ \b{bold\ \i{emphasis}}\ and\ \^{superscript}\ plus\ \_{subscript},\ with\ \rm{roman},\ \sf{sans},\ \tt{mono}.

  Code\ \code{x * y},\ hash-code\ \code#{a } b}#,\ math\ $x_1 + y^2$,\ and\ a\ \link[https://example.org]{formatted\ \b{link}}.
  Heading\ \title{proof-text},\ theorem\ \thm{Nat.add_comm},\ figure\ \fig{plot-1}.
  Escaped\ \$\ \{\ \}\ \\\ and\ literal\ *asterisks*\ [brackets]\ {braces}.

  \[lean]{
  theorem sample : True := by
    trivial
  }

  Inline\ elaboration:\ \elab(template := "$infix"){Nat.add 1 2}.

  \elab(expected := "Nat → Nat"){
  fun x : Nat => x + 1
  }

  \[]{
  untyped <code> & characters
  }

  \3{third\ item}
  \4{fourth\ item
    \-{nested\ unordered
      \+{nested\ ordered}}}
  \-{unordered\ item
    \7{nested\ numbered}}
  \+{implicit\ ordered\ item}
  \+{another\ ordered\ item}

  \"{Quoted\ \b{formatting}.
    \-{quoted\ list}
    \-{second\ item}}

  Closing\ paragraph.
}

#page text (lang := zh) #{
   Outer\ hash-delimited\ block\ with\ \code{inline}.
}#

#page text {}
#page text {
   }
#page text {
one
two

three
}

-- A failed component must not be added to the page.
/-- error: unclosed code block -/
#guard_msgs in
#page text #{ \[lean]#{no closing fence }#

/-- error: unknown ProofText command '\unknown' -/
#guard_msgs in
#page text { \unknown{x} }

/-- error: unclosed ProofText command '\b' -/
#guard_msgs in
#page text { text\ \b{unfinished }

/-- error: text label must match [A-Za-z][A-Za-z0-9_-]* -/
#guard_msgs in
#page text (label := «2-bad-label») { invalid\ label }

/-- error: duplicate "text" label 'proof-text-gallery' -/
#guard_msgs (substring := true) in
#page text (label := «proof-text-gallery») { duplicate\ label }

run_cmd do
  let state := getPageState (← getEnv)
  let texts := state.components.filter (·.kind == "text")
  let firstVal := texts[0]!.value
  let firstLabel ← ofExcept <| firstVal.getObjValAs? (Option String) "label"
  let firstLang ← ofExcept <| firstVal.getObjValAs? String "lang"
  unless firstLabel == some "proof-text-gallery" && firstLang == "en" do
    throwError m!"unexpected TextComponent ToJson metadata: label={firstLabel}, lang={firstLang}"
  let secondVal := texts[1]!.value
  let secondLabel ← ofExcept <| secondVal.getObjValAs? (Option String) "label"
  let secondLang ← ofExcept <| secondVal.getObjValAs? String "lang"
  unless secondLabel.isNone && secondLang == "zh" do
    throwError m!"unexpected second TextComponent ToJson metadata: label={secondLabel}, lang={secondLang}"
