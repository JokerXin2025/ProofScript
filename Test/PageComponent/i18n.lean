import Test.PageComponent.ProofText
import Test.PageComponent.Title

set_option pageBuild true

add_i18n title «proof-text» [
  zh => { ProofText\ 画廊 } ;
  en => { ProofText\ gallery }
]

add_i18n text «proof-text-gallery» [
  zh => {
    第一段：\b{加粗}、\i{斜体}、\b{\i{粗斜体}}、\d{删除线}、\u{下划线}、\h{高亮}。

    行内阐述：\elab(template := "$infix"){Nat.add 1 2}。
  } ;
  en => {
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
]

add_i18n title «title-main» [
  zh => { 标题组件：\b{行内格式}\ 与\ $x^2$ } ;
  en => { Title\ component:\ \b{inline\ formatting}\ and\ $x^2$ }
]

add_i18n title «title-two» [
  zh => { 二级标题 } ;
  en => { Level-two\ title }
]

/-- error: unknown i18n label 'nonexistent-label' -/
#guard_msgs in
add_i18n title «nonexistent-label» [
  zh => { 不存在的标签 }
]

/-- error: i18n label 'proof-text-gallery' belongs to a text component, not title -/
#guard_msgs in
add_i18n title «proof-text-gallery» [
  zh => { 类型不匹配 }
]

/-- error: duplicate i18n language 'zh' for label 'title-main' -/
#guard_msgs in
add_i18n title «title-main» [
  zh => { 重复语言 }
]
