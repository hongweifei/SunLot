// 编译缓存 · 职责：统一语法树的编解码。
//
// 语法树是源码的纯函数，但解析代价不可忽略，因此与语义产物一并写入缓存。

///|
/// 写入字面量。
pub fn encode_literal(encoder : Encoder, value : @ast.Literal) -> Unit {
  match value {
    @ast.Literal::Unit => encoder.byte(0)
    @ast.Literal::Bool(inner) => {
      encoder.byte(1)
      encoder.boolean(inner)
    }
    @ast.Literal::Int(inner) => {
      encoder.byte(2)
      encoder.int(inner)
    }
    @ast.Literal::UInt(inner) => {
      encoder.byte(3)
      encoder.int(inner)
    }
    @ast.Literal::Byte(inner) => {
      encoder.byte(4)
      encoder.int(inner)
    }
    @ast.Literal::Int64(inner) => {
      encoder.byte(5)
      encoder.int64(inner)
    }
    @ast.Literal::UInt64(inner) => {
      encoder.byte(6)
      encoder.uint64(inner)
    }
    @ast.Literal::Float(inner) => {
      encoder.byte(7)
      encoder.double(inner)
    }
    @ast.Literal::Char(inner) => {
      encoder.byte(8)
      encoder.char(inner)
    }
    @ast.Literal::String(inner) => {
      encoder.byte(9)
      encoder.string(inner)
    }
    @ast.Literal::Bytes(inner) => {
      encoder.byte(10)
      encoder.string(inner)
    }
    @ast.Literal::BigInt(inner) => {
      encoder.byte(11)
      encoder.string(inner)
    }
  }
}

///|
/// 读取字面量。
pub fn decode_literal(decoder : Decoder) -> @ast.Literal {
  match decoder.byte() {
    0 => @ast.Literal::Unit
    1 => @ast.Literal::Bool(decoder.boolean())
    2 => @ast.Literal::Int(decoder.int())
    3 => @ast.Literal::UInt(decoder.int())
    4 => @ast.Literal::Byte(decoder.int())
    5 => @ast.Literal::Int64(decoder.int64())
    6 => @ast.Literal::UInt64(decoder.uint64())
    7 => @ast.Literal::Float(decoder.double())
    8 => @ast.Literal::Char(decoder.char())
    9 => @ast.Literal::String(decoder.string())
    10 => @ast.Literal::Bytes(decoder.string())
    _ => @ast.Literal::BigInt(decoder.string())
  }
}

///|
/// 写入二元运算符。
pub fn encode_binary_op(encoder : Encoder, value : @ast.BinaryOp) -> Unit {
  let tag = match value {
    @ast.BinaryOp::Add => 0
    @ast.BinaryOp::Sub => 1
    @ast.BinaryOp::Mul => 2
    @ast.BinaryOp::Div => 3
    @ast.BinaryOp::Mod => 4
    @ast.BinaryOp::Eq => 5
    @ast.BinaryOp::Ne => 6
    @ast.BinaryOp::Lt => 7
    @ast.BinaryOp::Le => 8
    @ast.BinaryOp::Gt => 9
    @ast.BinaryOp::Ge => 10
    @ast.BinaryOp::And => 11
    @ast.BinaryOp::Or => 12
    @ast.BinaryOp::BitAnd => 13
    @ast.BinaryOp::BitOr => 14
    @ast.BinaryOp::BitXor => 15
    @ast.BinaryOp::Shl => 16
    @ast.BinaryOp::Shr => 17
  }
  encoder.byte(tag)
}

///|
/// 读取二元运算符。
pub fn decode_binary_op(decoder : Decoder) -> @ast.BinaryOp {
  match decoder.byte() {
    0 => @ast.BinaryOp::Add
    1 => @ast.BinaryOp::Sub
    2 => @ast.BinaryOp::Mul
    3 => @ast.BinaryOp::Div
    4 => @ast.BinaryOp::Mod
    5 => @ast.BinaryOp::Eq
    6 => @ast.BinaryOp::Ne
    7 => @ast.BinaryOp::Lt
    8 => @ast.BinaryOp::Le
    9 => @ast.BinaryOp::Gt
    10 => @ast.BinaryOp::Ge
    11 => @ast.BinaryOp::And
    12 => @ast.BinaryOp::Or
    13 => @ast.BinaryOp::BitAnd
    14 => @ast.BinaryOp::BitOr
    15 => @ast.BinaryOp::BitXor
    16 => @ast.BinaryOp::Shl
    _ => @ast.BinaryOp::Shr
  }
}

///|
/// 写入一元运算符。
pub fn encode_unary_op(encoder : Encoder, value : @ast.UnaryOp) -> Unit {
  let tag = match value {
    @ast.UnaryOp::Neg => 0
    @ast.UnaryOp::Pos => 1
    @ast.UnaryOp::Not => 2
    @ast.UnaryOp::BitNot => 3
  }
  encoder.byte(tag)
}

///|
/// 读取一元运算符。
pub fn decode_unary_op(decoder : Decoder) -> @ast.UnaryOp {
  match decoder.byte() {
    0 => @ast.UnaryOp::Neg
    1 => @ast.UnaryOp::Pos
    2 => @ast.UnaryOp::Not
    _ => @ast.UnaryOp::BitNot
  }
}

///|
/// 写入赋值运算符。
pub fn encode_assign_op(encoder : Encoder, value : @ast.AssignOp) -> Unit {
  let tag = match value {
    @ast.AssignOp::Assign => 0
    @ast.AssignOp::AddAssign => 1
    @ast.AssignOp::SubAssign => 2
    @ast.AssignOp::MulAssign => 3
    @ast.AssignOp::DivAssign => 4
    @ast.AssignOp::ModAssign => 5
    @ast.AssignOp::BitAndAssign => 6
    @ast.AssignOp::BitOrAssign => 7
    @ast.AssignOp::BitXorAssign => 8
    @ast.AssignOp::ShlAssign => 9
    @ast.AssignOp::ShrAssign => 10
  }
  encoder.byte(tag)
}

///|
/// 读取赋值运算符。
pub fn decode_assign_op(decoder : Decoder) -> @ast.AssignOp {
  match decoder.byte() {
    0 => @ast.AssignOp::Assign
    1 => @ast.AssignOp::AddAssign
    2 => @ast.AssignOp::SubAssign
    3 => @ast.AssignOp::MulAssign
    4 => @ast.AssignOp::DivAssign
    5 => @ast.AssignOp::ModAssign
    6 => @ast.AssignOp::BitAndAssign
    7 => @ast.AssignOp::BitOrAssign
    8 => @ast.AssignOp::BitXorAssign
    9 => @ast.AssignOp::ShlAssign
    _ => @ast.AssignOp::ShrAssign
  }
}

///|
/// 写入范围包含性。
pub fn encode_range_kind(encoder : Encoder, value : @ast.RangeKind) -> Unit {
  let tag = match value {
    @ast.RangeKind::Exclusive => 0
    @ast.RangeKind::Inclusive => 1
    @ast.RangeKind::ReverseExclusive => 2
    @ast.RangeKind::ReverseInclusive => 3
  }
  encoder.byte(tag)
}

///|
/// 读取范围包含性。
pub fn decode_range_kind(decoder : Decoder) -> @ast.RangeKind {
  match decoder.byte() {
    0 => @ast.RangeKind::Exclusive
    1 => @ast.RangeKind::Inclusive
    2 => @ast.RangeKind::ReverseExclusive
    _ => @ast.RangeKind::ReverseInclusive
  }
}

///|
/// 写入错误传播方式。
pub fn encode_propagate_mode(encoder : Encoder, value : @ast.PropagateMode) -> Unit {
  match value {
    @ast.PropagateMode::Propagate => encoder.byte(0)
    @ast.PropagateMode::Panic => encoder.byte(1)
  }
}

///|
/// 读取错误传播方式。
pub fn decode_propagate_mode(decoder : Decoder) -> @ast.PropagateMode {
  if decoder.byte() == 0 {
    @ast.PropagateMode::Propagate
  } else {
    @ast.PropagateMode::Panic
  }
}

///|
/// 写入调用句式。
pub fn encode_call_style(encoder : Encoder, value : @ast.CallStyle) -> Unit {
  let tag = match value {
    @ast.CallStyle::Direct => 0
    @ast.CallStyle::Patient => 1
    @ast.CallStyle::Evaluation => 2
    @ast.CallStyle::Instrument => 3
    @ast.CallStyle::VerbObject => 4
    @ast.CallStyle::Method => 5
    @ast.CallStyle::Constructor => 6
  }
  encoder.byte(tag)
}

///|
/// 读取调用句式。
pub fn decode_call_style(decoder : Decoder) -> @ast.CallStyle {
  match decoder.byte() {
    0 => @ast.CallStyle::Direct
    1 => @ast.CallStyle::Patient
    2 => @ast.CallStyle::Evaluation
    3 => @ast.CallStyle::Instrument
    4 => @ast.CallStyle::VerbObject
    5 => @ast.CallStyle::Method
    _ => @ast.CallStyle::Constructor
  }
}

///|
/// 写入参数传入方式。
pub fn encode_param_kind(encoder : Encoder, value : @ast.ParamKind) -> Unit {
  let tag = match value {
    @ast.ParamKind::Positional => 0
    @ast.ParamKind::Labelled => 1
    @ast.ParamKind::Default => 2
    @ast.ParamKind::Optional => 3
  }
  encoder.byte(tag)
}

///|
/// 读取参数传入方式。
pub fn decode_param_kind(decoder : Decoder) -> @ast.ParamKind {
  match decoder.byte() {
    0 => @ast.ParamKind::Positional
    1 => @ast.ParamKind::Labelled
    2 => @ast.ParamKind::Default
    _ => @ast.ParamKind::Optional
  }
}

///|
/// 写入函数声明种类。
pub fn encode_function_kind(encoder : Encoder, value : @ast.FunctionKind) -> Unit {
  let tag = match value {
    @ast.FunctionKind::Normal => 0
    @ast.FunctionKind::Main => 1
    @ast.FunctionKind::Init => 2
    @ast.FunctionKind::Extern => 3
  }
  encoder.byte(tag)
}

///|
/// 读取函数声明种类。
pub fn decode_function_kind(decoder : Decoder) -> @ast.FunctionKind {
  match decoder.byte() {
    0 => @ast.FunctionKind::Normal
    1 => @ast.FunctionKind::Main
    2 => @ast.FunctionKind::Init
    _ => @ast.FunctionKind::Extern
  }
}

///|
/// 写入引入种类。
pub fn encode_import_kind(encoder : Encoder, value : @ast.ImportKind) -> Unit {
  let tag = match value {
    @ast.ImportKind::Normal => 0
    @ast.ImportKind::Test => 1
    @ast.ImportKind::WbTest => 2
  }
  encoder.byte(tag)
}

///|
/// 读取引入种类。
pub fn decode_import_kind(decoder : Decoder) -> @ast.ImportKind {
  match decoder.byte() {
    0 => @ast.ImportKind::Normal
    1 => @ast.ImportKind::Test
    _ => @ast.ImportKind::WbTest
  }
}

///|
/// 写入清理语句种类。
pub fn encode_cleanup_kind(encoder : Encoder, value : @ast.CleanupKind) -> Unit {
  let tag = match value {
    @ast.CleanupKind::Defer => 0
    @ast.CleanupKind::ErrDefer => 1
    @ast.CleanupKind::Cleanup => 2
  }
  encoder.byte(tag)
}

///|
/// 读取清理语句种类。
pub fn decode_cleanup_kind(decoder : Decoder) -> @ast.CleanupKind {
  match decoder.byte() {
    0 => @ast.CleanupKind::Defer
    1 => @ast.CleanupKind::ErrDefer
    _ => @ast.CleanupKind::Cleanup
  }
}

///|
/// 写入类型表达式。
pub fn encode_type_expr(encoder : Encoder, value : @ast.TypeExpr) -> Unit {
  encode_type_kind(encoder, value.kind)
  encode_meta(encoder, value.meta)
}

///|
/// 读取类型表达式。
pub fn decode_type_expr(decoder : Decoder) -> @ast.TypeExpr {
  let kind = decode_type_kind(decoder)
  { kind, meta: decode_meta(decoder) }
}

///|
/// 写入类型表达式种类。
pub fn encode_type_kind(encoder : Encoder, value : @ast.TypeKind) -> Unit {
  match value {
    @ast.TypeKind::Named(name, alias, args) => {
      encoder.byte(0)
      encoder.string(name)
      encoder.optional(alias, (item_encoder, item) => item_encoder.string(item))
      encoder.array(args, encode_type_expr)
    }
    @ast.TypeKind::Tuple(items) => {
      encoder.byte(1)
      encoder.array(items, encode_type_expr)
    }
    @ast.TypeKind::Function(params, ret, effect) => {
      encoder.byte(2)
      encoder.array(params, encode_type_expr)
      encoder.optional(ret, encode_type_expr)
      encoder.optional(effect, encode_effect_spec)
    }
    @ast.TypeKind::Array(inner) => {
      encoder.byte(3)
      encode_type_expr(encoder, inner)
    }
    @ast.TypeKind::FixedArray(inner) => {
      encoder.byte(4)
      encode_type_expr(encoder, inner)
    }
    @ast.TypeKind::Map(key, value_ty) => {
      encoder.byte(5)
      encode_type_expr(encoder, key)
      encode_type_expr(encoder, value_ty)
    }
    @ast.TypeKind::Option(inner) => {
      encoder.byte(6)
      encode_type_expr(encoder, inner)
    }
    @ast.TypeKind::Result(ok, err) => {
      encoder.byte(7)
      encode_type_expr(encoder, ok)
      encode_type_expr(encoder, err)
    }
    @ast.TypeKind::Ref(inner) => {
      encoder.byte(8)
      encode_type_expr(encoder, inner)
    }
    @ast.TypeKind::Unit => encoder.byte(9)
    @ast.TypeKind::Infer => encoder.byte(10)
    @ast.TypeKind::SelfType => encoder.byte(11)
  }
}

///|
/// 读取类型表达式种类。
pub fn decode_type_kind(decoder : Decoder) -> @ast.TypeKind {
  match decoder.byte() {
    0 => {
      let name = decoder.string()
      let alias = decoder.optional((inner) => inner.string())
      @ast.TypeKind::Named(name, alias, decoder.array(decode_type_expr))
    }
    1 => @ast.TypeKind::Tuple(decoder.array(decode_type_expr))
    2 => {
      let params = decoder.array(decode_type_expr)
      let ret = decoder.optional(decode_type_expr)
      @ast.TypeKind::Function(params, ret, decoder.optional(decode_effect_spec))
    }
    3 => @ast.TypeKind::Array(decode_type_expr(decoder))
    4 => @ast.TypeKind::FixedArray(decode_type_expr(decoder))
    5 => {
      let key = decode_type_expr(decoder)
      @ast.TypeKind::Map(key, decode_type_expr(decoder))
    }
    6 => @ast.TypeKind::Option(decode_type_expr(decoder))
    7 => {
      let ok = decode_type_expr(decoder)
      @ast.TypeKind::Result(ok, decode_type_expr(decoder))
    }
    8 => @ast.TypeKind::Ref(decode_type_expr(decoder))
    9 => @ast.TypeKind::Unit
    10 => @ast.TypeKind::Infer
    _ => @ast.TypeKind::SelfType
  }
}

///|
/// 写入函数错误效应标注。
pub fn encode_effect_spec(encoder : Encoder, value : @ast.EffectSpec) -> Unit {
  match value {
    @ast.EffectSpec::NoRaise => encoder.byte(0)
    @ast.EffectSpec::RaiseAny => encoder.byte(1)
    @ast.EffectSpec::RaisePolymorphic => encoder.byte(2)
    @ast.EffectSpec::RaiseTypes(items) => {
      encoder.byte(3)
      encoder.array(items, encode_type_expr)
    }
  }
}

///|
/// 读取函数错误效应标注。
pub fn decode_effect_spec(decoder : Decoder) -> @ast.EffectSpec {
  match decoder.byte() {
    0 => @ast.EffectSpec::NoRaise
    1 => @ast.EffectSpec::RaiseAny
    2 => @ast.EffectSpec::RaisePolymorphic
    _ => @ast.EffectSpec::RaiseTypes(decoder.array(decode_type_expr))
  }
}

///|
/// 写入类型参数。
pub fn encode_type_param(encoder : Encoder, value : @ast.TypeParam) -> Unit {
  encoder.string(value.name)
  encoder.array(value.constraints, encode_type_expr)
  encode_meta(encoder, value.meta)
}

///|
/// 读取类型参数。
pub fn decode_type_param(decoder : Decoder) -> @ast.TypeParam {
  let name = decoder.string()
  let constraints = decoder.array(decode_type_expr)
  { name, constraints, meta: decode_meta(decoder) }
}

///|
/// 写入模式。
pub fn encode_pattern(encoder : Encoder, value : @ast.Pattern) -> Unit {
  encode_pattern_kind(encoder, value.kind)
  encode_meta(encoder, value.meta)
}

///|
/// 读取模式。
pub fn decode_pattern(decoder : Decoder) -> @ast.Pattern {
  let kind = decode_pattern_kind(decoder)
  { kind, meta: decode_meta(decoder) }
}

///|
/// 写入字段模式。
pub fn encode_field_pattern(encoder : Encoder, value : @ast.FieldPattern) -> Unit {
  encoder.string(value.name)
  encoder.optional(value.pattern, encode_pattern)
  encoder.boolean(value.is_pun)
  encode_meta(encoder, value.meta)
}

///|
/// 读取字段模式。
pub fn decode_field_pattern(decoder : Decoder) -> @ast.FieldPattern {
  let name = decoder.string()
  let pattern = decoder.optional(decode_pattern)
  let is_pun = decoder.boolean()
  { name, pattern, is_pun, meta: decode_meta(decoder) }
}

///|
/// 写入映射模式元素。
pub fn encode_map_pattern_elem(
  encoder : Encoder,
  value : @ast.MapPatternElem,
) -> Unit {
  encode_literal(encoder, value.key)
  encode_pattern(encoder, value.pattern)
  encode_meta(encoder, value.meta)
}

///|
/// 读取映射模式元素。
pub fn decode_map_pattern_elem(decoder : Decoder) -> @ast.MapPatternElem {
  let key = decode_literal(decoder)
  let pattern = decode_pattern(decoder)
  { key, pattern, meta: decode_meta(decoder) }
}

///|
/// 写入模式附带绑定。
pub fn encode_pattern_with_binding(
  encoder : Encoder,
  value : @ast.PatternWithBinding,
) -> Unit {
  encoder.string(value.name)
  encode_expr(encoder, value.value)
  encode_meta(encoder, value.meta)
}

///|
/// 读取模式附带绑定。
pub fn decode_pattern_with_binding(decoder : Decoder) -> @ast.PatternWithBinding {
  let name = decoder.string()
  let value = decode_expr(decoder)
  { name, value, meta: decode_meta(decoder) }
}

///|
/// 写入模式种类。
pub fn encode_pattern_kind(encoder : Encoder, value : @ast.PatternKind) -> Unit {
  match value {
    @ast.PatternKind::Wildcard => encoder.byte(0)
    @ast.PatternKind::Var(name) => {
      encoder.byte(1)
      encoder.string(name)
    }
    @ast.PatternKind::Literal(inner) => {
      encoder.byte(2)
      encode_literal(encoder, inner)
    }
    @ast.PatternKind::Constructor(name, alias, args) => {
      encoder.byte(3)
      encoder.string(name)
      encoder.optional(alias, (item_encoder, item) => item_encoder.string(item))
      encoder.array(args, encode_pattern)
    }
    @ast.PatternKind::ConstructorFields(name, alias, fields) => {
      encoder.byte(4)
      encoder.string(name)
      encoder.optional(alias, (item_encoder, item) => item_encoder.string(item))
      encoder.array(fields, encode_field_pattern)
    }
    @ast.PatternKind::ConstructorFieldsOpen(name, alias, fields) => {
      encoder.byte(5)
      encoder.string(name)
      encoder.optional(alias, (item_encoder, item) => item_encoder.string(item))
      encoder.array(fields, encode_field_pattern)
    }
    @ast.PatternKind::RecordTyped(name, fields) => {
      encoder.byte(6)
      encoder.string(name)
      encoder.array(fields, encode_field_pattern)
    }
    @ast.PatternKind::Tuple(items) => {
      encoder.byte(7)
      encoder.array(items, encode_pattern)
    }
    @ast.PatternKind::Array(items, open) => {
      encoder.byte(8)
      encoder.array(items, encode_pattern)
      encoder.boolean(open)
    }
    @ast.PatternKind::ArrayRest(head, tail, name) => {
      encoder.byte(9)
      encoder.array(head, encode_pattern)
      encoder.array(tail, encode_pattern)
      encoder.optional(name, (item_encoder, item) => item_encoder.string(item))
    }
    @ast.PatternKind::BitString(name, inner) => {
      encoder.byte(10)
      encoder.string(name)
      encode_pattern(encoder, inner)
    }
    @ast.PatternKind::Record(fields, open) => {
      encoder.byte(11)
      encoder.array(fields, encode_field_pattern)
      encoder.boolean(open)
    }
    @ast.PatternKind::Map(items, open) => {
      encoder.byte(12)
      encoder.array(items, encode_map_pattern_elem)
      encoder.boolean(open)
    }
    @ast.PatternKind::Range(start, end, kind) => {
      encoder.byte(13)
      encoder.optional(start, encode_expr)
      encoder.optional(end, encode_expr)
      encode_range_kind(encoder, kind)
    }
    @ast.PatternKind::Or(left, right) => {
      encoder.byte(14)
      encode_pattern(encoder, left)
      encode_pattern(encoder, right)
    }
    @ast.PatternKind::As(inner, name) => {
      encoder.byte(15)
      encode_pattern(encoder, inner)
      encoder.string(name)
    }
    @ast.PatternKind::Typed(inner, ty) => {
      encoder.byte(16)
      encode_pattern(encoder, inner)
      encode_type_expr(encoder, ty)
    }
    @ast.PatternKind::With(inner, bindings) => {
      encoder.byte(17)
      encode_pattern(encoder, inner)
      encoder.array(bindings, encode_pattern_with_binding)
    }
  }
}

///|
/// 读取模式种类。
pub fn decode_pattern_kind(decoder : Decoder) -> @ast.PatternKind {
  match decoder.byte() {
    0 => @ast.PatternKind::Wildcard
    1 => @ast.PatternKind::Var(decoder.string())
    2 => @ast.PatternKind::Literal(decode_literal(decoder))
    3 => {
      let name = decoder.string()
      let alias = decoder.optional((inner) => inner.string())
      @ast.PatternKind::Constructor(name, alias, decoder.array(decode_pattern))
    }
    4 => {
      let name = decoder.string()
      let alias = decoder.optional((inner) => inner.string())
      @ast.PatternKind::ConstructorFields(name, alias, decoder.array(decode_field_pattern))
    }
    5 => {
      let name = decoder.string()
      let alias = decoder.optional((inner) => inner.string())
      @ast.PatternKind::ConstructorFieldsOpen(name, alias, decoder.array(decode_field_pattern))
    }
    6 => {
      let name = decoder.string()
      @ast.PatternKind::RecordTyped(name, decoder.array(decode_field_pattern))
    }
    7 => @ast.PatternKind::Tuple(decoder.array(decode_pattern))
    8 => {
      let items = decoder.array(decode_pattern)
      @ast.PatternKind::Array(items, decoder.boolean())
    }
    9 => {
      let head = decoder.array(decode_pattern)
      let tail = decoder.array(decode_pattern)
      @ast.PatternKind::ArrayRest(head, tail, decoder.optional((inner) => inner.string()))
    }
    10 => {
      let name = decoder.string()
      @ast.PatternKind::BitString(name, decode_pattern(decoder))
    }
    11 => {
      let fields = decoder.array(decode_field_pattern)
      @ast.PatternKind::Record(fields, decoder.boolean())
    }
    12 => {
      let items = decoder.array(decode_map_pattern_elem)
      @ast.PatternKind::Map(items, decoder.boolean())
    }
    13 => {
      let start = decoder.optional(decode_expr)
      let end = decoder.optional(decode_expr)
      @ast.PatternKind::Range(start, end, decode_range_kind(decoder))
    }
    14 => {
      let left = decode_pattern(decoder)
      @ast.PatternKind::Or(left, decode_pattern(decoder))
    }
    15 => {
      let inner = decode_pattern(decoder)
      @ast.PatternKind::As(inner, decoder.string())
    }
    16 => {
      let inner = decode_pattern(decoder)
      @ast.PatternKind::Typed(inner, decode_type_expr(decoder))
    }
    _ => {
      let inner = decode_pattern(decoder)
      @ast.PatternKind::With(inner, decoder.array(decode_pattern_with_binding))
    }
  }
}

///|
/// 写入函数参数。
pub fn encode_param(encoder : Encoder, value : @ast.Param) -> Unit {
  encoder.string(value.name)
  encoder.optional(value.pattern, encode_pattern)
  encoder.optional(value.type_expr, encode_type_expr)
  encoder.boolean(value.is_mut)
  encode_param_kind(encoder, value.kind)
  encoder.optional(value.label, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.default_value, encode_expr)
  encode_meta(encoder, value.meta)
}

///|
/// 读取函数参数。
pub fn decode_param(decoder : Decoder) -> @ast.Param {
  let name = decoder.string()
  let pattern = decoder.optional(decode_pattern)
  let type_expr = decoder.optional(decode_type_expr)
  let is_mut = decoder.boolean()
  let kind = decode_param_kind(decoder)
  let label = decoder.optional((inner) => inner.string())
  let default_value = decoder.optional(decode_expr)
  { name, pattern, type_expr, is_mut, kind, label, default_value, meta: decode_meta(decoder) }
}

///|
/// 写入语句块。
pub fn encode_block(encoder : Encoder, value : @ast.Block) -> Unit {
  encoder.array(value.stmts, encode_stmt)
  encoder.optional(value.tail, encode_expr)
  encode_meta(encoder, value.meta)
}

///|
/// 读取语句块。
pub fn decode_block(decoder : Decoder) -> @ast.Block {
  let stmts = decoder.array(decode_stmt)
  let tail = decoder.optional(decode_expr)
  { stmts, tail, meta: decode_meta(decoder) }
}

///|
/// 写入表达式。
pub fn encode_expr(encoder : Encoder, value : @ast.Expr) -> Unit {
  encode_expr_kind(encoder, value.kind)
  encode_meta(encoder, value.meta)
}

///|
/// 读取表达式。
pub fn decode_expr(decoder : Decoder) -> @ast.Expr {
  let kind = decode_expr_kind(decoder)
  { kind, meta: decode_meta(decoder) }
}

///|
/// 写入语句。
pub fn encode_stmt(encoder : Encoder, value : @ast.Stmt) -> Unit {
  encode_stmt_kind(encoder, value.kind)
  encode_meta(encoder, value.meta)
}

///|
/// 读取语句。
pub fn decode_stmt(decoder : Decoder) -> @ast.Stmt {
  let kind = decode_stmt_kind(decoder)
  { kind, meta: decode_meta(decoder) }
}
