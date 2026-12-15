import ProofScript


set_option pageBuild true

#stage (label := «stage-square») svg (title := "Square") r#"
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 40 40">
  <rect x="4" y="4" width="32" height="32" fill="none" stroke="black" stroke-width="2"/>
</svg>
"#

add_i18n svg «stage-square» [
  zh => (title := "正方形") r#"
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 40 40">
  <rect x="4" y="4" width="32" height="32" fill="none" stroke="black" stroke-width="2"/>
</svg>
"#
]

#stage (label := «stage-formula») latex (title := "Formula") r#"
$x^2 + y^2 = z^2$
"#

add_i18n latex «stage-formula» [
  zh => (title := "公式") r#"
$x^2 + y^2 = z^2$
"#
]

#page (label := «page-only») svg (title := "Page Only") r#"
<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 20 20">
  <circle cx="10" cy="10" r="8" fill="none" stroke="black"/>
</svg>
"#
