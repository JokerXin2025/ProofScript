import ProofScript


set_option pageBuild true

#page (label := «svg-square») svg (title := "Square") r#"
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 40 40">
  <rect x="4" y="4" width="32" height="32" fill="none" stroke="black" stroke-width="2"/>
</svg>
"#

add_i18n svg «svg-square» [
  zh => (title := "正方形") r#"
<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 40 40">
  <rect x="4" y="4" width="32" height="32" fill="none" stroke="black" stroke-width="2"/>
</svg>
"#
]
