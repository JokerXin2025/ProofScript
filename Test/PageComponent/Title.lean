import ProofScript

set_option pageBuild true


#page (label := «title-main», lang := zh) title { 标题组件：\b{行内格式} 与 $x^2$ }

#page (label := «title-two», lang := zh) sub title { 二级标题 }
#page sub sub title { 三级标题 }
#page sub sub sub title { 四级标题 }
#page (label := «title-five») sub sub sub sub title { 五级标题：最小字号 }
#page (label := «title-six») sub sub sub sub sub title { 六级标题：一个箭头 }
#page sub sub sub sub sub sub title { 七级标题：两个箭头 }
#page (label := «title-eight») sub sub sub sub sub sub sub title { 八级标题：三个箭头 }

#page sub title { 包含 \i{强调}、\code{代码}、\h{高亮} 和 \title{title-main} 的无标签标题 }

#page (label := «title-deep») sub sub sub sub sub sub sub sub sub sub sub sub sub sub sub
  sub sub sub sub sub sub sub sub sub sub sub sub sub sub sub sub
  sub sub sub sub sub sub sub sub sub sub sub sub sub sub sub sub
  sub sub sub sub sub sub sub sub sub sub sub sub sub sub sub sub
  title { 六十四级标题 }
