import ProofScript

set_option pageBuild true


#page (label := «text-component-title») title { ProofText }

#page (label := «text-component-example», lang := zh) text {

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

#page expr { fun x : Nat => x + 1 }

#page elab {
  def double (n : Nat) : Nat := 2 * n

  #check double
}
