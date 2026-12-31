// 编译缓存 · 职责：语句、声明与顶层项语法树编解码。

///|
/// 写入变量定义。
pub fn encode_var_decl(encoder : Encoder, value : @ast.VarDecl) -> Unit {
  encoder.string(value.name)
  encoder.optional(value.pattern, encode_pattern)
  encoder.optional(value.type_expr, encode_type_expr)
  encoder.optional(value.value, encode_expr)
  encoder.boolean(value.is_mut)
  encode_visibility(encoder, value.visibility)
  encode_meta(encoder, value.meta)
}

///|
/// 读取变量定义。
pub fn decode_var_decl(decoder : Decoder) -> @ast.VarDecl {
  let name = decoder.string()
  let pattern = decoder.optional(decode_pattern)
  let type_expr = decoder.optional(decode_type_expr)
  let value = decoder.optional(decode_expr)
  let is_mut = decoder.boolean()
  let visibility = decode_visibility(decoder)
  { name, pattern, type_expr, value, is_mut, visibility, meta: decode_meta(decoder) }
}

///|
/// 写入常量定义。
pub fn encode_const_decl(encoder : Encoder, value : @ast.ConstDecl) -> Unit {
  encoder.string(value.name)
  encoder.optional(value.type_expr, encode_type_expr)
  encode_expr(encoder, value.value)
  encode_visibility(encoder, value.visibility)
  encode_meta(encoder, value.meta)
}

///|
/// 读取常量定义。
pub fn decode_const_decl(decoder : Decoder) -> @ast.ConstDecl {
  let name = decoder.string()
  let type_expr = decoder.optional(decode_type_expr)
  let value = decode_expr(decoder)
  let visibility = decode_visibility(decoder)
  { name, type_expr, value, visibility, meta: decode_meta(decoder) }
}

///|
/// 写入赋值语句。
pub fn encode_assign_stmt(encoder : Encoder, value : @ast.AssignStmt) -> Unit {
  encode_expr(encoder, value.target)
  encode_assign_op(encoder, value.op)
  encode_expr(encoder, value.value)
  encode_meta(encoder, value.meta)
}

///|
/// 读取赋值语句。
pub fn decode_assign_stmt(decoder : Decoder) -> @ast.AssignStmt {
  let target = decode_expr(decoder)
  let op = decode_assign_op(decoder)
  let value = decode_expr(decoder)
  { target, op, value, meta: decode_meta(decoder) }
}

///|
/// 写入追加语句。
pub fn encode_append_stmt(encoder : Encoder, value : @ast.AppendStmt) -> Unit {
  encode_expr(encoder, value.target)
  encode_expr(encoder, value.value)
  encode_meta(encoder, value.meta)
}

///|
/// 读取追加语句。
pub fn decode_append_stmt(decoder : Decoder) -> @ast.AppendStmt {
  let target = decode_expr(decoder)
  let value = decode_expr(decoder)
  { target, value, meta: decode_meta(decoder) }
}

///|
/// 写入条件语句。
pub fn encode_if_stmt(encoder : Encoder, value : @ast.IfStmt) -> Unit {
  encode_expr(encoder, value.condition)
  encode_block(encoder, value.then_block)
  encoder.optional(value.else_block, encode_block)
  encode_meta(encoder, value.meta)
}

///|
/// 读取条件语句。
pub fn decode_if_stmt(decoder : Decoder) -> @ast.IfStmt {
  let condition = decode_expr(decoder)
  let then_block = decode_block(decoder)
  let else_block = decoder.optional(decode_block)
  { condition, then_block, else_block, meta: decode_meta(decoder) }
}

///|
/// 写入循环语句种类。
pub fn encode_loop_stmt_kind(encoder : Encoder, value : @ast.LoopStmtKind) -> Unit {
  match value {
    @ast.LoopStmtKind::While(cond, body) => {
      encoder.byte(0)
      encode_expr(encoder, cond)
      encode_block(encoder, body)
    }
    @ast.LoopStmtKind::ForIn(pattern, source, body) => {
      encoder.byte(1)
      encode_pattern(encoder, pattern)
      encode_expr(encoder, source)
      encode_block(encoder, body)
    }
    @ast.LoopStmtKind::ForInPair(key, value_pattern, source, body) => {
      encoder.byte(2)
      encode_pattern(encoder, key)
      encode_pattern(encoder, value_pattern)
      encode_expr(encoder, source)
      encode_block(encoder, body)
    }
    @ast.LoopStmtKind::ForRange(pattern, start, end, kind, body) => {
      encoder.byte(3)
      encode_pattern(encoder, pattern)
      encode_expr(encoder, start)
      encode_expr(encoder, end)
      encode_range_kind(encoder, kind)
      encode_block(encoder, body)
    }
    @ast.LoopStmtKind::Forever(body) => {
      encoder.byte(4)
      encode_block(encoder, body)
    }
  }
}

///|
/// 读取循环语句种类。
pub fn decode_loop_stmt_kind(decoder : Decoder) -> @ast.LoopStmtKind {
  match decoder.byte() {
    0 => {
      let cond = decode_expr(decoder)
      @ast.LoopStmtKind::While(cond, decode_block(decoder))
    }
    1 => {
      let pattern = decode_pattern(decoder)
      let source = decode_expr(decoder)
      @ast.LoopStmtKind::ForIn(pattern, source, decode_block(decoder))
    }
    2 => {
      let key = decode_pattern(decoder)
      let value_pattern = decode_pattern(decoder)
      let source = decode_expr(decoder)
      @ast.LoopStmtKind::ForInPair(key, value_pattern, source, decode_block(decoder))
    }
    3 => {
      let pattern = decode_pattern(decoder)
      let start = decode_expr(decoder)
      let end = decode_expr(decoder)
      let kind = decode_range_kind(decoder)
      @ast.LoopStmtKind::ForRange(pattern, start, end, kind, decode_block(decoder))
    }
    _ => @ast.LoopStmtKind::Forever(decode_block(decoder))
  }
}

///|
/// 写入循环语句。
pub fn encode_loop_stmt(encoder : Encoder, value : @ast.LoopStmt) -> Unit {
  encode_loop_stmt_kind(encoder, value.kind)
  encoder.optional(value.label, (item_encoder, item) => item_encoder.string(item))
  encode_meta(encoder, value.meta)
}

///|
/// 读取循环语句。
pub fn decode_loop_stmt(decoder : Decoder) -> @ast.LoopStmt {
  let kind = decode_loop_stmt_kind(decoder)
  let label = decoder.optional((inner) => inner.string())
  { kind, label, meta: decode_meta(decoder) }
}

///|
/// 写入匹配语句分支。
pub fn encode_match_stmt_arm(encoder : Encoder, value : @ast.MatchStmtArm) -> Unit {
  encode_pattern(encoder, value.pattern)
  encoder.optional(value.guard_expr, encode_expr)
  encode_block(encoder, value.body)
  encode_meta(encoder, value.meta)
}

///|
/// 读取匹配语句分支。
pub fn decode_match_stmt_arm(decoder : Decoder) -> @ast.MatchStmtArm {
  let pattern = decode_pattern(decoder)
  let guard_expr = decoder.optional(decode_expr)
  let body = decode_block(decoder)
  { pattern, guard_expr, body, meta: decode_meta(decoder) }
}

///|
/// 写入匹配语句。
pub fn encode_match_stmt(encoder : Encoder, value : @ast.MatchStmt) -> Unit {
  encode_expr(encoder, value.scrutinee)
  encoder.array(value.arms, encode_match_stmt_arm)
  encode_meta(encoder, value.meta)
}

///|
/// 读取匹配语句。
pub fn decode_match_stmt(decoder : Decoder) -> @ast.MatchStmt {
  let scrutinee = decode_expr(decoder)
  let arms = decoder.array(decode_match_stmt_arm)
  { scrutinee, arms, meta: decode_meta(decoder) }
}

///|
/// 写入错误捕获分支。
pub fn encode_catch_arm(encoder : Encoder, value : @ast.CatchArm) -> Unit {
  encode_pattern(encoder, value.pattern)
  encode_block(encoder, value.body)
  encode_meta(encoder, value.meta)
}

///|
/// 读取错误捕获分支。
pub fn decode_catch_arm(decoder : Decoder) -> @ast.CatchArm {
  let pattern = decode_pattern(decoder)
  let body = decode_block(decoder)
  { pattern, body, meta: decode_meta(decoder) }
}

///|
/// 写入错误值捕获语句。
pub fn encode_try_catch_stmt(encoder : Encoder, value : @ast.TryCatchStmt) -> Unit {
  encode_expr(encoder, value.body)
  encoder.array(value.catches, encode_catch_arm)
  encoder.optional(value.no_error_name, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.no_error_block, encode_block)
  encode_meta(encoder, value.meta)
}

///|
/// 读取错误值捕获语句。
pub fn decode_try_catch_stmt(decoder : Decoder) -> @ast.TryCatchStmt {
  let body = decode_expr(decoder)
  let catches = decoder.array(decode_catch_arm)
  let no_error_name = decoder.optional((inner) => inner.string())
  let no_error_block = decoder.optional(decode_block)
  { body, catches, no_error_name, no_error_block, meta: decode_meta(decoder) }
}

///|
/// 写入清理语句。
pub fn encode_cleanup_stmt(encoder : Encoder, value : @ast.CleanupStmt) -> Unit {
  encode_cleanup_kind(encoder, value.kind)
  encode_block(encoder, value.body)
  encode_meta(encoder, value.meta)
}

///|
/// 读取清理语句。
pub fn decode_cleanup_stmt(decoder : Decoder) -> @ast.CleanupStmt {
  let kind = decode_cleanup_kind(decoder)
  let body = decode_block(decoder)
  { kind, body, meta: decode_meta(decoder) }
}

///|
/// 写入语句种类。
pub fn encode_stmt_kind(encoder : Encoder, value : @ast.StmtKind) -> Unit {
  match value {
    @ast.StmtKind::VarDecl(inner) => {
      encoder.byte(0)
      encode_var_decl(encoder, inner)
    }
    @ast.StmtKind::ConstDecl(inner) => {
      encoder.byte(1)
      encode_const_decl(encoder, inner)
    }
    @ast.StmtKind::Assign(inner) => {
      encoder.byte(2)
      encode_assign_stmt(encoder, inner)
    }
    @ast.StmtKind::Append(inner) => {
      encoder.byte(3)
      encode_append_stmt(encoder, inner)
    }
    @ast.StmtKind::ExprStmt(inner) => {
      encoder.byte(4)
      encode_expr(encoder, inner)
    }
    @ast.StmtKind::Comment(text) => {
      encoder.byte(5)
      encoder.string(text)
    }
    @ast.StmtKind::If(inner) => {
      encoder.byte(6)
      encode_if_stmt(encoder, inner)
    }
    @ast.StmtKind::Loop(inner) => {
      encoder.byte(7)
      encode_loop_stmt(encoder, inner)
    }
    @ast.StmtKind::Match(inner) => {
      encoder.byte(8)
      encode_match_stmt(encoder, inner)
    }
    @ast.StmtKind::Display(items) => {
      encoder.byte(9)
      encoder.array(items, encode_expr)
    }
    @ast.StmtKind::Assert(inner) => {
      encoder.byte(10)
      encode_expr(encoder, inner)
    }
    @ast.StmtKind::Evaluate(inner) => {
      encoder.byte(11)
      encode_expr(encoder, inner)
    }
    @ast.StmtKind::Sequence(items) => {
      encoder.byte(12)
      encoder.array(items, encode_stmt)
    }
    @ast.StmtKind::Return(value) => {
      encoder.byte(13)
      encoder.optional(value, encode_expr)
    }
    @ast.StmtKind::Break => encoder.byte(14)
    @ast.StmtKind::BreakValue(inner) => {
      encoder.byte(15)
      encode_expr(encoder, inner)
    }
    @ast.StmtKind::Continue => encoder.byte(16)
    @ast.StmtKind::ContinueValue(items) => {
      encoder.byte(17)
      encoder.array(items, encode_expr)
    }
    @ast.StmtKind::LabeledBreak(label, value) => {
      encoder.byte(18)
      encoder.string(label)
      encoder.optional(value, encode_expr)
    }
    @ast.StmtKind::LabeledContinue(label, items) => {
      encoder.byte(19)
      encoder.string(label)
      encoder.array(items, encode_expr)
    }
    @ast.StmtKind::ErrorPropagate(inner) => {
      encoder.byte(20)
      encode_expr(encoder, inner)
    }
    @ast.StmtKind::Raise(inner) => {
      encoder.byte(21)
      encode_expr(encoder, inner)
    }
    @ast.StmtKind::TryCatch(inner) => {
      encoder.byte(22)
      encode_try_catch_stmt(encoder, inner)
    }
    @ast.StmtKind::Cleanup(inner) => {
      encoder.byte(23)
      encode_cleanup_stmt(encoder, inner)
    }
    @ast.StmtKind::Block(inner) => {
      encoder.byte(24)
      encode_block(encoder, inner)
    }
    @ast.StmtKind::LocalFunction(inner) => {
      encoder.byte(25)
      encode_function_decl(encoder, inner)
    }
  }
}

///|
/// 读取语句种类。
pub fn decode_stmt_kind(decoder : Decoder) -> @ast.StmtKind {
  match decoder.byte() {
    0 => @ast.StmtKind::VarDecl(decode_var_decl(decoder))
    1 => @ast.StmtKind::ConstDecl(decode_const_decl(decoder))
    2 => @ast.StmtKind::Assign(decode_assign_stmt(decoder))
    3 => @ast.StmtKind::Append(decode_append_stmt(decoder))
    4 => @ast.StmtKind::ExprStmt(decode_expr(decoder))
    5 => @ast.StmtKind::Comment(decoder.string())
    6 => @ast.StmtKind::If(decode_if_stmt(decoder))
    7 => @ast.StmtKind::Loop(decode_loop_stmt(decoder))
    8 => @ast.StmtKind::Match(decode_match_stmt(decoder))
    9 => @ast.StmtKind::Display(decoder.array(decode_expr))
    10 => @ast.StmtKind::Assert(decode_expr(decoder))
    11 => @ast.StmtKind::Evaluate(decode_expr(decoder))
    12 => @ast.StmtKind::Sequence(decoder.array(decode_stmt))
    13 => @ast.StmtKind::Return(decoder.optional(decode_expr))
    14 => @ast.StmtKind::Break
    15 => @ast.StmtKind::BreakValue(decode_expr(decoder))
    16 => @ast.StmtKind::Continue
    17 => @ast.StmtKind::ContinueValue(decoder.array(decode_expr))
    18 => {
      let label = decoder.string()
      @ast.StmtKind::LabeledBreak(label, decoder.optional(decode_expr))
    }
    19 => {
      let label = decoder.string()
      @ast.StmtKind::LabeledContinue(label, decoder.array(decode_expr))
    }
    20 => @ast.StmtKind::ErrorPropagate(decode_expr(decoder))
    21 => @ast.StmtKind::Raise(decode_expr(decoder))
    22 => @ast.StmtKind::TryCatch(decode_try_catch_stmt(decoder))
    23 => @ast.StmtKind::Cleanup(decode_cleanup_stmt(decoder))
    24 => @ast.StmtKind::Block(decode_block(decoder))
    _ => @ast.StmtKind::LocalFunction(decode_function_decl(decoder))
  }
}

///|
/// 写入外部函数名。
pub fn encode_extern_name(encoder : Encoder, value : @ast.ExternName) -> Unit {
  encoder.string(value.library)
  encoder.string(value.symbol)
}

///|
/// 读取外部函数名。
pub fn decode_extern_name(decoder : Decoder) -> @ast.ExternName {
  { library: decoder.string(), symbol: decoder.string() }
}

///|
/// 写入函数声明。
pub fn encode_function_decl(encoder : Encoder, value : @ast.FunctionDecl) -> Unit {
  encoder.string(value.name)
  encode_function_kind(encoder, value.kind)
  encoder.array(value.type_params, encode_type_param)
  encoder.array(value.params, encode_param)
  encoder.optional(value.return_type, encode_type_expr)
  encoder.optional(value.body, encode_block)
  encode_visibility(encoder, value.visibility)
  encoder.boolean(value.is_async)
  encoder.optional(value.effect, encode_effect_spec)
  encoder.optional(value.extern_platform, (item_encoder, item) => item_encoder.string(item))
  encoder.optional(value.extern_name, encode_extern_name)
  encoder.optional(value.intrinsic, (item_encoder, item) => item_encoder.string(item))
  encoder.array(value.autofill_labels, (item_encoder, item) => item_encoder.string(item))
  encode_meta(encoder, value.meta)
}

///|
/// 读取函数声明。
pub fn decode_function_decl(decoder : Decoder) -> @ast.FunctionDecl {
  let name = decoder.string()
  let kind = decode_function_kind(decoder)
  let type_params = decoder.array(decode_type_param)
  let params = decoder.array(decode_param)
  let return_type = decoder.optional(decode_type_expr)
  let body = decoder.optional(decode_block)
  let visibility = decode_visibility(decoder)
  let is_async = decoder.boolean()
  let effect = decoder.optional(decode_effect_spec)
  let extern_platform = decoder.optional((inner) => inner.string())
  let extern_name = decoder.optional(decode_extern_name)
  let intrinsic = decoder.optional((inner) => inner.string())
  let autofill_labels = decoder.array((inner) => inner.string())
  {
    name,
    kind,
    type_params,
    params,
    return_type,
    body,
    visibility,
    is_async,
    effect,
    extern_platform,
    extern_name,
    intrinsic,
    autofill_labels,
    meta: decode_meta(decoder),
  }
}

///|
/// 写入结构体字段声明。
pub fn encode_field_decl(encoder : Encoder, value : @ast.FieldDecl) -> Unit {
  encoder.string(value.name)
  encode_type_expr(encoder, value.type_expr)
  encoder.boolean(value.is_mut)
  encode_visibility(encoder, value.visibility)
  encode_meta(encoder, value.meta)
}

///|
/// 读取结构体字段声明。
pub fn decode_field_decl(decoder : Decoder) -> @ast.FieldDecl {
  let name = decoder.string()
  let type_expr = decode_type_expr(decoder)
  let is_mut = decoder.boolean()
  let visibility = decode_visibility(decoder)
  { name, type_expr, is_mut, visibility, meta: decode_meta(decoder) }
}

///|
/// 写入结构体声明。
pub fn encode_struct_decl(encoder : Encoder, value : @ast.StructDecl) -> Unit {
  encoder.string(value.name)
  encoder.array(value.type_params, encode_type_param)
  encoder.array(value.fields, encode_field_decl)
  encode_visibility(encoder, value.visibility)
  encode_strings(encoder, value.derives)
  encode_meta(encoder, value.meta)
}

///|
/// 读取结构体声明。
pub fn decode_struct_decl(decoder : Decoder) -> @ast.StructDecl {
  let name = decoder.string()
  let type_params = decoder.array(decode_type_param)
  let fields = decoder.array(decode_field_decl)
  let visibility = decode_visibility(decoder)
  let derives = decode_strings(decoder)
  { name, type_params, fields, visibility, derives, meta: decode_meta(decoder) }
}

///|
/// 写入枚举构造子载荷。
pub fn encode_enum_payload(encoder : Encoder, value : @ast.EnumPayload) -> Unit {
  match value {
    @ast.EnumPayload::Unit => encoder.byte(0)
    @ast.EnumPayload::Tuple(items) => {
      encoder.byte(1)
      encoder.array(items, encode_type_expr)
    }
    @ast.EnumPayload::Record(items) => {
      encoder.byte(2)
      encoder.array(items, encode_field_decl)
    }
  }
}

///|
/// 读取枚举构造子载荷。
pub fn decode_enum_payload(decoder : Decoder) -> @ast.EnumPayload {
  match decoder.byte() {
    0 => @ast.EnumPayload::Unit
    1 => @ast.EnumPayload::Tuple(decoder.array(decode_type_expr))
    _ => @ast.EnumPayload::Record(decoder.array(decode_field_decl))
  }
}

///|
/// 写入枚举构造子声明。
pub fn encode_enum_variant_decl(
  encoder : Encoder,
  value : @ast.EnumVariantDecl,
) -> Unit {
  encoder.string(value.name)
  encode_enum_payload(encoder, value.payload)
  encoder.optional(value.tag, (e, text) => e.string(text))
  encode_meta(encoder, value.meta)
}

///|
/// 读取枚举构造子声明。
pub fn decode_enum_variant_decl(decoder : Decoder) -> @ast.EnumVariantDecl {
  let name = decoder.string()
  let payload = decode_enum_payload(decoder)
  let tag = decoder.optional((inner) => inner.string())
  { name, payload, tag, meta: decode_meta(decoder) }
}

///|
/// 写入枚举声明。
pub fn encode_enum_decl(encoder : Encoder, value : @ast.EnumDecl) -> Unit {
  encoder.string(value.name)
  encoder.array(value.type_params, encode_type_param)
  encoder.array(value.variants, encode_enum_variant_decl)
  encode_visibility(encoder, value.visibility)
  encode_strings(encoder, value.derives)
  encoder.boolean(value.is_error)
  encode_meta(encoder, value.meta)
}

///|
/// 读取枚举声明。
pub fn decode_enum_decl(decoder : Decoder) -> @ast.EnumDecl {
  let name = decoder.string()
  let type_params = decoder.array(decode_type_param)
  let variants = decoder.array(decode_enum_variant_decl)
  let visibility = decode_visibility(decoder)
  let derives = decode_strings(decoder)
  let is_error = decoder.boolean()
  { name, type_params, variants, visibility, derives, is_error, meta: decode_meta(decoder) }
}

///|
/// 写入 trait 方法签名。
pub fn encode_method_sig(encoder : Encoder, value : @ast.MethodSig) -> Unit {
  encoder.string(value.name)
  encoder.array(value.type_params, encode_type_param)
  encoder.array(value.params, encode_param)
  encoder.optional(value.return_type, encode_type_expr)
  encoder.optional(value.effect, encode_effect_spec)
  encode_meta(encoder, value.meta)
}

///|
/// 读取 trait 方法签名。
pub fn decode_method_sig(decoder : Decoder) -> @ast.MethodSig {
  let name = decoder.string()
  let type_params = decoder.array(decode_type_param)
  let params = decoder.array(decode_param)
  let return_type = decoder.optional(decode_type_expr)
  let effect = decoder.optional(decode_effect_spec)
  { name, type_params, params, return_type, effect, meta: decode_meta(decoder) }
}

///|
/// 写入 trait 声明。
pub fn encode_trait_decl(encoder : Encoder, value : @ast.TraitDecl) -> Unit {
  encoder.string(value.name)
  encoder.array(value.type_params, encode_type_param)
  encoder.array(value.super_traits, encode_type_expr)
  encoder.array(value.methods, encode_method_sig)
  encode_visibility(encoder, value.visibility)
  encode_meta(encoder, value.meta)
}

///|
/// 读取 trait 声明。
pub fn decode_trait_decl(decoder : Decoder) -> @ast.TraitDecl {
  let name = decoder.string()
  let type_params = decoder.array(decode_type_param)
  let super_traits = decoder.array(decode_type_expr)
  let methods = decoder.array(decode_method_sig)
  let visibility = decode_visibility(decoder)
  { name, type_params, super_traits, methods, visibility, meta: decode_meta(decoder) }
}

///|
/// 写入 impl 声明。
pub fn encode_impl_decl(encoder : Encoder, value : @ast.ImplDecl) -> Unit {
  encoder.array(value.type_params, encode_type_param)
  encoder.optional(value.trait_type, encode_type_expr)
  encode_type_expr(encoder, value.for_type)
  encoder.array(value.methods, encode_function_decl)
  encode_meta(encoder, value.meta)
}

///|
/// 读取 impl 声明。
pub fn decode_impl_decl(decoder : Decoder) -> @ast.ImplDecl {
  let type_params = decoder.array(decode_type_param)
  let trait_type = decoder.optional(decode_type_expr)
  let for_type = decode_type_expr(decoder)
  let methods = decoder.array(decode_function_decl)
  { type_params, trait_type, for_type, methods, meta: decode_meta(decoder) }
}

///|
/// 写入类型别名声明。
pub fn encode_type_alias_decl(
  encoder : Encoder,
  value : @ast.TypeAliasDecl,
) -> Unit {
  encoder.string(value.name)
  encoder.array(value.type_params, encode_type_param)
  encode_type_expr(encoder, value.target)
  encode_visibility(encoder, value.visibility)
  encode_meta(encoder, value.meta)
}

///|
/// 读取类型别名声明。
pub fn decode_type_alias_decl(decoder : Decoder) -> @ast.TypeAliasDecl {
  let name = decoder.string()
  let type_params = decoder.array(decode_type_param)
  let target = decode_type_expr(decoder)
  let visibility = decode_visibility(decoder)
  { name, type_params, target, visibility, meta: decode_meta(decoder) }
}

///|
/// 写入测试过滤信息。
pub fn encode_test_filter(encoder : Encoder, value : @ast.TestFilter) -> Unit {
  encoder.boolean(value.ignored)
  encoder.boolean(value.expects_failure)
}

///|
/// 读取测试过滤信息。
pub fn decode_test_filter(decoder : Decoder) -> @ast.TestFilter {
  { ignored: decoder.boolean(), expects_failure: decoder.boolean() }
}

///|
/// 写入测试声明。
pub fn encode_test_decl(encoder : Encoder, value : @ast.TestDecl) -> Unit {
  encoder.string(value.name)
  encode_test_filter(encoder, value.filter)
  encode_block(encoder, value.body)
  encode_meta(encoder, value.meta)
}

///|
/// 读取测试声明。
pub fn decode_test_decl(decoder : Decoder) -> @ast.TestDecl {
  let name = decoder.string()
  let filter = decode_test_filter(decoder)
  let body = decode_block(decoder)
  { name, filter, body, meta: decode_meta(decoder) }
}

///|
/// 写入细化类型声明。
pub fn encode_refined_type_decl(
  encoder : Encoder,
  value : @ast.RefinedTypeDecl,
) -> Unit {
  encoder.string(value.name)
  encoder.array(value.type_params, encode_type_param)
  encode_type_expr(encoder, value.base_type)
  encoder.string(value.value_name)
  encoder.boolean(value.compile_time)
  encode_block(encoder, value.body)
  encode_meta(encoder, value.meta)
}

///|
/// 读取细化类型声明。
pub fn decode_refined_type_decl(decoder : Decoder) -> @ast.RefinedTypeDecl {
  let name = decoder.string()
  let type_params = decoder.array(decode_type_param)
  let base_type = decode_type_expr(decoder)
  let value_name = decoder.string()
  let compile_time = decoder.boolean()
  let body = decode_block(decoder)
  { name, type_params, base_type, value_name, compile_time, body, meta: decode_meta(decoder) }
}

///|
/// 写入引入成员别名。
pub fn encode_member_alias(encoder : Encoder, value : @ast.MemberAlias) -> Unit {
  encoder.string(value.source_name)
  encoder.string(value.target_name)
  encode_meta(encoder, value.meta)
}

///|
/// 读取引入成员别名。
pub fn decode_member_alias(decoder : Decoder) -> @ast.MemberAlias {
  let source_name = decoder.string()
  let target_name = decoder.string()
  { source_name, target_name, meta: decode_meta(decoder) }
}

///|
/// 写入引入声明。
pub fn encode_import_decl(encoder : Encoder, value : @ast.ImportDecl) -> Unit {
  encoder.string(value.path)
  encoder.optional(value.package_alias, (item_encoder, item) => item_encoder.string(item))
  encoder.array(value.member_aliases, encode_member_alias)
  encode_import_kind(encoder, value.kind)
  encode_meta(encoder, value.meta)
}

///|
/// 读取引入声明。
pub fn decode_import_decl(decoder : Decoder) -> @ast.ImportDecl {
  let path = decoder.string()
  let package_alias = decoder.optional((inner) => inner.string())
  let member_aliases = decoder.array(decode_member_alias)
  let kind = decode_import_kind(decoder)
  { path, package_alias, member_aliases, kind, meta: decode_meta(decoder) }
}

///|
/// 写入再导出声明。
pub fn encode_using_decl(encoder : Encoder, value : @ast.UsingDecl) -> Unit {
  encoder.string(value.path)
  encoder.optional(value.package_alias, (item_encoder, item) => item_encoder.string(item))
  encode_strings(encoder, value.values)
  encode_strings(encoder, value.types)
  encode_strings(encoder, value.traits)
  encode_visibility(encoder, value.visibility)
  encode_meta(encoder, value.meta)
}

///|
/// 读取再导出声明。
pub fn decode_using_decl(decoder : Decoder) -> @ast.UsingDecl {
  let path = decoder.string()
  let package_alias = decoder.optional((inner) => inner.string())
  let values = decode_strings(decoder)
  let types = decode_strings(decoder)
  let traits = decode_strings(decoder)
  let visibility = decode_visibility(decoder)
  { path, package_alias, values, types, traits, visibility, meta: decode_meta(decoder) }
}

///|
/// 写入顶层项种类。
pub fn encode_top_item_kind(encoder : Encoder, value : @ast.TopItemKind) -> Unit {
  match value {
    @ast.TopItemKind::Using(inner) => {
      encoder.byte(0)
      encode_using_decl(encoder, inner)
    }
    @ast.TopItemKind::Import(inner) => {
      encoder.byte(1)
      encode_import_decl(encoder, inner)
    }
    @ast.TopItemKind::Function(inner) => {
      encoder.byte(2)
      encode_function_decl(encoder, inner)
    }
    @ast.TopItemKind::Struct(inner) => {
      encoder.byte(3)
      encode_struct_decl(encoder, inner)
    }
    @ast.TopItemKind::Enum(inner) => {
      encoder.byte(4)
      encode_enum_decl(encoder, inner)
    }
    @ast.TopItemKind::ErrorType(inner) => {
      encoder.byte(5)
      encode_enum_decl(encoder, inner)
    }
    @ast.TopItemKind::Trait(inner) => {
      encoder.byte(6)
      encode_trait_decl(encoder, inner)
    }
    @ast.TopItemKind::Impl(inner) => {
      encoder.byte(7)
      encode_impl_decl(encoder, inner)
    }
    @ast.TopItemKind::TypeAlias(inner) => {
      encoder.byte(8)
      encode_type_alias_decl(encoder, inner)
    }
    @ast.TopItemKind::VarDecl(inner) => {
      encoder.byte(9)
      encode_var_decl(encoder, inner)
    }
    @ast.TopItemKind::ConstDecl(inner) => {
      encoder.byte(10)
      encode_const_decl(encoder, inner)
    }
    @ast.TopItemKind::Statement(inner) => {
      encoder.byte(11)
      encode_stmt(encoder, inner)
    }
    @ast.TopItemKind::PublicList(items) => {
      encoder.byte(12)
      encode_strings(encoder, items)
    }
    @ast.TopItemKind::ModuleInit(inner) => {
      encoder.byte(13)
      encode_block(encoder, inner)
    }
    @ast.TopItemKind::RefinedType(inner) => {
      encoder.byte(14)
      encode_refined_type_decl(encoder, inner)
    }
    @ast.TopItemKind::Test(inner) => {
      encoder.byte(15)
      encode_test_decl(encoder, inner)
    }
  }
}

///|
/// 读取顶层项种类。
pub fn decode_top_item_kind(decoder : Decoder) -> @ast.TopItemKind {
  match decoder.byte() {
    0 => @ast.TopItemKind::Using(decode_using_decl(decoder))
    1 => @ast.TopItemKind::Import(decode_import_decl(decoder))
    2 => @ast.TopItemKind::Function(decode_function_decl(decoder))
    3 => @ast.TopItemKind::Struct(decode_struct_decl(decoder))
    4 => @ast.TopItemKind::Enum(decode_enum_decl(decoder))
    5 => @ast.TopItemKind::ErrorType(decode_enum_decl(decoder))
    6 => @ast.TopItemKind::Trait(decode_trait_decl(decoder))
    7 => @ast.TopItemKind::Impl(decode_impl_decl(decoder))
    8 => @ast.TopItemKind::TypeAlias(decode_type_alias_decl(decoder))
    9 => @ast.TopItemKind::VarDecl(decode_var_decl(decoder))
    10 => @ast.TopItemKind::ConstDecl(decode_const_decl(decoder))
    11 => @ast.TopItemKind::Statement(decode_stmt(decoder))
    12 => @ast.TopItemKind::PublicList(decode_strings(decoder))
    13 => @ast.TopItemKind::ModuleInit(decode_block(decoder))
    14 => @ast.TopItemKind::RefinedType(decode_refined_type_decl(decoder))
    _ => @ast.TopItemKind::Test(decode_test_decl(decoder))
  }
}

///|
/// 写入顶层项。
pub fn encode_top_item(encoder : Encoder, value : @ast.TopItem) -> Unit {
  encode_top_item_kind(encoder, value.kind)
  encode_meta(encoder, value.meta)
}

///|
/// 读取顶层项。
pub fn decode_top_item(decoder : Decoder) -> @ast.TopItem {
  let kind = decode_top_item_kind(decoder)
  { kind, meta: decode_meta(decoder) }
}

///|
/// 写入包节点。
pub fn encode_package_node(encoder : Encoder, value : @ast.PackageNode) -> Unit {
  encoder.optional(value.name, (item_encoder, item) => item_encoder.string(item))
  encoder.array(value.items, encode_top_item)
  encode_meta(encoder, value.meta)
}

///|
/// 读取包节点。
pub fn decode_package_node(decoder : Decoder) -> @ast.PackageNode {
  let name = decoder.optional((inner) => inner.string())
  let items = decoder.array(decode_top_item)
  { name, items, meta: decode_meta(decoder) }
}

///|
/// 写入模块节点。
pub fn encode_module_node(encoder : Encoder, value : @ast.ModuleNode) -> Unit {
  encoder.optional(value.name, (item_encoder, item) => item_encoder.string(item))
  encoder.array(value.packages, encode_package_node)
  encode_meta(encoder, value.meta)
}

///|
/// 读取模块节点。
pub fn decode_module_node(decoder : Decoder) -> @ast.ModuleNode {
  let name = decoder.optional((inner) => inner.string())
  let packages = decoder.array(decode_package_node)
  { name, packages, meta: decode_meta(decoder) }
}
