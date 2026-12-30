// 编译缓存 · 职责：表达式、语句与声明层语法树编解码。

///|
/// 写入二元表达式。
pub fn encode_binary_expr(encoder : Encoder, value : @ast.BinaryExpr) -> Unit {
  encode_binary_op(encoder, value.op)
  encode_expr(encoder, value.left)
  encode_expr(encoder, value.right)
  encode_meta(encoder, value.meta)
}

///|
/// 读取二元表达式。
pub fn decode_binary_expr(decoder : Decoder) -> @ast.BinaryExpr {
  let op = decode_binary_op(decoder)
  let left = decode_expr(decoder)
  let right = decode_expr(decoder)
  { op, left, right, meta: decode_meta(decoder) }
}

///|
/// 写入一元表达式。
pub fn encode_unary_expr(encoder : Encoder, value : @ast.UnaryExpr) -> Unit {
  encode_unary_op(encoder, value.op)
  encode_expr(encoder, value.operand)
  encode_meta(encoder, value.meta)
}

///|
/// 读取一元表达式。
pub fn decode_unary_expr(decoder : Decoder) -> @ast.UnaryExpr {
  let op = decode_unary_op(decoder)
  let operand = decode_expr(decoder)
  { op, operand, meta: decode_meta(decoder) }
}

///|
/// 写入调用表达式。
pub fn encode_call_expr(encoder : Encoder, value : @ast.CallExpr) -> Unit {
  encode_expr(encoder, value.callee)
  encoder.array(value.args, encode_expr)
  encode_optional_strings(encoder, value.arg_labels)
  encoder.array(value.arg_optionals, (item_encoder, item) => item_encoder.boolean(item))
  encode_call_style(encoder, value.style)
  encoder.array(value.type_args, encode_type_expr)
  encode_meta(encoder, value.meta)
}

///|
/// 读取调用表达式。
pub fn decode_call_expr(decoder : Decoder) -> @ast.CallExpr {
  let callee = decode_expr(decoder)
  let args = decoder.array(decode_expr)
  let arg_labels = decode_optional_strings(decoder)
  let arg_optionals = decoder.array((inner) => inner.boolean())
  let style = decode_call_style(decoder)
  let type_args = decoder.array(decode_type_expr)
  { callee, args, arg_labels, arg_optionals, style, type_args, meta: decode_meta(decoder) }
}

///|
/// 写入成员访问表达式。
pub fn encode_member_expr(encoder : Encoder, value : @ast.MemberExpr) -> Unit {
  encode_expr(encoder, value.object)
  encoder.string(value.member_name)
  encode_meta(encoder, value.meta)
}

///|
/// 读取成员访问表达式。
pub fn decode_member_expr(decoder : Decoder) -> @ast.MemberExpr {
  let object = decode_expr(decoder)
  let member_name = decoder.string()
  { object, member_name, meta: decode_meta(decoder) }
}

///|
/// 写入索引表达式。
pub fn encode_index_expr(encoder : Encoder, value : @ast.IndexExpr) -> Unit {
  encode_expr(encoder, value.object)
  encode_expr(encoder, value.index)
  encode_meta(encoder, value.meta)
}

///|
/// 读取索引表达式。
pub fn decode_index_expr(decoder : Decoder) -> @ast.IndexExpr {
  let object = decode_expr(decoder)
  let index = decode_expr(decoder)
  { object, index, meta: decode_meta(decoder) }
}

///|
/// 写入切片表达式。
pub fn encode_slice_expr(encoder : Encoder, value : @ast.SliceExpr) -> Unit {
  encode_expr(encoder, value.object)
  encoder.optional(value.start_index, encode_expr)
  encoder.optional(value.end_index, encode_expr)
  encode_meta(encoder, value.meta)
}

///|
/// 读取切片表达式。
pub fn decode_slice_expr(decoder : Decoder) -> @ast.SliceExpr {
  let object = decode_expr(decoder)
  let start_index = decoder.optional(decode_expr)
  let end_index = decoder.optional(decode_expr)
  { object, start_index, end_index, meta: decode_meta(decoder) }
}

///|
/// 写入数组字面量。
pub fn encode_array_literal(encoder : Encoder, value : @ast.ArrayLiteral) -> Unit {
  encoder.array(value.elements, encode_expr)
  encoder.boolean(value.is_fixed)
  encode_meta(encoder, value.meta)
}

///|
/// 读取数组字面量。
pub fn decode_array_literal(decoder : Decoder) -> @ast.ArrayLiteral {
  let elements = decoder.array(decode_expr)
  let is_fixed = decoder.boolean()
  { elements, is_fixed, meta: decode_meta(decoder) }
}

///|
/// 写入映射字面量条目。
pub fn encode_map_entry(encoder : Encoder, value : @ast.MapEntry) -> Unit {
  encode_expr(encoder, value.key)
  encode_expr(encoder, value.value)
  encode_meta(encoder, value.meta)
}

///|
/// 读取映射字面量条目。
pub fn decode_map_entry(decoder : Decoder) -> @ast.MapEntry {
  let key = decode_expr(decoder)
  let value = decode_expr(decoder)
  { key, value, meta: decode_meta(decoder) }
}

///|
/// 写入映射字面量。
pub fn encode_map_literal(encoder : Encoder, value : @ast.MapLiteral) -> Unit {
  encoder.array(value.entries, encode_map_entry)
  encode_meta(encoder, value.meta)
}

///|
/// 读取映射字面量。
pub fn decode_map_literal(decoder : Decoder) -> @ast.MapLiteral {
  let entries = decoder.array(decode_map_entry)
  { entries, meta: decode_meta(decoder) }
}

///|
/// 写入字段初始化。
pub fn encode_field_init(encoder : Encoder, value : @ast.FieldInit) -> Unit {
  encoder.string(value.name)
  encode_expr(encoder, value.value)
  encode_meta(encoder, value.meta)
}

///|
/// 读取字段初始化。
pub fn decode_field_init(decoder : Decoder) -> @ast.FieldInit {
  let name = decoder.string()
  let value = decode_expr(decoder)
  { name, value, meta: decode_meta(decoder) }
}

///|
/// 写入结构体字面量。
pub fn encode_struct_literal(encoder : Encoder, value : @ast.StructLiteral) -> Unit {
  encoder.optional(value.type_name, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.package_alias, (item_encoder, item) => item_encoder.string(item))
  encoder.array(value.fields, encode_field_init)
  encoder.optional(value.spread, encode_expr)
  encode_meta(encoder, value.meta)
}

///|
/// 读取结构体字面量。
pub fn decode_struct_literal(decoder : Decoder) -> @ast.StructLiteral {
  let type_name = decoder.optional((inner) => inner.string())
  let package_alias = decoder.optional((inner) => inner.string())
  let fields = decoder.array(decode_field_init)
  let spread = decoder.optional(decode_expr)
  { type_name, package_alias, fields, spread, meta: decode_meta(decoder) }
}

///|
/// 写入文本插值片段。
pub fn encode_string_part(encoder : Encoder, value : @ast.StringPart) -> Unit {
  match value {
    @ast.StringPart::Text(text) => {
      encoder.byte(0)
      encoder.string(text)
    }
    @ast.StringPart::Expr(inner) => {
      encoder.byte(1)
      encode_expr(encoder, inner)
    }
    @ast.StringPart::Callback(inner) => {
      encoder.byte(2)
      encode_expr(encoder, inner)
    }
  }
}

///|
/// 读取文本插值片段。
pub fn decode_string_part(decoder : Decoder) -> @ast.StringPart {
  match decoder.byte() {
    0 => @ast.StringPart::Text(decoder.string())
    1 => @ast.StringPart::Expr(decode_expr(decoder))
    _ => @ast.StringPart::Callback(decode_expr(decoder))
  }
}

///|
/// 写入文本插值表达式。
pub fn encode_string_interp_expr(
  encoder : Encoder,
  value : @ast.StringInterpExpr,
) -> Unit {
  encoder.array(value.parts, encode_string_part)
  encoder.optional(value.receiver, encode_expr)
  encode_meta(encoder, value.meta)
}

///|
/// 读取文本插值表达式。
pub fn decode_string_interp_expr(decoder : Decoder) -> @ast.StringInterpExpr {
  let parts = decoder.array(decode_string_part)
  let receiver = decoder.optional(decode_expr)
  { parts, receiver, meta: decode_meta(decoder) }
}

///|
/// 写入条件表达式。
pub fn encode_if_expr(encoder : Encoder, value : @ast.IfExpr) -> Unit {
  encode_expr(encoder, value.condition)
  encode_block(encoder, value.then_block)
  encoder.optional(value.else_block, encode_block)
  encode_meta(encoder, value.meta)
}

///|
/// 读取条件表达式。
pub fn decode_if_expr(decoder : Decoder) -> @ast.IfExpr {
  let condition = decode_expr(decoder)
  let then_block = decode_block(decoder)
  let else_block = decoder.optional(decode_block)
  { condition, then_block, else_block, meta: decode_meta(decoder) }
}

///|
/// 写入匹配分支。
pub fn encode_match_arm(encoder : Encoder, value : @ast.MatchArm) -> Unit {
  encode_pattern(encoder, value.pattern)
  encoder.optional(value.guard_expr, encode_expr)
  encode_expr(encoder, value.body)
  encode_meta(encoder, value.meta)
}

///|
/// 读取匹配分支。
pub fn decode_match_arm(decoder : Decoder) -> @ast.MatchArm {
  let pattern = decode_pattern(decoder)
  let guard_expr = decoder.optional(decode_expr)
  let body = decode_expr(decoder)
  { pattern, guard_expr, body, meta: decode_meta(decoder) }
}

///|
/// 写入匹配表达式。
pub fn encode_match_expr(encoder : Encoder, value : @ast.MatchExpr) -> Unit {
  encode_expr(encoder, value.scrutinee)
  encoder.array(value.arms, encode_match_arm)
  encode_meta(encoder, value.meta)
}

///|
/// 读取匹配表达式。
pub fn decode_match_expr(decoder : Decoder) -> @ast.MatchExpr {
  let scrutinee = decode_expr(decoder)
  let arms = decoder.array(decode_match_arm)
  { scrutinee, arms, meta: decode_meta(decoder) }
}

///|
/// 写入闭包表达式。
pub fn encode_closure_expr(encoder : Encoder, value : @ast.ClosureExpr) -> Unit {
  encoder.array(value.params, encode_param)
  encoder.optional(value.return_type, encode_type_expr)
  encode_block(encoder, value.body)
  encoder.boolean(value.is_async)
  encoder.optional(value.effect, encode_effect_spec)
  encode_meta(encoder, value.meta)
}

///|
/// 读取闭包表达式。
pub fn decode_closure_expr(decoder : Decoder) -> @ast.ClosureExpr {
  let params = decoder.array(decode_param)
  let return_type = decoder.optional(decode_type_expr)
  let body = decode_block(decoder)
  let is_async = decoder.boolean()
  let effect = decoder.optional(decode_effect_spec)
  { params, return_type, body, is_async, effect, meta: decode_meta(decoder) }
}

///|
/// 写入范围表达式。
pub fn encode_range_expr(encoder : Encoder, value : @ast.RangeExpr) -> Unit {
  encoder.optional(value.start, encode_expr)
  encoder.optional(value.end, encode_expr)
  encode_range_kind(encoder, value.kind)
  encode_meta(encoder, value.meta)
}

///|
/// 读取范围表达式。
pub fn decode_range_expr(decoder : Decoder) -> @ast.RangeExpr {
  let start = decoder.optional(decode_expr)
  let end = decoder.optional(decode_expr)
  let kind = decode_range_kind(decoder)
  { start, end, kind, meta: decode_meta(decoder) }
}

///|
/// 写入错误传播表达式。
pub fn encode_propagate_expr(encoder : Encoder, value : @ast.PropagateExpr) -> Unit {
  encode_expr(encoder, value.expr)
  encode_propagate_mode(encoder, value.mode)
  encode_meta(encoder, value.meta)
}

///|
/// 读取错误传播表达式。
pub fn decode_propagate_expr(decoder : Decoder) -> @ast.PropagateExpr {
  let expr = decode_expr(decoder)
  let mode = decode_propagate_mode(decoder)
  { expr, mode, meta: decode_meta(decoder) }
}

///|
/// 写入错误捕获分支。
pub fn encode_catch_expr_arm(encoder : Encoder, value : @ast.CatchExprArm) -> Unit {
  encode_pattern(encoder, value.pattern)
  encode_expr(encoder, value.body)
  encode_meta(encoder, value.meta)
}

///|
/// 读取错误捕获分支。
pub fn decode_catch_expr_arm(decoder : Decoder) -> @ast.CatchExprArm {
  let pattern = decode_pattern(decoder)
  let body = decode_expr(decoder)
  { pattern, body, meta: decode_meta(decoder) }
}

///|
/// 写入错误值捕获表达式。
pub fn encode_try_expr(encoder : Encoder, value : @ast.TryExpr) -> Unit {
  encode_expr(encoder, value.body)
  encoder.array(value.catches, encode_catch_expr_arm)
  encoder.optional(value.no_error_name, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.no_error_expr, encode_expr)
  encode_meta(encoder, value.meta)
}

///|
/// 读取错误值捕获表达式。
pub fn decode_try_expr(decoder : Decoder) -> @ast.TryExpr {
  let body = decode_expr(decoder)
  let catches = decoder.array(decode_catch_expr_arm)
  let no_error_name = decoder.optional((inner) => inner.string())
  let no_error_expr = decoder.optional(decode_expr)
  { body, catches, no_error_name, no_error_expr, meta: decode_meta(decoder) }
}

///|
/// 写入类型测试表达式。
pub fn encode_is_expr(encoder : Encoder, value : @ast.IsExpr) -> Unit {
  encode_expr(encoder, value.expr)
  encode_pattern(encoder, value.pattern)
  encode_meta(encoder, value.meta)
}

///|
/// 读取类型测试表达式。
pub fn decode_is_expr(decoder : Decoder) -> @ast.IsExpr {
  let expr = decode_expr(decoder)
  let pattern = decode_pattern(decoder)
  { expr, pattern, meta: decode_meta(decoder) }
}

///|
/// 写入类型约束表达式。
pub fn encode_constraint_expr(encoder : Encoder, value : @ast.ConstraintExpr) -> Unit {
  encode_expr(encoder, value.expr)
  encode_type_expr(encoder, value.type_expr)
  encode_meta(encoder, value.meta)
}

///|
/// 读取类型约束表达式。
pub fn decode_constraint_expr(decoder : Decoder) -> @ast.ConstraintExpr {
  let expr = decode_expr(decoder)
  let type_expr = decode_type_expr(decoder)
  { expr, type_expr, meta: decode_meta(decoder) }
}

///|
/// 写入枚举字面量。
pub fn encode_enum_literal_expr(
  encoder : Encoder,
  value : @ast.EnumLiteralExpr,
) -> Unit {
  encoder.optional(value.type_name, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.package_alias, (item_encoder, item) => item_encoder.string(item))
  encoder.string(value.constructor)
  encoder.array(value.fields, encode_field_init)
  encode_meta(encoder, value.meta)
}

///|
/// 读取枚举字面量。
pub fn decode_enum_literal_expr(decoder : Decoder) -> @ast.EnumLiteralExpr {
  let type_name = decoder.optional((inner) => inner.string())
  let package_alias = decoder.optional((inner) => inner.string())
  let constructor = decoder.string()
  let fields = decoder.array(decode_field_init)
  { type_name, package_alias, constructor, fields, meta: decode_meta(decoder) }
}

///|
/// 写入显式类型转换表达式。
pub fn encode_conversion_expr(
  encoder : Encoder,
  value : @ast.ConversionExpr,
) -> Unit {
  encode_expr(encoder, value.expr)
  encoder.string(value.type_name)
  encoder.boolean(value.bit_pattern)
  encode_meta(encoder, value.meta)
}

///|
/// 读取显式类型转换表达式。
pub fn decode_conversion_expr(decoder : Decoder) -> @ast.ConversionExpr {
  let expr = decode_expr(decoder)
  let type_name = decoder.string()
  let bit_pattern = decoder.boolean()
  { expr, type_name, bit_pattern, meta: decode_meta(decoder) }
}

///|
/// 写入列表推导表达式。
pub fn encode_list_comprehension_expr(
  encoder : Encoder,
  value : @ast.ListComprehensionExpr,
) -> Unit {
  encoder.array(value.patterns, encode_pattern)
  encode_expr(encoder, value.source)
  encoder.optional(value.filter, encode_expr)
  encode_expr(encoder, value.body)
  encode_meta(encoder, value.meta)
}

///|
/// 读取列表推导表达式。
pub fn decode_list_comprehension_expr(
  decoder : Decoder,
) -> @ast.ListComprehensionExpr {
  let patterns = decoder.array(decode_pattern)
  let source = decode_expr(decoder)
  let filter = decoder.optional(decode_expr)
  let body = decode_expr(decoder)
  { patterns, source, filter, body, meta: decode_meta(decoder) }
}

///|
/// 写入数组展开元素。
pub fn encode_array_spread_elem(
  encoder : Encoder,
  value : @ast.ArraySpreadElem,
) -> Unit {
  match value {
    @ast.ArraySpreadElem::Item(inner) => {
      encoder.byte(0)
      encode_expr(encoder, inner)
    }
    @ast.ArraySpreadElem::Spread(inner) => {
      encoder.byte(1)
      encode_expr(encoder, inner)
    }
  }
}

///|
/// 读取数组展开元素。
pub fn decode_array_spread_elem(decoder : Decoder) -> @ast.ArraySpreadElem {
  if decoder.byte() == 0 {
    @ast.ArraySpreadElem::Item(decode_expr(decoder))
  } else {
    @ast.ArraySpreadElem::Spread(decode_expr(decoder))
  }
}

///|
/// 写入数组展开字面量。
pub fn encode_array_spread_literal(
  encoder : Encoder,
  value : @ast.ArraySpreadLiteral,
) -> Unit {
  encoder.array(value.elements, encode_array_spread_elem)
  encoder.boolean(value.is_fixed)
  encode_meta(encoder, value.meta)
}

///|
/// 读取数组展开字面量。
pub fn decode_array_spread_literal(decoder : Decoder) -> @ast.ArraySpreadLiteral {
  let elements = decoder.array(decode_array_spread_elem)
  let is_fixed = decoder.boolean()
  { elements, is_fixed, meta: decode_meta(decoder) }
}

///|
/// 写入正则绑定。
pub fn encode_regex_binding(encoder : Encoder, value : @ast.RegexBinding) -> Unit {
  encoder.string(value.label)
  encoder.optional(value.binder, (item_encoder, item) => item_encoder.string(item))
  encoder.int(value.group_index)
  encode_meta(encoder, value.meta)
}

///|
/// 读取正则绑定。
pub fn decode_regex_binding(decoder : Decoder) -> @ast.RegexBinding {
  let label = decoder.string()
  let binder = decoder.optional((inner) => inner.string())
  let group_index = decoder.int()
  { label, binder, group_index, meta: decode_meta(decoder) }
}

///|
/// 写入正则匹配表达式。
pub fn encode_regex_match_expr(
  encoder : Encoder,
  value : @ast.RegexMatchExpr,
) -> Unit {
  encode_expr(encoder, value.expr)
  encoder.string(value.pattern)
  encoder.array(value.bindings, encode_regex_binding)
  encode_meta(encoder, value.meta)
}

///|
/// 读取正则匹配表达式。
pub fn decode_regex_match_expr(decoder : Decoder) -> @ast.RegexMatchExpr {
  let expr = decode_expr(decoder)
  let pattern = decoder.string()
  let bindings = decoder.array(decode_regex_binding)
  { expr, pattern, bindings, meta: decode_meta(decoder) }
}

///|
/// 写入词法扫描捕获绑定。
pub fn encode_regex_capture_binding(
  encoder : Encoder,
  value : @ast.RegexCaptureBinding,
) -> Unit {
  encoder.string(value.name)
  encoder.string(value.pattern)
  encoder.int(value.group_index)
  encode_meta(encoder, value.meta)
}

///|
/// 读取词法扫描捕获绑定。
pub fn decode_regex_capture_binding(
  decoder : Decoder,
) -> @ast.RegexCaptureBinding {
  let name = decoder.string()
  let pattern = decoder.string()
  let group_index = decoder.int()
  { name, pattern, group_index, meta: decode_meta(decoder) }
}

///|
/// 写入词法扫描分支。
pub fn encode_lex_match_case(encoder : Encoder, value : @ast.LexMatchCase) -> Unit {
  encoder.optional(value.pattern, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.after_name, (item_encoder, item) => item_encoder.string(item))
  encoder.array(value.captures, encode_regex_capture_binding)
  encode_expr(encoder, value.body)
  encode_meta(encoder, value.meta)
}

///|
/// 读取词法扫描分支。
pub fn decode_lex_match_case(decoder : Decoder) -> @ast.LexMatchCase {
  let pattern = decoder.optional((inner) => inner.string())
  let after_name = decoder.optional((inner) => inner.string())
  let captures = decoder.array(decode_regex_capture_binding)
  let body = decode_expr(decoder)
  { pattern, after_name, captures, body, meta: decode_meta(decoder) }
}

///|
/// 写入词法扫描表达式。
pub fn encode_lex_match_expr(encoder : Encoder, value : @ast.LexMatchExpr) -> Unit {
  encode_expr(encoder, value.subject)
  encoder.array(value.cases, encode_lex_match_case)
  encoder.boolean(value.streaming)
  encode_meta(encoder, value.meta)
}

///|
/// 读取词法扫描表达式。
pub fn decode_lex_match_expr(decoder : Decoder) -> @ast.LexMatchExpr {
  let subject = decode_expr(decoder)
  let cases = decoder.array(decode_lex_match_case)
  let streaming = decoder.boolean()
  { subject, cases, streaming, meta: decode_meta(decoder) }
}

///|
/// 写入状态循环绑定。
pub fn encode_loop_binding(encoder : Encoder, value : @ast.LoopBinding) -> Unit {
  encoder.string(value.name)
  encoder.optional(value.type_expr, encode_type_expr)
  encode_expr(encoder, value.init)
  encode_meta(encoder, value.meta)
}

///|
/// 读取状态循环绑定。
pub fn decode_loop_binding(decoder : Decoder) -> @ast.LoopBinding {
  let name = decoder.string()
  let type_expr = decoder.optional(decode_type_expr)
  let init = decode_expr(decoder)
  { name, type_expr, init, meta: decode_meta(decoder) }
}

///|
/// 写入状态循环步进。
pub fn encode_loop_step(encoder : Encoder, value : @ast.LoopStep) -> Unit {
  encoder.string(value.name)
  encode_expr(encoder, value.value)
  encode_meta(encoder, value.meta)
}

///|
/// 读取状态循环步进。
pub fn decode_loop_step(decoder : Decoder) -> @ast.LoopStep {
  let name = decoder.string()
  let value = decode_expr(decoder)
  { name, value, meta: decode_meta(decoder) }
}

///|
/// 写入状态循环表达式。
pub fn encode_for_loop_expr(encoder : Encoder, value : @ast.ForLoopExpr) -> Unit {
  encoder.array(value.bindings, encode_loop_binding)
  encoder.optional(value.condition, encode_expr)
  encoder.array(value.steps, encode_loop_step)
  encode_block(encoder, value.body)
  encoder.optional(value.else_block, encode_block)
  encoder.optional(value.label, (item_encoder, item) => item_encoder.string(item))
  encode_meta(encoder, value.meta)
}

///|
/// 读取状态循环表达式。
pub fn decode_for_loop_expr(decoder : Decoder) -> @ast.ForLoopExpr {
  let bindings = decoder.array(decode_loop_binding)
  let condition = decoder.optional(decode_expr)
  let steps = decoder.array(decode_loop_step)
  let body = decode_block(decoder)
  let else_block = decoder.optional(decode_block)
  let label = decoder.optional((inner) => inner.string())
  { bindings, condition, steps, body, else_block, label, meta: decode_meta(decoder) }
}

///|
/// 写入折叠循环累加器。
pub fn encode_loop_accumulator(
  encoder : Encoder,
  value : @ast.LoopAccumulator,
) -> Unit {
  encoder.string(value.name)
  encode_expr(encoder, value.init)
  encode_meta(encoder, value.meta)
}

///|
/// 读取折叠循环累加器。
pub fn decode_loop_accumulator(decoder : Decoder) -> @ast.LoopAccumulator {
  let name = decoder.string()
  let init = decode_expr(decoder)
  { name, init, meta: decode_meta(decoder) }
}

///|
/// 写入折叠循环表达式。
pub fn encode_fold_loop_expr(encoder : Encoder, value : @ast.FoldLoopExpr) -> Unit {
  encode_pattern(encoder, value.pattern)
  encode_expr(encoder, value.source)
  encoder.array(value.accumulators, encode_loop_accumulator)
  encoder.array(value.steps, encode_loop_step)
  encode_block(encoder, value.body)
  encoder.optional(value.else_block, encode_block)
  encoder.boolean(value.indexed)
  encode_meta(encoder, value.meta)
}

///|
/// 读取折叠循环表达式。
pub fn decode_fold_loop_expr(decoder : Decoder) -> @ast.FoldLoopExpr {
  let pattern = decode_pattern(decoder)
  let source = decode_expr(decoder)
  let accumulators = decoder.array(decode_loop_accumulator)
  let steps = decoder.array(decode_loop_step)
  let body = decode_block(decoder)
  let else_block = decoder.optional(decode_block)
  let indexed = decoder.boolean()
  { pattern, source, accumulators, steps, body, else_block, indexed, meta: decode_meta(decoder) }
}

///|
/// 写入表达式种类。
pub fn encode_expr_kind(encoder : Encoder, value : @ast.ExprKind) -> Unit {
  match value {
    @ast.ExprKind::Literal(inner) => {
      encoder.byte(0)
      encode_literal(encoder, inner)
    }
    @ast.ExprKind::StringInterp(inner) => {
      encoder.byte(1)
      encode_string_interp_expr(encoder, inner)
    }
    @ast.ExprKind::Var(name) => {
      encoder.byte(2)
      encoder.string(name)
    }
    @ast.ExprKind::PackageRef(name) => {
      encoder.byte(3)
      encoder.string(name)
    }
    @ast.ExprKind::Binary(inner) => {
      encoder.byte(4)
      encode_binary_expr(encoder, inner)
    }
    @ast.ExprKind::Unary(inner) => {
      encoder.byte(5)
      encode_unary_expr(encoder, inner)
    }
    @ast.ExprKind::Call(inner) => {
      encoder.byte(6)
      encode_call_expr(encoder, inner)
    }
    @ast.ExprKind::Member(inner) => {
      encoder.byte(7)
      encode_member_expr(encoder, inner)
    }
    @ast.ExprKind::Index(inner) => {
      encoder.byte(8)
      encode_index_expr(encoder, inner)
    }
    @ast.ExprKind::Slice(inner) => {
      encoder.byte(9)
      encode_slice_expr(encoder, inner)
    }
    @ast.ExprKind::ArrayLiteral(inner) => {
      encoder.byte(10)
      encode_array_literal(encoder, inner)
    }
    @ast.ExprKind::MapLiteral(inner) => {
      encoder.byte(11)
      encode_map_literal(encoder, inner)
    }
    @ast.ExprKind::StructLiteral(inner) => {
      encoder.byte(12)
      encode_struct_literal(encoder, inner)
    }
    @ast.ExprKind::MatchExpr(inner) => {
      encoder.byte(13)
      encode_match_expr(encoder, inner)
    }
    @ast.ExprKind::IfExpr(inner) => {
      encoder.byte(14)
      encode_if_expr(encoder, inner)
    }
    @ast.ExprKind::BlockExpr(inner) => {
      encoder.byte(15)
      encode_block(encoder, inner)
    }
    @ast.ExprKind::Closure(inner) => {
      encoder.byte(16)
      encode_closure_expr(encoder, inner)
    }
    @ast.ExprKind::Tuple(items) => {
      encoder.byte(17)
      encoder.array(items, encode_expr)
    }
    @ast.ExprKind::Range(inner) => {
      encoder.byte(18)
      encode_range_expr(encoder, inner)
    }
    @ast.ExprKind::Propagate(inner) => {
      encoder.byte(19)
      encode_propagate_expr(encoder, inner)
    }
    @ast.ExprKind::TryExpr(inner) => {
      encoder.byte(20)
      encode_try_expr(encoder, inner)
    }
    @ast.ExprKind::IsExpr(inner) => {
      encoder.byte(21)
      encode_is_expr(encoder, inner)
    }
    @ast.ExprKind::Constraint(inner) => {
      encoder.byte(22)
      encode_constraint_expr(encoder, inner)
    }
    @ast.ExprKind::EnumLiteral(inner) => {
      encoder.byte(23)
      encode_enum_literal_expr(encoder, inner)
    }
    @ast.ExprKind::FunctionRef(inner) => {
      encoder.byte(24)
      encode_expr(encoder, inner)
    }
    @ast.ExprKind::Conversion(inner) => {
      encoder.byte(25)
      encode_conversion_expr(encoder, inner)
    }
    @ast.ExprKind::ListComprehension(inner) => {
      encoder.byte(26)
      encode_list_comprehension_expr(encoder, inner)
    }
    @ast.ExprKind::ArraySpreadLiteral(inner) => {
      encoder.byte(27)
      encode_array_spread_literal(encoder, inner)
    }
    @ast.ExprKind::RegexLiteral(text) => {
      encoder.byte(28)
      encoder.string(text)
    }
    @ast.ExprKind::RegexMatch(inner) => {
      encoder.byte(29)
      encode_regex_match_expr(encoder, inner)
    }
    @ast.ExprKind::LexMatch(inner) => {
      encoder.byte(30)
      encode_lex_match_expr(encoder, inner)
    }
    @ast.ExprKind::IterLiteral(items) => {
      encoder.byte(31)
      encoder.array(items, encode_expr)
    }
    @ast.ExprKind::FoldLoop(inner) => {
      encoder.byte(32)
      encode_fold_loop_expr(encoder, inner)
    }
    @ast.ExprKind::ForLoop(inner) => {
      encoder.byte(33)
      encode_for_loop_expr(encoder, inner)
    }
  }
}

///|
/// 读取表达式种类。
pub fn decode_expr_kind(decoder : Decoder) -> @ast.ExprKind {
  match decoder.byte() {
    0 => @ast.ExprKind::Literal(decode_literal(decoder))
    1 => @ast.ExprKind::StringInterp(decode_string_interp_expr(decoder))
    2 => @ast.ExprKind::Var(decoder.string())
    3 => @ast.ExprKind::PackageRef(decoder.string())
    4 => @ast.ExprKind::Binary(decode_binary_expr(decoder))
    5 => @ast.ExprKind::Unary(decode_unary_expr(decoder))
    6 => @ast.ExprKind::Call(decode_call_expr(decoder))
    7 => @ast.ExprKind::Member(decode_member_expr(decoder))
    8 => @ast.ExprKind::Index(decode_index_expr(decoder))
    9 => @ast.ExprKind::Slice(decode_slice_expr(decoder))
    10 => @ast.ExprKind::ArrayLiteral(decode_array_literal(decoder))
    11 => @ast.ExprKind::MapLiteral(decode_map_literal(decoder))
    12 => @ast.ExprKind::StructLiteral(decode_struct_literal(decoder))
    13 => @ast.ExprKind::MatchExpr(decode_match_expr(decoder))
    14 => @ast.ExprKind::IfExpr(decode_if_expr(decoder))
    15 => @ast.ExprKind::BlockExpr(decode_block(decoder))
    16 => @ast.ExprKind::Closure(decode_closure_expr(decoder))
    17 => @ast.ExprKind::Tuple(decoder.array(decode_expr))
    18 => @ast.ExprKind::Range(decode_range_expr(decoder))
    19 => @ast.ExprKind::Propagate(decode_propagate_expr(decoder))
    20 => @ast.ExprKind::TryExpr(decode_try_expr(decoder))
    21 => @ast.ExprKind::IsExpr(decode_is_expr(decoder))
    22 => @ast.ExprKind::Constraint(decode_constraint_expr(decoder))
    23 => @ast.ExprKind::EnumLiteral(decode_enum_literal_expr(decoder))
    24 => @ast.ExprKind::FunctionRef(decode_expr(decoder))
    25 => @ast.ExprKind::Conversion(decode_conversion_expr(decoder))
    26 => @ast.ExprKind::ListComprehension(decode_list_comprehension_expr(decoder))
    27 => @ast.ExprKind::ArraySpreadLiteral(decode_array_spread_literal(decoder))
    28 => @ast.ExprKind::RegexLiteral(decoder.string())
    29 => @ast.ExprKind::RegexMatch(decode_regex_match_expr(decoder))
    30 => @ast.ExprKind::LexMatch(decode_lex_match_expr(decoder))
    31 => @ast.ExprKind::IterLiteral(decoder.array(decode_expr))
    32 => @ast.ExprKind::FoldLoop(decode_fold_loop_expr(decoder))
    _ => @ast.ExprKind::ForLoop(decode_for_loop_expr(decoder))
  }
}
