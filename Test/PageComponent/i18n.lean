import Test.PageComponent.ProofText
import Test.PageComponent.Title

set_option pageBuild true

add_i18n title «text-component-title» [
  zh => { Text 组件测试 }
]

add_i18n text «text-component-example» [
  en => {
    First paragraph: \b{strong}, \i{emphasis}, \b{\i{both}}, \d{strike}, \u{underline}, \h{highlight}.
    Nested \b{bold \i{emphasis}} and \^{superscript} plus \_{subscript}, with \rm{roman}, \sf{sans}, \tt{mono}.

    Code \code{x * y}, hash-code \code#{a } b}#, math $x_1 + y^2$, and a \link[https://example.org]{formatted \b{link}}.
    Heading \title{proof-text}, theorem \thm{Nat.add_comm}, figure \fig{plot-1}.
    Escaped \$ \{ \} \\\ and literal *asterisks* [brackets] {braces}.

    Inline elaboration: \elab(template := "$infix"){Nat.add 1 2}.

    \elab(expected := "Nat → Nat"){
    fun x : Nat => x + 1
    }

    \3{third item}
    \4{fourth item
      \-{nested unordered
        \+{nested ordered}}}
    \-{unordered item
      \7{nested numbered}}
    \+{implicit ordered item}
    \+{another ordered item}

    \"{Quoted \b{formatting}.
      \-{quoted list}
      \-{second item}}

    Closing paragraph.
  }
]

add_i18n title «title-main» [
  en => { Title component: \b{inline formatting} and $x^2$ }
]

add_i18n title «title-two» [
  en => { Level-two title }
]
