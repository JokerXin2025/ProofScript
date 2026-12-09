import ProofScript.Builtin.Types
import ProofScript.Builtin.Wrappers
import ProofScript.Builtin.Symbols
import ProofScript.Builtin.Scripts

add_i18n title BuiltinTypes [
  zh => { \b{ProofScript}\ 中的类型配置 }
]

add_i18n title BuiltinWrappers [
  zh => { \b{ProofScript}\ 中的包装器配置 }
]

add_i18n title BuiltinSymbols [
  zh => { 符号配置 }
]

add_i18n title BuiltinRelations [
  zh => { 关系符号 }
]

add_i18n title BuiltinOperators [
  zh => { 运算符号 }
]

add_i18n title BuiltinScriptsTitle [
  zh => { \b{ProofScript}\ 中的脚本规则 }
]

add_i18n title BuiltinTactics [
  zh => { 内建推理策略（Tactics） }
]

add_i18n text BuiltinTacticsText [
  zh => {
以下为系统提供的\ \b{内建推理策略}：
\+{\b{admit}
  \-{Lean\ 语法：\code{"admit" reason:str}}}
\+{\b{assumption}
  \-{Lean\ 语法：\code{"assumption"}}}
\+{\b{betaReduce}
  \-{Lean\ 语法：\code{"beta_reduce" loc:(location)?}}}
\+{\b{by}
  \-{Lean\ 语法：\code{"by " tac:tactic decr:(str)?}}}
\+{\b{change}
  \-{Lean\ 语法：\code{"change " eq:term loc:(location)?}}}
\+{\b{congr}
  \-{Lean\ 语法：\code{"congr" num:(ppSpace num)?}}}
\+{\b{contradiction}
  \-{Lean\ 语法：\code{"contradiction"}}}
\+{\b{decide}
  \-{Lean\ 语法：\code{"decide" config:optConfig}}}
\+{\b{nativeDecide}
  \-{Lean\ 语法：\code{"native_decide" config:optConfig}}}
\+{\b{exfalso}
  \-{Lean\ 语法：\code{"exfalso"}}}
\+{\b{exists}
  \-{Lean\ 语法：\code{"exists " data:term}}}
\+{\b{existsWith}
  \-{Lean\ 语法：\code{"exists " data:term "with" cond:term}}}
\+{\b{left}
  \-{Lean\ 语法：\code{"left"}}}
\+{\b{right}
  \-{Lean\ 语法：\code{"right"}}}
\+{\b{omega}
  \-{Lean\ 语法：\code{"omega" config:optConfig}}}
\+{\b{bvOmega}
  \-{Lean\ 语法：\code{"bv_omega"}}}
\+{\b{pointwise}
  \-{Lean\ 语法：\code{"pointwise" loc:(location)?}}}
\+{\b{quotInduction}
  \-{Lean\ 语法：\code{"quot_induction " q:term "with" a:ident}}}
\+{\b{rewrite}
  \-{Lean\ 语法：\code{"rewrite" config:optConfig rules:rwRuleSeq loc:(location)?}}}
\+{\b{rw}
  \-{Lean\ 语法：\code{"rw " config:optConfig rules:rwRuleSeq loc:(location)?}}}
\+{\b{rwPos}
  \-{Lean\ 语法：\code{"rw_pos " h:term loc:(location)?}}}
\+{\b{rwNeg}
  \-{Lean\ 语法：\code{"rw_neg " h:term loc:(location)?}}}
\+{\b{rfl}
  \-{Lean\ 语法：\code{"rfl"}}}
\+{\b{rfl'}
  \-{Lean\ 语法：\code{"rfl'"}}}
\+{\b{eqRefl}
  \-{Lean\ 语法：\code{"eq_refl"}}}
\+{\b{applyRfl}
  \-{Lean\ 语法：\code{"apply_rfl"}}}
\+{\b{acRfl}
  \-{Lean\ 语法：\code{"ac_rfl"}}}
\+{\b{symm}
  \-{Lean\ 语法：\code{"symm" loc:(location)?}}}
\+{\b{symmSaturate}
  \-{Lean\ 语法：\code{"symm_saturate"}}}
\+{\b{trivial}
  \-{Lean\ 语法：\code{"trivial"}}}
\+{\b{unfold}
  \-{Lean\ 语法：\code{"unfold" defs:(ppSpace colGt ident)+ loc:(location)?}}}
  }
]

add_i18n title BuiltinStrategies [
  zh => { 内建证明结构（Strategies） }
]

add_i18n text BuiltinStrategiesText [
  zh => {
以下为系统提供的\ \b{内建证明结构}：
\+{\b{splitAnd}
  \-{Lean\ 语法：\code{"split_and"}}
  \-{分支：\code{left}、\code{right}}}
\+{\b{splitAnd!}
  \-{Lean\ 语法：\code{"split_and!"}}
  \-{分支：\code{goalI}、\code{goalII}、\code{goalIII}\ 等}}
  }
]

add_i18n title BuiltinMetadata [
  zh => { 内建元数据收集器 }
]

add_i18n text BuiltinMetadataText [
  zh => {
以下为系统提供的\ \b{内建元数据收集器}：
\+{\b{cite}
  \-{Lean\ 语法：\code{"cite " thm:ident}}}
\+{\b{remark}
  \-{Lean\ 语法：\code{"remark" text:str}}}
\+{\b{svg}
  \-{Lean\ 语法：\code{"svg" code:str}}}
  }
]

add_i18n title RestrictedMathlibTactics [
  zh => { 受限支持的原生推理策略 }
]

add_i18n text RestrictedMathlibTacticsText [
  zh => {
以下\ Lean\ 原生推理策略受支持但存在限制：
\+{\b{exists}
  \-{原始\ Lean\ 语法：\code{"exists " es:term,+}}
  \-{限制：每次只能提供一个参数}}
  }
]

add_i18n title UnsupportedMathlibTactics [
  zh => { 不支持的原生推理策略 }
]

add_i18n text UnsupportedMathlibTacticsText [
  zh => {
以下\ Lean\ 原生推理策略\ \b{不受支持}：
\+{\b{allGoals}
  \-{Lean\ 语法：\code{"all_goals " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{anyGoals}
  \-{Lean\ 语法：\code{"any_goals " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{dbgTrace}
  \-{Lean\ 语法：\code{"dbg_trace " str}}
  \-{原因：仅用于调试}}
\+{\b{done}
  \-{Lean\ 语法：\code{"done"}}
  \-{原因：仅用于元编程}}
\+{\b{fail}
  \-{Lean\ 语法：\code{"fail" (ppSpace str)?}}
  \-{原因：仅用于元编程}}
\+{\b{failIfSuccess}
  \-{Lean\ 语法：\code{"fail_if_success " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{first}
  \-{Lean\ 语法：\code{"first " withPosition((ppDedent(ppLine) colGe "| " tacticSeq)+)}}
  \-{原因：仅用于元编程}}
\+{\b{focus}
  \-{Lean\ 语法：\code{"focus " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{repeat}
  \-{Lean\ 语法：\code{"repeat " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{repeat'}
  \-{Lean\ 语法：\code{"repeat' " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{repeat1'}
  \-{Lean\ 语法：\code{"repeat1' " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{rotateLeft}
  \-{Lean\ 语法：\code{"rotate_left" (ppSpace num)?}}
  \-{原因：无对应语义}}
\+{\b{rotateRight}
  \-{Lean\ 语法：\code{"rotate_right" (ppSpace num)?}}
  \-{原因：无对应语义}}
\+{\b{skip}
  \-{Lean\ 语法：\code{"skip"}}
  \-{原因：仅用于元编程}}
\+{\b{sleep}
  \-{Lean\ 语法：\code{"sleep " num}}
  \-{原因：仅用于调试}}
\+{\b{traceMessage}
  \-{Lean\ 语法：\code{"trace " str}}
  \-{原因：仅用于调试}}
\+{\b{traceState}
  \-{Lean\ 语法：\code{"trace_state"}}
  \-{原因：仅用于调试}}
\+{\b{try}
  \-{Lean\ 语法：\code{"try " t:tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{unhygienic}
  \-{Lean\ 语法：\code{"unhygienic " t:tacticSeq}}
  \-{原因：不推荐使用}}
\+{\b{withReducible}
  \-{Lean\ 语法：\code{"with_reducible " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{withReducibleAndInstances}
  \-{Lean\ 语法：\code{"with_reducible_and_instances " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{withUnfoldingAll}
  \-{Lean\ 语法：\code{"with_unfolding_all " tacticSeq}}
  \-{原因：仅用于元编程}}
\+{\b{withUnfoldingNone}
  \-{Lean\ 语法：\code{"with_unfolding_none " tacticSeq}}
  \-{原因：仅用于元编程}}
  }
]
