///|
/// 降级原语函数体：将 extern 原语函数体映射为中间表示指令。

///|
/// 二元原语后缀到浮点运算指令的映射表。
fn lower_float_binary_op(suffix : String) -> @ir.FloatBinOp? {
  for (name, op) in [
    ("add", @ir.FloatAdd),
    ("sub", @ir.FloatSub),
    ("mul", @ir.FloatMul),
    ("div", @ir.FloatDiv),
  ] {
    if name == suffix {
      return Some(op)
    }
  }
  None
}

///|
/// 二元原语后缀到浮点比较谓词的映射表。
fn lower_float_predicate(suffix : String) -> @ir.Pred? {
  for (name, pred) in [
    ("eq", @ir.PEqual),
    ("ne", @ir.PNotEqual),
    ("lt", @ir.PLess),
    ("le", @ir.PLessEqual),
    ("gt", @ir.PGreater),
    ("ge", @ir.PGreaterEqual),
  ] {
    if name == suffix {
      return Some(pred)
    }
  }
  None
}

///|
/// 把单精度操作数拓宽到双精度，双精度保持原值。
fn LowerCtx::widen_float_for_primitive(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  value_ty : Ty,
) -> @ir.ValueId {
  let _ = self
  if value_ty is @ir.TFloat(@ir.F32) {
    let v = b.new_value(ty_f64())
    b.emit(instr_convert(@ir.FloatCast, v, value))
    v
  } else {
    value
  }
}

///|
/// 一元原语符号到降级类别的静态映射表。
fn lower_primitive_unary_kind_table() -> Array[(String, String)] {
  [
    ("%derive.debug", "debug"),
    ("%error.to_repr", "error_repr"),
    ("%v128.lo", "v128_lo"),
    ("%v128.hi", "v128_hi"),
    ("%identity", "identity"),
    ("%f32.neg", "float_neg"),
    ("%f64.neg", "float_neg"),
    ("%f32.abs", "float_abs"),
    ("%f64.abs", "float_abs"),
    ("%f32.sqrt", "float_sqrt"),
    ("%f64.sqrt", "float_sqrt"),
  ]
}

///|
/// 一元原语函数体的降级类别表。
fn lower_primitive_unary_kind(symbol : String) -> String? {
  for (name, kind) in lower_primitive_unary_kind_table() {
    if name == symbol {
      return Some(kind)
    }
  }
  if symbol.contains("reinterpret") {
    return Some("bitcast")
  }
  None
}

///|
/// 二元原语符号到降级类别的静态映射表。
fn lower_primitive_binary_kind_table() -> Array[(String, String)] {
  [
    ("%v128.make", "v128_make"),
  ]
}

///|
/// 二元原语函数体的降级类别表。
fn lower_primitive_binary_kind(symbol : String) -> String? {
  for (name, kind) in lower_primitive_binary_kind_table() {
    if name == symbol {
      return Some(kind)
    }
  }
  None
}

///|
/// 整数二元原语到 IR 算术指令的映射；移位按操作数类型的符号性在 instr_int_bin 内选择。
fn lower_integer_bin_op(symbol : String) -> @ir.IntBinOp? {
  for (name, op) in [
    ("%i32_shl", @ir.IntShl), ("%u32.shl", @ir.IntShl),
    ("%i64_shl", @ir.IntShl), ("%u64.shl", @ir.IntShl),
    ("%i32_shr", @ir.IntShr), ("%u32.shr", @ir.IntShr),
    ("%i64_shr", @ir.IntShr), ("%u64.shr", @ir.IntShr),
    ("%i32_mod", @ir.IntRem), ("%u32.mod", @ir.IntRem),
    ("%i64_mod", @ir.IntRem), ("%u64.mod", @ir.IntRem),
    ("%i32_and", @ir.IntAnd), ("%u32.bitand", @ir.IntAnd),
    ("%i64_and", @ir.IntAnd), ("%u64.bitand", @ir.IntAnd),
    ("%i32_or", @ir.IntOr), ("%u32.bitor", @ir.IntOr),
    ("%i64_or", @ir.IntOr), ("%u64.bitor", @ir.IntOr),
    ("%i32_xor", @ir.IntXor), ("%u32.bitxor", @ir.IntXor),
    ("%i64_xor", @ir.IntXor), ("%u64.bitxor", @ir.IntXor),
    ("%i32_div", @ir.IntDiv), ("%u32.div", @ir.IntDiv),
    ("%i64_div", @ir.IntDiv), ("%u64.div", @ir.IntDiv),
    ("%i64_sub", @ir.IntSub), ("%u64.sub", @ir.IntSub),
    ("%i32_sub", @ir.IntSub), ("%u32.sub", @ir.IntSub),
    ("%i64_mul", @ir.IntMul), ("%u64.mul", @ir.IntMul),
    ("%i32_mul", @ir.IntMul), ("%u32.mul", @ir.IntMul),
    ("%i64_add", @ir.IntAdd), ("%i32_add", @ir.IntAdd),
    ("%i64_lxor", @ir.IntXor), ("%i32_lxor", @ir.IntXor),
    ("%i64_lor", @ir.IntOr), ("%i32_lor", @ir.IntOr),
    ("%i64_land", @ir.IntAnd), ("%i32_land", @ir.IntAnd),
  ] {
    if name == symbol {
      return Some(op)
    }
  }
  None
}

///|
/// 整数比较原语到 IR 谓词的映射。
fn lower_integer_cmp_op(symbol : String) -> @ir.Pred? {
  for (name, pred) in [
    ("%i32_eq", @ir.PEqual), ("%u32.eq", @ir.PEqual),
    ("%i64_eq", @ir.PEqual), ("%u64.eq", @ir.PEqual),
    ("%i32_ne", @ir.PNotEqual), ("%u32.ne", @ir.PNotEqual),
    ("%i64_ne", @ir.PNotEqual), ("%u64.ne", @ir.PNotEqual),
    ("%i32_lt", @ir.PLess), ("%u32.lt", @ir.PLess),
    ("%i64_lt", @ir.PLess), ("%u64.lt", @ir.PLess),
    ("%i32_le", @ir.PLessEqual), ("%u32.le", @ir.PLessEqual),
    ("%i64_le", @ir.PLessEqual), ("%u64.le", @ir.PLessEqual),
    ("%i32_gt", @ir.PGreater), ("%u32.gt", @ir.PGreater),
    ("%i64_gt", @ir.PGreater), ("%u64.gt", @ir.PGreater),
    ("%i32_ge", @ir.PGreaterEqual), ("%u32.ge", @ir.PGreaterEqual),
    ("%i64_ge", @ir.PGreaterEqual), ("%u64.ge", @ir.PGreaterEqual),
  ] {
    if name == symbol {
      return Some(pred)
    }
  }
  None
}

///|
/// 视图字段原语到载荷偏移的映射；`str` 取持有缓冲（十六），`bytes` 同理。
fn lower_view_field_offset(symbol : String) -> Int? {
  for (name, offset) in [
    ("%stringview.str", 16), ("%bytesview.bytes", 16),
    ("%stringview.start", 24), ("%bytesview.start", 24),
    ("%stringview.end", 32), ("%bytesview.end", 32),
  ] {
    if name == symbol {
      return Some(offset)
    }
  }
  None
}

///|
/// 浮点二元原语到 IR 运算的映射。
fn lower_float_bin_op(symbol : String) -> @ir.FloatBinOp? {
  for (name, op) in [
    ("%f64_add", @ir.FloatAdd), ("%f32.add", @ir.FloatAdd),
    ("%f64_sub", @ir.FloatSub), ("%f32.sub", @ir.FloatSub),
    ("%f64_mul", @ir.FloatMul), ("%f32.mul", @ir.FloatMul),
    ("%f64_div", @ir.FloatDiv), ("%f32.div", @ir.FloatDiv),
  ] {
    if name == symbol {
      return Some(op)
    }
  }
  None
}

///|
/// 整数点号后缀算术原语（如 `%u64.add`、`%i64.sub`）到 IR 指令的映射。
fn lower_integer_suffix_op(suffix : String) -> @ir.IntBinOp? {
  for (name, op) in [
    ("add", @ir.IntAdd), ("sub", @ir.IntSub), ("mul", @ir.IntMul),
    ("div", @ir.IntDiv), ("mod", @ir.IntRem),
  ] {
    if name == suffix {
      return Some(op)
    }
  }
  None
}

///|
/// 浮点比较原语到谓词的映射。
fn lower_float_cmp_op(symbol : String) -> @ir.Pred? {
  for (name, pred) in [
    ("%f64_eq", @ir.PEqual), ("%f32.eq", @ir.PEqual),
    ("%f64_ne", @ir.PNotEqual), ("%f32.ne", @ir.PNotEqual),
    ("%f64_lt", @ir.PLess), ("%f32.lt", @ir.PLess),
    ("%f64_le", @ir.PLessEqual), ("%f32.le", @ir.PLessEqual),
    ("%f64_gt", @ir.PGreater), ("%f32.gt", @ir.PGreater),
    ("%f64_ge", @ir.PGreaterEqual), ("%f32.ge", @ir.PGreaterEqual),
  ] {
    if name == symbol {
      return Some(pred)
    }
  }
  None
}

///|
/// 与零比较的一元谓词原语到 IR 谓词的映射。
fn lower_sign_test_op(symbol : String) -> @ir.Pred? {
  for (name, pred) in [
    ("%i32_is_neg", @ir.PLess), ("%i64_is_neg", @ir.PLess),
    ("%i32_is_non_neg", @ir.PGreaterEqual), ("%i64_is_non_neg", @ir.PGreaterEqual),
    ("%i32_is_pos", @ir.PGreater), ("%i64_is_pos", @ir.PGreater),
    ("%i32_is_non_pos", @ir.PLessEqual), ("%i64_is_non_pos", @ir.PLessEqual),
  ] {
    if name == symbol {
      return Some(pred)
    }
  }
  None
}

///|
/// 三分比较原语到「是否浮点比较」的映射。
fn lower_three_way_cmp_kind(symbol : String) -> Bool? {
  for (name, is_float) in [
    ("%i32_compare", false), ("%i64_compare", false),
    ("%char_compare", false), ("%bool_compare", false),
    ("%f64_compare", true), ("%f32.compare", true),
  ] {
    if name == symbol {
      return Some(is_float)
    }
  }
  None
}

///|
/// 三分比较原语的函数体：按小于与大于两个谓词生成 -1、0、1 的比较结果。
fn LowerCtx::emit_three_way_compare(
  self : LowerCtx,
  b : FuncBuilder,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
  is_float : Bool,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let less = b.new_value(@ir.TBool)
  let greater = b.new_value(@ir.TBool)
  if is_float {
    b.emit(instr_float_cmp(@ir.PLess, less, lhs, rhs))
    b.emit(instr_float_cmp(@ir.PGreater, greater, lhs, rhs))
  } else {
    b.emit(instr_int_cmp(@ir.PLess, less, lhs, rhs))
    b.emit(instr_int_cmp(@ir.PGreater, greater, lhs, rhs))
  }
  self.lower_three_way(b, less, greater, meta)
}

///|
/// 核心 C 运行原语符号：本仓库运行库实现了这些 native 目标的 C 侧 ABI 符号，
/// 降级按原语函数体处理，不能登记为外部导入（否则链接时落到默认导入库而加载失败）。
fn core_runtime_primitive_symbol(symbol : String) -> Bool {
  for name in [
    "$moonbit.unsafe_make_string",
    "$moonbit.unsafe_bytes_sub_string",
    "moonbit_rt_get_random",
    "exit",
    "moonbit_rt_get_cli_args",
    "moonbit_get_ms_since_epoch",
    "moonbit_rt_get_current_dir",
    "moonbit_rt_get_env_var",
    "moonbit_rt_get_env_vars",
    "moonbit_rt_set_env_var",
    "moonbit_rt_unset_env_var",
  ] {
    if name == symbol {
      return true
    }
  }
  false
}

/// 取单字段 `OsString` 的载荷文本：Windows 侧字段即文本，其余原生平台为字节串对象。
fn LowerCtx::os_string_text(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let field_ty = match ty {
    @ir.TStruct(id) => self.struct_field_ty(id, 0)
    _ => @ir.TText
  }
  let raw = b.new_value(field_ty)
  b.emit(instr_struct_get(raw, value, 0))
  if ty_equal(field_ty, @ir.TBytes) {
    self.runtime_call(b, "运行库_字节对象转文本", [raw], @ir.TText, meta)
  } else {
    raw
  }
}

fn LowerCtx::try_lower_primitive_body(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  decl : @sem.FunctionDecl,
  sig : LowerSig,
) -> Bool {
  let symbol = match decl.intrinsic {
    Some(found) => found
    None => match decl.extern_name {
      Some(found) => found.symbol
      None => return false
    }
  }
  // `#intrinsic` 标注的函数以标注为准，源码函数体只是占位，不按普通函数降级；
  // 核心 C 运行原语的源码函数体同样只是符号占位。
  let core_runtime = core_runtime_primitive_symbol(symbol)
  if decl.body is Some(_) && decl.intrinsic is None && !core_runtime {
    return false
  }
  if !symbol.starts_with("%") && !core_runtime {
    return false
  }
  let meta = decl.meta
  // `moonbit_rt_get_cli_args`：core/env 的命令行参数原语，按运行库命令行参数构造
  // `FixedArray[OsString]`；元素字段按平台为文本（Windows）或字节串（Linux）。
  if symbol == "moonbit_rt_get_cli_args" {
    match sig.ret {
      @ir.TFixedArray(@ir.TStruct(elem_id), _) => {
        let field_ty = self.struct_field_ty(elem_id, 0)
        let len = self.runtime_call(
          b, "运行库_取命令行参数个数", [], ty_i64(), meta,
        )
        let out = b.new_value(sig.ret)
        b.emit(instr_fixed_array_new(out, len))
        let idx_slot = b.add_slot(self.fresh("参数索引"), ty_i64(), true, false)
        b.emit(instr_slot_write(idx_slot, self.int_const(b, ty_i64(), 0L)))
        let cond_block = b.add_block(b.fresh_label("参数条件"))
        let body_block = b.add_block(b.fresh_label("参数体"))
        let step_block = b.add_block(b.fresh_label("参数步"))
        let exit_block = b.add_block(b.fresh_label("参数出"))
        b.emit(instr_jump(cond_block, []))
        b.set_block(cond_block)
        let idx0 = b.new_value(ty_i64())
        b.emit(instr_slot_read(idx0, idx_slot))
        let cond = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, cond, idx0, len))
        b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
        b.set_block(body_block)
        let idx1 = b.new_value(ty_i64())
        b.emit(instr_slot_read(idx1, idx_slot))
        let text = self.runtime_call(
          b, "运行库_取命令行参数", [idx1], @ir.TText, meta,
        )
        let item = if ty_equal(field_ty, @ir.TBytes) {
          self.runtime_call(
            b, "运行库_文本转字节串", [text], @ir.TBytes, meta,
          )
        } else {
          text
        }
        let elem = b.new_value(@ir.TStruct(elem_id))
        b.emit(instr_struct_new(elem, elem_id, [item]))
        b.emit(instr_fixed_array_set(out, idx1, elem))
        b.emit(instr_jump(step_block, []))
        b.set_block(step_block)
        let idx2 = b.new_value(ty_i64())
        b.emit(instr_slot_read(idx2, idx_slot))
        let next = b.new_value(ty_i64())
        b.emit(
          instr_int_bin(@ir.IntAdd, next, idx2, self.int_const(b, ty_i64(), 1L)),
        )
        b.emit(instr_slot_write(idx_slot, next))
        b.emit(instr_jump(cond_block, []))
        b.set_block(exit_block)
        b.emit(instr_return(out))
        return true
      }
      _ => ()
    }
  }
  // `moonbit_rt_get_env_vars`：core/env 的环境变量全量原语，按运行库环境表构造
  // `FixedArray[OsString]`（键值交替两项一项）；元素字段按平台为文本或字节串。
  if symbol == "moonbit_rt_get_env_vars" {
    match sig.ret {
      @ir.TFixedArray(@ir.TStruct(elem_id), _) => {
        let field_ty = self.struct_field_ty(elem_id, 0)
        let is_bytes = ty_equal(field_ty, @ir.TBytes)
        let count = self.runtime_call(b, "运行库_环境项数", [], ty_i64(), meta)
        let len = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntMul, len, count, self.int_const(b, ty_i64(), 2L)))
        let out = b.new_value(sig.ret)
        b.emit(instr_fixed_array_new(out, len))
        let idx_slot = b.add_slot(self.fresh("环境索引"), ty_i64(), true, false)
        b.emit(instr_slot_write(idx_slot, self.int_const(b, ty_i64(), 0L)))
        let cond_block = b.add_block(b.fresh_label("环境条件"))
        let body_block = b.add_block(b.fresh_label("环境体"))
        let step_block = b.add_block(b.fresh_label("环境步"))
        let exit_block = b.add_block(b.fresh_label("环境出"))
        b.emit(instr_jump(cond_block, []))
        b.set_block(cond_block)
        let idx0 = b.new_value(ty_i64())
        b.emit(instr_slot_read(idx0, idx_slot))
        let cond = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, cond, idx0, count))
        b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
        b.set_block(body_block)
        let idx1 = b.new_value(ty_i64())
        b.emit(instr_slot_read(idx1, idx_slot))
        let key_text = self.runtime_call(b, "运行库_环境键", [idx1], @ir.TText, meta)
        let value_text = self.runtime_call(b, "运行库_环境值", [idx1], @ir.TText, meta)
        let key_item = if is_bytes {
          self.runtime_call(b, "运行库_文本转字节串", [key_text], @ir.TBytes, meta)
        } else {
          key_text
        }
        let value_item = if is_bytes {
          self.runtime_call(b, "运行库_文本转字节串", [value_text], @ir.TBytes, meta)
        } else {
          value_text
        }
        let key_elem = b.new_value(@ir.TStruct(elem_id))
        b.emit(instr_struct_new(key_elem, elem_id, [key_item]))
        let value_elem = b.new_value(@ir.TStruct(elem_id))
        b.emit(instr_struct_new(value_elem, elem_id, [value_item]))
        let key_idx = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntAdd, key_idx, idx1, idx1))
        let value_idx = b.new_value(ty_i64())
        b.emit(
          instr_int_bin(@ir.IntAdd, value_idx, key_idx, self.int_const(b, ty_i64(), 1L)),
        )
        b.emit(instr_fixed_array_set(out, key_idx, key_elem))
        b.emit(instr_fixed_array_set(out, value_idx, value_elem))
        b.emit(instr_jump(step_block, []))
        b.set_block(step_block)
        let idx2 = b.new_value(ty_i64())
        b.emit(instr_slot_read(idx2, idx_slot))
        let next = b.new_value(ty_i64())
        b.emit(
          instr_int_bin(@ir.IntAdd, next, idx2, self.int_const(b, ty_i64(), 1L)),
        )
        b.emit(instr_slot_write(idx_slot, next))
        b.emit(instr_jump(cond_block, []))
        b.set_block(exit_block)
        b.emit(instr_return(out))
        return true
      }
      _ => ()
    }
  }
  if env.length() == 0 {
    if ty_equal(sig.ret, @ir.TUnit) {
      b.emit(instr_return_unit())
    } else {
      b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
    }
    return true
  }
  let 取参数 = fn(i : Int) -> @ir.ValueId {
    if i < decl.params.length() {
      match find_lower_var(env, decl.params[i].name) {
        Some((_, item)) => self.read_lower_var(b, item, meta).0
        None => -1
      }
    } else {
      -1
    }
  }
  let first = 取参数(0)
  let first_ty = sig.params[0]
  // `moonbit_rt_get_env_var`：core/env 的环境变量读取原语。两侧 `OsString` 都是单字段
  // 结构体，载荷按平台为文本或字节串；存在标记写入第二个参数（`Ref[Bool]`）。
  if symbol == "moonbit_rt_get_env_var" {
    if decl.params.length() >= 2 && sig.params.length() >= 2 {
      let key_text = self.os_string_text(b, first, sig.params[0], meta)
      let exists = self.runtime_call(b, "运行库_环境存在", [key_text], @ir.TBool, meta)
      b.emit(instr_struct_set(取参数(1), 0, exists))
      let empty_idx = self.module.add_constant(@ir.CText(""))
      let empty = b.new_value(@ir.TText)
      b.emit(instr_const_text(empty, empty_idx))
      let value_text = self.runtime_call(
        b, "运行库_环境读取", [key_text, empty], @ir.TText, meta,
      )
      match sig.ret {
        @ir.TStruct(ret_id) => {
          let field_ty = self.struct_field_ty(ret_id, 0)
          let item = if ty_equal(field_ty, @ir.TBytes) {
            self.runtime_call(b, "运行库_文本转字节串", [value_text], @ir.TBytes, meta)
          } else {
            value_text
          }
          let out = b.new_value(sig.ret)
          b.emit(instr_struct_new(out, ret_id, [item]))
          b.emit(instr_return(out))
          return true
        }
        _ => ()
      }
    }
  }
  // `moonbit_rt_set_env_var`：core/env 的环境变量写入原语，转运行库环境写入。
  if symbol == "moonbit_rt_set_env_var" {
    if decl.params.length() >= 2 && sig.params.length() >= 2 {
      let key_text = self.os_string_text(b, first, sig.params[0], meta)
      let value_text = self.os_string_text(b, 取参数(1), sig.params[1], meta)
      ignore(
        self.runtime_call(b, "运行库_环境写入", [key_text, value_text], @ir.TUnit, meta),
      )
      b.emit(instr_return_unit())
      return true
    }
  }
  // `moonbit_rt_unset_env_var`：core/env 的环境变量删除原语，转运行库环境删除。
  if symbol == "moonbit_rt_unset_env_var" {
    if decl.params.length() >= 1 {
      let key_text = self.os_string_text(b, first, sig.params[0], meta)
      ignore(self.runtime_call(b, "运行库_环境删除", [key_text], @ir.TUnit, meta))
      b.emit(instr_return_unit())
      return true
    }
  }
  // 表的下标与长度原语：`Array` 的载荷按长度十六、缓冲二十四布局。
  if symbol == "%array.length" {
    let len = self.runtime_call(b, "运行库_数组长度", [first], ty_i32(), meta)
    b.emit(instr_return(len))
    return true
  }
  if symbol == "%array.unsafe_get" || symbol == "%array.get" {
    let index = self.int_const(b, ty_i64(), 0L)
    let idx_raw = 取参数(1)
    let idx_ty = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
    let idx = lower_coerce(self, b, idx_raw, idx_ty, ty_i64(), meta)
    let _ = index
    let raw = self.runtime_call(b, "运行库_数组取", [first, idx], ty_i64(), meta)
    let value = self.ty_from_i64_bits(b, raw, sig.ret, meta)
    b.emit(instr_return(value))
    return true
  }
  // 表视图原语：视图载荷按持有缓冲、起始、结束布局，由运行库函数承担。
  // 字节串的按宽度读写原语：载荷按长度十六、数据二十四布局，按字节逐个组合。
  let 字节读取宽度 : Int? = match symbol {
    "%bytes.unsafe_read_uint16_le" | "%bytes.unsafe_read_uint16_be" => Some(2)
    "%bytes.unsafe_read_uint32_le" | "%bytes.unsafe_read_uint32_be" => Some(4)
    "%bytes.unsafe_read_uint64_le" | "%bytes.unsafe_read_uint64_be" => Some(8)
    _ => None
  }
  match 字节读取宽度 {
    Some(宽度) => {
      let 大写 = symbol.has_suffix("_be")
      let 基址 = 取参数(0)
      let idx_raw = 取参数(1)
      let idx_ty = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
      let idx = lower_coerce(self, b, idx_raw, idx_ty, ty_i64(), meta)
      let 累加槽 = b.add_slot(self.fresh("字节读取累加"), ty_i64(), true, false)
      b.emit(instr_slot_write(累加槽, self.int_const(b, ty_i64(), 0L)))
      for 序号 in 0..<宽度 {
        let 偏移 = if 大写 { 宽度 - 1 - 序号 } else { 序号 }
        let 索引值 = b.new_value(ty_i64())
        b.emit(instr_int_bin(
          @ir.IntAdd, 索引值, idx, self.int_const(b, ty_i64(), 偏移.to_int64()),
        ))
        let 字节 = self.runtime_call(
          b, "运行库_字节串取字节", [基址, 索引值], ty_i32(), meta,
        )
        let 字节长 = lower_coerce(self, b, 字节, ty_i32(), ty_i64(), meta)
        let 移后 = b.new_value(ty_i64())
        b.emit(instr_int_bin(
          @ir.IntShl, 移后, 字节长, self.int_const(b, ty_i64(), (序号 * 8).to_int64()),
        ))
        let 原值 = b.new_value(ty_i64())
        b.emit(instr_slot_read(原值, 累加槽))
        let 新的 = b.new_value(ty_i64())
        b.emit(instr_int_bin(@ir.IntOr, 新的, 原值, 移后))
        b.emit(instr_slot_write(累加槽, 新的))
      }
      let 累加 = b.new_value(ty_i64())
      b.emit(instr_slot_read(累加, 累加槽))
      let 结果 = self.ty_from_i64_bits(b, 累加, sig.ret, meta)
      b.emit(instr_return(结果))
      return true
    }
    None => ()
  }
  let 字节写入宽度 : Int? = match symbol {
    "%bytes.unsafe_write_uint16_le" | "%bytes.unsafe_write_uint16_be" => Some(2)
    "%bytes.unsafe_write_uint32_le" | "%bytes.unsafe_write_uint32_be" => Some(4)
    "%bytes.unsafe_write_uint64_le" | "%bytes.unsafe_write_uint64_be" => Some(8)
    _ => None
  }
  match 字节写入宽度 {
    Some(宽度) => {
      let 大写 = symbol.has_suffix("_be")
      let 基址 = 取参数(0)
      let idx_raw = 取参数(1)
      let idx_ty = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
      let idx = lower_coerce(self, b, idx_raw, idx_ty, ty_i64(), meta)
      let 值原 = 取参数(2)
      let 值类型 = if sig.params.length() > 2 { sig.params[2] } else { ty_i32() }
      let 值 = lower_coerce(self, b, 值原, 值类型, ty_i64(), meta)
      for 序号 in 0..<宽度 {
        let 偏移 = if 大写 { 宽度 - 1 - 序号 } else { 序号 }
        let 索引值 = b.new_value(ty_i64())
        b.emit(instr_int_bin(
          @ir.IntAdd, 索引值, idx, self.int_const(b, ty_i64(), 偏移.to_int64()),
        ))
        let 右移 = b.new_value(ty_i64())
        b.emit(instr_int_bin(
          @ir.IntShr, 右移, 值, self.int_const(b, ty_i64(), (序号 * 8).to_int64()),
        ))
        let 字节 = lower_coerce(
          self, b, 右移, ty_i64(), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
        )
        ignore(self.runtime_call(
          b, "运行库_字节串设置字节", [基址, 索引值, 字节], @ir.TUnit, meta,
        ))
      }
      b.emit(instr_return_unit())
      return true
    }
    None => ()
  }
  if symbol == "%bytes.get_opt" {
    let 基址 = 取参数(0)
    let idx_raw = 取参数(1)
    let idx_ty = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
    let elem_ty = match sig.ret {
      @ir.TOption(inner) => inner
      _ => @ir.TInt(@ir.I8, @ir.Unsigned)
    }
    let option_ty = @ir.TOption(elem_ty)
    let len = self.runtime_call(b, "运行库_字节串长度", [基址], ty_i32(), meta)
    let idx32 = lower_coerce(self, b, idx_raw, idx_ty, ty_i32(), meta)
    let zero32 = self.int_const(b, ty_i32(), 0L)
    let non_negative = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PGreaterEqual, non_negative, idx32, zero32))
    let below_len = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PLess, below_len, idx32, len))
    let in_bounds = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, in_bounds, non_negative, below_len))
    let 槽 = b.add_slot(self.fresh("字节取结果"), option_ty, true, false)
    let 有块 = b.add_block(b.fresh_label("字节取有"))
    let 无块 = b.add_block(b.fresh_label("字节取无"))
    let 合块 = b.add_block(b.fresh_label("字节取合"))
    b.emit(instr_cond_jump(in_bounds, 有块, [], 无块, []))
    b.set_block(有块)
    let idx64 = lower_coerce(self, b, idx32, ty_i32(), ty_i64(), meta)
    let 字节 = self.runtime_call(
      b, "运行库_字节串取字节", [基址, idx64], ty_i32(), meta,
    )
    let 值 = lower_coerce(self, b, 字节, ty_i32(), elem_ty, meta)
    let 有 = self.lower_option_some(b, 值, option_ty, meta)
    b.emit(instr_slot_write(槽, 有))
    b.emit(instr_jump(合块, []))
    b.set_block(无块)
    let 无 = self.lower_option_none(b, option_ty, meta)
    b.emit(instr_slot_write(槽, 无))
    b.emit(instr_jump(合块, []))
    b.set_block(合块)
    let 结果 = b.new_value(option_ty)
    b.emit(instr_slot_read(结果, 槽))
    b.emit(instr_return(结果))
    return true
  }
  // 向量原语：结果类型保留声明的 V128，形状由指令携带；实参直接用，不显式转换。
  let 向量广播 = match symbol {
    "%v128.i8x16_splat" => Some(@ir.I8x16)
    "%v128.i16x8_splat" => Some(@ir.I16x8)
    _ => None
  }
  match 向量广播 {
    Some(形状) => {
      let 值 = 取参数(0)
      let r = b.new_value(sig.ret)
      b.emit(instr_vector_splat(r, 值, 形状))
      b.emit(instr_return(r))
      return true
    }
    None => ()
  }
  let 向量二元 : (@ir.VectorBinaryOp, @ir.VecShape)? = match symbol {
    "%v128.v128_and" => Some((@ir.VecAnd, @ir.V128Bits))
    "%v128.v128_or" => Some((@ir.VecOr, @ir.V128Bits))
    "%v128.v128_xor" => Some((@ir.VecXor, @ir.V128Bits))
    "%v128.v128_andnot" => Some((@ir.VecAndNot, @ir.V128Bits))
    "%v128.i8x16_add" => Some((@ir.VecAdd, @ir.I8x16))
    "%v128.i8x16_sub" => Some((@ir.VecSub, @ir.I8x16))
    "%v128.i16x8_add" => Some((@ir.VecAdd, @ir.I16x8))
    "%v128.i16x8_sub" => Some((@ir.VecSub, @ir.I16x8))
    "%v128.i16x8_mul" => Some((@ir.VecMul, @ir.I16x8))
    "%v128.i32x4_add" => Some((@ir.VecAdd, @ir.I32x4))
    "%v128.i32x4_sub" => Some((@ir.VecSub, @ir.I32x4))
    "%v128.i32x4_mul" => Some((@ir.VecMul, @ir.I32x4))
    "%v128.i64x2_add" => Some((@ir.VecAdd, @ir.I64x2))
    "%v128.i64x2_sub" => Some((@ir.VecSub, @ir.I64x2))
    "%v128.i64x2_mul" => Some((@ir.VecMul, @ir.I64x2))
    "%v128.i8x16_min_s" => Some((@ir.VecMinS, @ir.I8x16))
    "%v128.i8x16_min_u" => Some((@ir.VecMinU, @ir.I8x16))
    "%v128.i8x16_max_s" => Some((@ir.VecMaxS, @ir.I8x16))
    "%v128.i8x16_max_u" => Some((@ir.VecMaxU, @ir.I8x16))
    "%v128.i16x8_min_s" => Some((@ir.VecMinS, @ir.I16x8))
    "%v128.i16x8_min_u" => Some((@ir.VecMinU, @ir.I16x8))
    "%v128.i16x8_max_s" => Some((@ir.VecMaxS, @ir.I16x8))
    "%v128.i16x8_max_u" => Some((@ir.VecMaxU, @ir.I16x8))
    "%v128.i32x4_min_s" => Some((@ir.VecMinS, @ir.I32x4))
    "%v128.i32x4_min_u" => Some((@ir.VecMinU, @ir.I32x4))
    "%v128.i32x4_max_s" => Some((@ir.VecMaxS, @ir.I32x4))
    "%v128.i32x4_max_u" => Some((@ir.VecMaxU, @ir.I32x4))
    _ => None
  }
  let 向量一元 : (@ir.VectorUnaryOp, @ir.VecShape)? = match symbol {
    "%v128.i8x16_abs" => Some((@ir.VecAbs, @ir.I8x16))
    "%v128.i8x16_neg" => Some((@ir.VecNeg, @ir.I8x16))
    "%v128.i16x8_abs" => Some((@ir.VecAbs, @ir.I16x8))
    "%v128.i16x8_neg" => Some((@ir.VecNeg, @ir.I16x8))
    "%v128.i32x4_abs" => Some((@ir.VecAbs, @ir.I32x4))
    "%v128.i32x4_neg" => Some((@ir.VecNeg, @ir.I32x4))
    "%v128.i64x2_abs" => Some((@ir.VecAbs, @ir.I64x2))
    "%v128.i64x2_neg" => Some((@ir.VecNeg, @ir.I64x2))
    "%v128.v128_not" => Some((@ir.VecNot, @ir.V128Bits))
    _ => None
  }
  match 向量一元 {
    Some((运算, 形状)) => {
      let r = b.new_value(sig.ret)
      b.emit(instr_vector_unary(运算, r, 取参数(0), 形状))
      b.emit(instr_return(r))
      return true
    }
    None => ()
  }
  match 向量二元 {
    Some((运算, 形状)) => {
      let r = b.new_value(sig.ret)
      b.emit(instr_vector_binary(运算, r, 取参数(0), 取参数(1), 形状))
      b.emit(instr_return(r))
      return true
    }
    None => ()
  }
  let 向量比较 : (@ir.VectorCompareOp, @ir.VecShape)? = match symbol {
    "%v128.i16x8_eq" => Some((@ir.VecEq, @ir.I16x8))
    "%v128.i8x16_eq" => Some((@ir.VecEq, @ir.I8x16))
    "%v128.i16x8_le_u" => Some((@ir.VecLeU, @ir.I16x8))
    "%v128.i8x16_ne" => Some((@ir.VecNe, @ir.I8x16))
    "%v128.i16x8_ne" => Some((@ir.VecNe, @ir.I16x8))
    "%v128.i32x4_eq" => Some((@ir.VecEq, @ir.I32x4))
    "%v128.i32x4_ne" => Some((@ir.VecNe, @ir.I32x4))
    "%v128.i64x2_eq" => Some((@ir.VecEq, @ir.I64x2))
    "%v128.i64x2_ne" => Some((@ir.VecNe, @ir.I64x2))
    "%v128.i8x16_lt_s" => Some((@ir.VecLtS, @ir.I8x16))
    "%v128.i8x16_lt_u" => Some((@ir.VecLtU, @ir.I8x16))
    "%v128.i8x16_le_s" => Some((@ir.VecLeS, @ir.I8x16))
    "%v128.i8x16_gt_s" => Some((@ir.VecGtS, @ir.I8x16))
    "%v128.i8x16_gt_u" => Some((@ir.VecGtU, @ir.I8x16))
    "%v128.i8x16_ge_s" => Some((@ir.VecGeS, @ir.I8x16))
    "%v128.i8x16_ge_u" => Some((@ir.VecGeU, @ir.I8x16))
    "%v128.i16x8_lt_s" => Some((@ir.VecLtS, @ir.I16x8))
    "%v128.i16x8_lt_u" => Some((@ir.VecLtU, @ir.I16x8))
    "%v128.i16x8_le_s" => Some((@ir.VecLeS, @ir.I16x8))
    "%v128.i16x8_gt_s" => Some((@ir.VecGtS, @ir.I16x8))
    "%v128.i16x8_gt_u" => Some((@ir.VecGtU, @ir.I16x8))
    "%v128.i16x8_ge_s" => Some((@ir.VecGeS, @ir.I16x8))
    "%v128.i16x8_ge_u" => Some((@ir.VecGeU, @ir.I16x8))
    "%v128.i32x4_lt_s" => Some((@ir.VecLtS, @ir.I32x4))
    "%v128.i32x4_lt_u" => Some((@ir.VecLtU, @ir.I32x4))
    "%v128.i32x4_le_s" => Some((@ir.VecLeS, @ir.I32x4))
    "%v128.i32x4_le_u" => Some((@ir.VecLeU, @ir.I32x4))
    "%v128.i32x4_gt_s" => Some((@ir.VecGtS, @ir.I32x4))
    "%v128.i32x4_gt_u" => Some((@ir.VecGtU, @ir.I32x4))
    "%v128.i32x4_ge_s" => Some((@ir.VecGeS, @ir.I32x4))
    "%v128.i32x4_ge_u" => Some((@ir.VecGeU, @ir.I32x4))
    "%v128.i64x2_lt_s" => Some((@ir.VecLtS, @ir.I64x2))
    "%v128.i64x2_le_s" => Some((@ir.VecLeS, @ir.I64x2))
    "%v128.i64x2_gt_s" => Some((@ir.VecGtS, @ir.I64x2))
    "%v128.i64x2_ge_s" => Some((@ir.VecGeS, @ir.I64x2))
    _ => None
  }
  match 向量比较 {
    Some((运算, 形状)) => {
      let r = b.new_value(sig.ret)
      b.emit(instr_vector_compare(运算, r, 取参数(0), 取参数(1), 形状))
      b.emit(instr_return(r))
      return true
    }
    None => ()
  }
  let 向量归约 : (@ir.VectorReduceOp, @ir.VecShape)? = match symbol {
    "%v128.v128_any_true" => Some((@ir.VecAnyTrue, @ir.V128Bits))
    "%v128.i8x16_all_true" => Some((@ir.VecAllTrue, @ir.I8x16))
    "%v128.i16x8_all_true" => Some((@ir.VecAllTrue, @ir.I16x8))
    "%v128.i8x16_bitmask" => Some((@ir.VecBitmask, @ir.I8x16))
    "%v128.i16x8_bitmask" => Some((@ir.VecBitmask, @ir.I16x8))
    _ => None
  }
  match 向量归约 {
    Some((运算, 形状)) => {
      let r = b.new_value(sig.ret)
      b.emit(instr_vector_reduce(运算, r, 取参数(0), 形状))
      b.emit(instr_return(r))
      return true
    }
    None => ()
  }
  let 向量装载 : (@ir.VecShape, Int)? = match symbol {
    "%v128.v128_load" => Some((@ir.V128Bits, 1))
    "%v128.v128_load_i16x8" => Some((@ir.I16x8, 2))
    _ => None
  }
  match 向量装载 {
    Some((形状, 元素宽度)) => {
      let 基 = lower_coerce(
        self, b, 取参数(0),
        if sig.params.length() > 0 { sig.params[0] } else { @ir.TRawPtr },
        @ir.TRawPtr, meta,
      )
      let 偏移类型 = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
      let 偏移 = lower_coerce(self, b, 取参数(1), 偏移类型, ty_i64(), meta)
      let 缩放后 = b.new_value(ty_i64())
      b.emit(instr_int_bin(
        @ir.IntMul, 缩放后, 偏移, self.int_const(b, ty_i64(), 元素宽度.to_int64()),
      ))
      let 相对 = b.new_value(ty_i64())
      b.emit(instr_int_bin(
        @ir.IntAdd, 相对, 缩放后, self.int_const(b, ty_i64(), 24L),
      ))
      let 地址 = b.new_value(@ir.TRawPtr)
      b.emit(instr_ptr_offset(地址, 基, 相对))
      let r = b.new_value(sig.ret)
      b.emit(instr_vector_load(r, 地址, 形状))
      b.emit(instr_return(r))
      return true
    }
    None => ()
  }
  if symbol == "%v128.v128_store_i16x8" {
    let 基 = lower_coerce(
      self, b, 取参数(0),
      if sig.params.length() > 0 { sig.params[0] } else { @ir.TRawPtr },
      @ir.TRawPtr, meta,
    )
    let 偏移类型 = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
    let 偏移 = lower_coerce(self, b, 取参数(1), 偏移类型, ty_i64(), meta)
    let 向量 = 取参数(2)
    let 缩放后 = b.new_value(ty_i64())
    b.emit(instr_int_bin(
      @ir.IntMul, 缩放后, 偏移, self.int_const(b, ty_i64(), 2L),
    ))
    let 相对 = b.new_value(ty_i64())
    b.emit(instr_int_bin(
      @ir.IntAdd, 相对, 缩放后, self.int_const(b, ty_i64(), 24L),
    ))
    let 地址 = b.new_value(@ir.TRawPtr)
    b.emit(instr_ptr_offset(地址, 基, 相对))
    b.emit(instr_vector_store(地址, 向量, @ir.I16x8))
    b.emit(instr_return_unit())
    return true
  }
  // 浮点原语：算术、取负、比较与转换，逐条按 IR 运算映射。
  let 浮点二元 : @ir.FloatBinOp? = match symbol {
    "%f32.add" => Some(@ir.FloatAdd)
    "%f32.sub" => Some(@ir.FloatSub)
    "%f32.mul" => Some(@ir.FloatMul)
    "%f32.div" => Some(@ir.FloatDiv)
    _ => None
  }
  match 浮点二元 {
    Some(运算) => {
      let r = b.new_value(sig.ret)
      b.emit(instr_float_bin(运算, r, 取参数(0), 取参数(1)))
      b.emit(instr_return(r))
      return true
    }
    None => ()
  }
  if symbol == "%f32.neg" {
    let r = b.new_value(sig.ret)
    b.emit(instr_float_neg(r, 取参数(0)))
    b.emit(instr_return(r))
    return true
  }
  let 浮点比较 : @ir.Pred? = match symbol {
    "%f32.eq" => Some(@ir.PEqual)
    "%f32.ne" => Some(@ir.PNotEqual)
    "%f32.lt" => Some(@ir.PLess)
    "%f32.le" => Some(@ir.PLessEqual)
    "%f32.gt" => Some(@ir.PGreater)
    "%f32.ge" => Some(@ir.PGreaterEqual)
    _ => None
  }
  match 浮点比较 {
    Some(谓词) => {
      let r = b.new_value(sig.ret)
      b.emit(instr_float_cmp(谓词, r, 取参数(0), 取参数(1)))
      b.emit(instr_return(r))
      return true
    }
    None => ()
  }
  let 浮点转换 : @ir.ConvertOp? = match symbol {
    "%f32.to_f64" | "%f64.to_f32" => Some(@ir.FloatCast)
    "%i32.to_f32" | "%i64.to_f32" | "%u32.to_f32" | "%u64.to_f32" |
    "%byte.to_f32" => Some(@ir.IntToFloat)
    "%f32.to_i32" | "%f32.to_i32_saturate" => Some(@ir.FloatToInt)
    "%f32.to_i32_reinterpret" | "%i32.to_f32_reinterpret" => Some(@ir.Bitcast)
    _ => None
  }
  match 浮点转换 {
    Some(运算) => {
      let r = b.new_value(sig.ret)
      b.emit(instr_convert(运算, r, 取参数(0)))
      b.emit(instr_return(r))
      return true
    }
    None => ()
  }
  // 源位置的 IR 表示就是位置文本（`降级类型解析` 把 SourceLoc 映射为 TText），
  // 转文本即原样返回，与 `%identity` 同一实现。
  if symbol == "%identity" || symbol == "%loc_to_string" {
    let 源 = 取参数(0)
    let 源类型 = if sig.params.length() > 0 { sig.params[0] } else { @ir.TRawPtr }
    let 结果 = lower_coerce(self, b, 源, 源类型, sig.ret, meta)
    b.emit(instr_return(结果))
    return true
  }
  // 恐慌与中止原语：按文本消息交给运行库终止进程，之后的返回值不会到达。
  if symbol == "%panic" || symbol == "%abort" {
    let 消息原 = 取参数(0)
    let 消息类型 = if sig.params.length() > 0 { sig.params[0] } else { @ir.TText }
    let 消息 = lower_coerce(self, b, 消息原, 消息类型, @ir.TText, meta)
    let 运行库名 = if symbol == "%panic" { "运行库_恐慌" } else { "运行库_中止" }
    ignore(self.runtime_call(b, 运行库名, [消息], @ir.TUnit, meta))
    if ty_equal(sig.ret, @ir.TUnit) {
      b.emit(instr_return_unit())
    } else {
      b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
    }
    return true
  }
  // 字节串与字节视图的精确视图原语：区间非法时按中止终止。
  let 精确视图函数名 : (String, String)? = match symbol {
    "%array.view" => Some(("运行库_数组长度", "运行库_数组视图构造"))
    "%bytes.view" => Some(("运行库_字节串长度", "运行库_字节视图构造"))
    "%bytesview.view" => Some(("运行库_字节视图长度", "运行库_字节视图构造"))
    _ => None
  }
  match 精确视图函数名 {
    Some((长度函数名, 构造函数名)) => {
      let 源 = 取参数(0)
      let 起始原 = 取参数(1)
      let 结束选项 = 取参数(2)
      let len = self.runtime_call(b, 长度函数名, [源], ty_i32(), meta)
      let 有错误 = self.lower_error_flag(b, 结束选项, meta)
      let 有结束 = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(有结束, 有错误))
      let 有结束整 = self.lower_bool_int(b, 有结束)
      let 结束载荷 = b.new_value(ty_i32())
      b.emit(instr_unwrap_normal(结束载荷, 结束选项))
      let 差 = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntSub, 差, 结束载荷, len))
      let 调整 = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntMul, 调整, 差, 有结束整))
      let 末位 = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntAdd, 末位, len, 调整))
      let 起始 = lower_coerce(self, b, 起始原, ty_i32(), ty_i32(), meta)
      let 零 = self.int_const(b, ty_i32(), 0L)
      let 起始非负 = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PGreaterEqual, 起始非负, 起始, 零))
      let 起始不超末位 = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLessEqual, 起始不超末位, 起始, 末位))
      let 末位不超长 = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLessEqual, 末位不超长, 末位, len))
      let 前段 = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, 前段, 起始非负, 起始不超末位))
      let 合法 = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, 合法, 前段, 末位不超长))
      let 合法块 = b.add_block(b.fresh_label("视图合法"))
      let 非法块 = b.add_block(b.fresh_label("视图非法"))
      b.emit(instr_cond_jump(合法, 合法块, [], 非法块, []))
      b.set_block(非法块)
      let 提示索引 = self.module.add_constant(@ir.CText("Invalid index for View"))
      let 提示 = b.new_value(@ir.TText)
      b.emit(instr_const_text(提示, 提示索引))
      ignore(self.runtime_call(b, "运行库_中止", [提示], @ir.TUnit, meta))
      if ty_equal(sig.ret, @ir.TUnit) {
        b.emit(instr_return_unit())
      } else {
        b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
      }
      b.set_block(合法块)
      let 起始长 = lower_coerce(self, b, 起始, ty_i32(), ty_i64(), meta)
      let 末位长 = lower_coerce(self, b, 末位, ty_i32(), ty_i64(), meta)
      let 视图原 = self.runtime_call(
        b, 构造函数名, [源, 起始长, 末位长], @ir.TRawPtr, meta,
      )
      let 视图 = lower_coerce(self, b, 视图原, @ir.TRawPtr, sig.ret, meta)
      b.emit(instr_return(视图))
      return true
    }
    None => ()
  }
  // 字节串与字节视图的钳制视图原语：偏移夹到范围内后交给运行库构造视图。
  let 钳制视图函数名 = match symbol {
    "%array.clamped_view" => Some("运行库_数组钳制视图")
    "%bytes.clamped_view" => Some("运行库_字节串钳制视图")
    "%bytesview.clamped_view" => Some("运行库_字节视图钳制视图")
    _ => None
  }
  match 钳制视图函数名 {
    Some(运行库名) => {
      let 源 = 取参数(0)
      let 起始原 = 取参数(1)
      let 结束选项 = 取参数(2)
      let 有错误 = self.lower_error_flag(b, 结束选项, meta)
      let 有结束 = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(有结束, 有错误))
      let 有结束整 = self.lower_bool_int(b, 有结束)
      let 有结束长 = lower_coerce(self, b, 有结束整, ty_i32(), ty_i64(), meta)
      let 结束载荷 = b.new_value(ty_i32())
      b.emit(instr_unwrap_normal(结束载荷, 结束选项))
      let 起始 = lower_coerce(self, b, 起始原, ty_i32(), ty_i64(), meta)
      let 结束长 = lower_coerce(self, b, 结束载荷, ty_i32(), ty_i64(), meta)
      let 视图原 = self.runtime_call(
        b, 运行库名, [源, 起始, 结束长, 有结束长], @ir.TRawPtr, meta,
      )
      let 视图 = lower_coerce(self, b, 视图原, @ir.TRawPtr, sig.ret, meta)
      b.emit(instr_return(视图))
      return true
    }
    None => ()
  }
  // 字节串与字节视图的可选视图原语：区间合法时包装视图，否则包装无值。
  let 可选视图函数名 : (String, String)? = match symbol {
    "%array.view_opt" => Some(("运行库_数组长度", "运行库_数组视图构造"))
    "%bytes.view_opt" => Some(("运行库_字节串长度", "运行库_字节视图构造"))
    "%bytesview.view_opt" => Some(("运行库_字节视图长度", "运行库_字节视图构造"))
    _ => None
  }
  match 可选视图函数名 {
    Some((长度函数名, 构造函数名)) => {
      let 源 = 取参数(0)
      let 起始原 = 取参数(1)
      let 结束选项 = 取参数(2)
      let 视图类型 = sig.ret
      let elem_ty = match 视图类型 {
        @ir.TOption(inner) => inner
        _ => @ir.TRawPtr
      }
      let option_ty = @ir.TOption(elem_ty)
      let len = self.runtime_call(b, 长度函数名, [源], ty_i32(), meta)
      let 有错误 = self.lower_error_flag(b, 结束选项, meta)
      let 有结束 = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(有结束, 有错误))
      let 有结束整 = self.lower_bool_int(b, 有结束)
      let 结束载荷 = b.new_value(ty_i32())
      b.emit(instr_unwrap_normal(结束载荷, 结束选项))
      // 省略结束时区间上界取源长度：长度 +（结束 − 长度）× 有结束
      let 差 = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntSub, 差, 结束载荷, len))
      let 有结束长 = lower_coerce(self, b, 有结束整, ty_i32(), ty_i32(), meta)
      let 调整 = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntMul, 调整, 差, 有结束长))
      let 末位 = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntAdd, 末位, len, 调整))
      let 起始 = lower_coerce(self, b, 起始原, ty_i32(), ty_i32(), meta)
      let 零 = self.int_const(b, ty_i32(), 0L)
      let 起始非负 = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PGreaterEqual, 起始非负, 起始, 零))
      let 起始不超末位 = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLessEqual, 起始不超末位, 起始, 末位))
      let 末位不超长 = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLessEqual, 末位不超长, 末位, len))
      let 前段 = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, 前段, 起始非负, 起始不超末位))
      let 合法 = b.new_value(@ir.TBool)
      b.emit(instr_bool_bin(@ir.BoolAnd, 合法, 前段, 末位不超长))
      let 槽 = b.add_slot(self.fresh("可选视图"), option_ty, true, false)
      let 有块 = b.add_block(b.fresh_label("可选视图有"))
      let 无块 = b.add_block(b.fresh_label("可选视图无"))
      let 合块 = b.add_block(b.fresh_label("可选视图合"))
      b.emit(instr_cond_jump(合法, 有块, [], 无块, []))
      b.set_block(有块)
      let 起始长 = lower_coerce(self, b, 起始, ty_i32(), ty_i64(), meta)
      let 末位长 = lower_coerce(self, b, 末位, ty_i32(), ty_i64(), meta)
      let 视图原 = self.runtime_call(
        b, 构造函数名, [源, 起始长, 末位长], @ir.TRawPtr, meta,
      )
      let 视图 = lower_coerce(self, b, 视图原, @ir.TRawPtr, elem_ty, meta)
      let 有 = self.lower_option_some(b, 视图, option_ty, meta)
      b.emit(instr_slot_write(槽, 有))
      b.emit(instr_jump(合块, []))
      b.set_block(无块)
      let 无 = self.lower_option_none(b, option_ty, meta)
      b.emit(instr_slot_write(槽, 无))
      b.emit(instr_jump(合块, []))
      b.set_block(合块)
      let 结果 = b.new_value(option_ty)
      b.emit(instr_slot_read(结果, 槽))
      b.emit(instr_return(结果))
      return true
    }
    None => ()
  }
  // 字节视图原语：长度与按字节取，越界取返回无值。
  if symbol == "%refeq" {
    let a_raw = 取参数(0)
    let b_raw = 取参数(1)
    let a_ty = if sig.params.length() > 0 { sig.params[0] } else { b.value_ty(a_raw) }
    let b_ty = if sig.params.length() > 1 { sig.params[1] } else { b.value_ty(b_raw) }
    let a_word = self.value_to_word(b, a_raw, a_ty, meta)
    let b_word = self.value_to_word(b, b_raw, b_ty, meta)
    let r = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PEqual, r, a_word, b_word))
    b.emit(instr_return(r))
    return true
  }
  if symbol == "%bytesview.length" {
    let len = self.runtime_call(b, "运行库_字节视图长度", [first], ty_i32(), meta)
    b.emit(instr_return(len))
    return true
  }
  if symbol == "%bytesview.unsafe_get" || symbol == "%bytesview.get" {
    let idx_raw = 取参数(1)
    let idx_ty = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
    let idx = lower_coerce(self, b, idx_raw, idx_ty, ty_i32(), meta)
    let 字节 = self.runtime_call(
      b, "运行库_字节视图取字节", [first, idx], ty_i32(), meta,
    )
    let 值 = lower_coerce(
      self, b, 字节, ty_i32(), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
    )
    b.emit(instr_return(值))
    return true
  }
  if symbol == "%bytesview.get_opt" {
    let idx_raw = 取参数(1)
    let idx_ty = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
    let elem_ty = match sig.ret {
      @ir.TOption(inner) => inner
      _ => @ir.TInt(@ir.I8, @ir.Unsigned)
    }
    let option_ty = @ir.TOption(elem_ty)
    let len = self.runtime_call(b, "运行库_字节视图长度", [first], ty_i32(), meta)
    let idx32 = lower_coerce(self, b, idx_raw, idx_ty, ty_i32(), meta)
    let zero32 = self.int_const(b, ty_i32(), 0L)
    let non_negative = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PGreaterEqual, non_negative, idx32, zero32))
    let below_len = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PLess, below_len, idx32, len))
    let in_bounds = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, in_bounds, non_negative, below_len))
    let 槽 = b.add_slot(self.fresh("字节视图取结果"), option_ty, true, false)
    let 有块 = b.add_block(b.fresh_label("字节视图取有"))
    let 无块 = b.add_block(b.fresh_label("字节视图取无"))
    let 合块 = b.add_block(b.fresh_label("字节视图取合"))
    b.emit(instr_cond_jump(in_bounds, 有块, [], 无块, []))
    b.set_block(有块)
    let 字节 = self.runtime_call(
      b, "运行库_字节视图取字节", [first, idx32], ty_i32(), meta,
    )
    let 值 = lower_coerce(self, b, 字节, ty_i32(), elem_ty, meta)
    let 有 = self.lower_option_some(b, 值, option_ty, meta)
    b.emit(instr_slot_write(槽, 有))
    b.emit(instr_jump(合块, []))
    b.set_block(无块)
    let 无 = self.lower_option_none(b, option_ty, meta)
    b.emit(instr_slot_write(槽, 无))
    b.emit(instr_jump(合块, []))
    b.set_block(合块)
    let 结果 = b.new_value(option_ty)
    b.emit(instr_slot_read(结果, 槽))
    b.emit(instr_return(结果))
    return true
  }
  if symbol == "%arrayview.length" {
    let len = self.runtime_call(b, "运行库_数组视图长度", [first], ty_i32(), meta)
    b.emit(instr_return(len))
    return true
  }
  if symbol == "%arrayview.unsafe_get" || symbol == "%arrayview.get" {
    let idx_raw = 取参数(1)
    let idx_ty = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
    let idx = lower_coerce(self, b, idx_raw, idx_ty, ty_i64(), meta)
    let raw = self.runtime_call(b, "运行库_数组视图取", [first, idx], ty_i64(), meta)
    let value = self.ty_from_i64_bits(b, raw, sig.ret, meta)
    b.emit(instr_return(value))
    return true
  }
  if symbol == "%arrayview.get_opt" {
    let idx_raw = 取参数(1)
    let idx_ty = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
    let idx = lower_coerce(self, b, idx_raw, idx_ty, ty_i64(), meta)
    let elem_ty = match sig.ret {
      @ir.TOption(inner) => inner
      _ => @ir.TRawPtr
    }
    let option_ty = @ir.TOption(elem_ty)
    let len = self.runtime_call(b, "运行库_数组视图长度", [first], ty_i32(), meta)
    let idx32 = lower_coerce(self, b, idx, ty_i64(), ty_i32(), meta)
    let zero32 = self.int_const(b, ty_i32(), 0L)
    let non_negative = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PGreaterEqual, non_negative, idx32, zero32))
    let below_len = b.new_value(@ir.TBool)
    b.emit(instr_int_cmp(@ir.PLess, below_len, idx32, len))
    let in_bounds = b.new_value(@ir.TBool)
    b.emit(instr_bool_bin(@ir.BoolAnd, in_bounds, non_negative, below_len))
    let slot = b.add_slot(self.fresh("视图取结果"), option_ty, true, false)
    let some_block = b.add_block(b.fresh_label("视图取有"))
    let none_block = b.add_block(b.fresh_label("视图取无"))
    let merge = b.add_block(b.fresh_label("视图取合"))
    b.emit(instr_cond_jump(in_bounds, some_block, [], none_block, []))
    b.set_block(some_block)
    let raw = self.runtime_call(b, "运行库_数组视图取", [first, idx], ty_i64(), meta)
    let value = self.ty_from_i64_bits(b, raw, elem_ty, meta)
    let some = self.lower_option_some(b, value, option_ty, meta)
    b.emit(instr_slot_write(slot, some))
    b.emit(instr_jump(merge, []))
    b.set_block(none_block)
    let none = self.lower_option_none(b, option_ty, meta)
    b.emit(instr_slot_write(slot, none))
    b.emit(instr_jump(merge, []))
    b.set_block(merge)
    let result = b.new_value(option_ty)
    b.emit(instr_slot_read(result, slot))
    b.emit(instr_return(result))
    return true
  }
  if symbol == "%array.unsafe_set" || symbol == "%array.set" {
    let idx_raw = 取参数(1)
    let idx_ty = if sig.params.length() > 1 { sig.params[1] } else { ty_i32() }
    let idx = lower_coerce(self, b, idx_raw, idx_ty, ty_i64(), meta)
    let val_raw = 取参数(2)
    let val_ty = if sig.params.length() > 2 { sig.params[2] } else { @ir.TRawPtr }
    let value = self.value_to_word(b, val_raw, val_ty, meta)
    let _ = self.runtime_call(
      b, "运行库_数组置", [first, idx, value], @ir.TUnit, meta,
    )
    b.emit(instr_return_unit())
    return true
  }
  if symbol == "%error.to_json" {
    let message = self.runtime_call(b, "运行库_错误转文本", [first], @ir.TText, meta)
    let idx = self.module.add_constant(@ir.CText("Failure"))
    let tag_text = b.new_value(@ir.TText)
    b.emit(instr_const_text(tag_text, idx))
    let msg_ty = match sig.ret {
      @ir.TEnum(id) => {
        let tag = match self.ctor_tag.get("String") {
          Some(found) => found
          None => 0
        }
        Some((id, tag))
      }
      _ => None
    }
    let outer_ty = match sig.ret {
      @ir.TEnum(id) => {
        let tag = match self.ctor_tag.get("Array") {
          Some(found) => found
          None => 0
        }
        Some((id, tag))
      }
      _ => None
    }
    match (msg_ty, outer_ty) {
      (Some((id, msg_tag)), Some((_, arr_tag))) => {
        let msg_json = b.new_value(@ir.TEnum(id))
        b.emit(instr_enum_new(msg_json, id, msg_tag, [message]))
        // 错误转 JSON 的载荷是「枚举的数组」，数组元素须与枚举同一布局类型。
        let array = b.new_value(@ir.TArray(@ir.TEnum(id)))
        let one = self.int_const(b, ty_i64(), 1L)
        b.emit(instr_array_new(array, one))
        let zero = self.int_const(b, ty_i64(), 0L)
        b.emit(instr_array_set(array, zero, msg_json))
        let outer = b.new_value(@ir.TEnum(id))
        b.emit(instr_enum_new(outer, id, arr_tag, [array]))
        b.emit(instr_return(outer))
        return true
      }
      _ => {
        b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
        return true
      }
    }
  }
  if env.length() == 3 {
    let second = match find_lower_var(env, decl.params[1].name) {
      Some((_, item)) => self.read_lower_var(b, item, meta).0
      None => -1
    }
    let second_ty = if sig.params.length() > 1 { sig.params[1] } else { @ir.TRawPtr }
    let third = match find_lower_var(env, decl.params[2].name) {
      Some((_, item)) => self.read_lower_var(b, item, meta).0
      None => -1
    }
    let third_ty = if sig.params.length() > 2 { sig.params[2] } else { @ir.TRawPtr }
    if symbol == "%fixedarray.unsafe_set" || symbol == "%fixedarray.set" {
      // 元素不是整数类标量（结构体/选项/枚举/数组等）时不能用字长整数位模式存取，
      // 直接发定长数组置指令。
      let scalar_elem = match first_ty {
        @ir.TFixedArray(@ir.TInt(_, _), _) | @ir.TFixedArray(@ir.TChar, _) |
        @ir.TFixedArray(@ir.TBool, _) => true
        _ => false
      }
      if !scalar_elem {
        let index = lower_coerce(self, b, second, second_ty, ty_i64(), meta)
        b.emit(instr_fixed_array_set(first, index, third))
        b.emit(instr_return_unit())
        return true
      }
      let index64 = lower_coerce(self, b, second, second_ty, ty_i64(), meta)
      let word = lower_coerce(self, b, third, third_ty, ty_i64(), meta)
      let _ = self.runtime_call(
        b, "运行库_定长数组置", [first, index64, word], @ir.TUnit, meta,
      )
      b.emit(instr_return_unit())
      return true
    }
  }
  if env.length() == 2 {
    let second = match find_lower_var(env, decl.params[1].name) {
      Some((_, item)) => self.read_lower_var(b, item, meta).0
      None => -1
    }
    let second_ty = if sig.params.length() > 1 { sig.params[1] } else { @ir.TRawPtr }
    if symbol == "%bytes_make" {
      let len64 = lower_coerce(self, b, first, first_ty, ty_i64(), meta)
      let fill = lower_coerce(self, b, second, second_ty, ty_i32(), meta)
      let bytes = self.lower_bytes_make_filled(b, len64, fill, meta)
      let out = lower_coerce(self, b, bytes, @ir.TBytes, sig.ret, meta)
      b.emit(instr_return(out))
      return true
    }
    if symbol == "%fixedarray.unsafe_get" || symbol == "%fixedarray.get" {
      let scalar_elem = match first_ty {
        @ir.TFixedArray(@ir.TInt(_, _), _) | @ir.TFixedArray(@ir.TChar, _) |
        @ir.TFixedArray(@ir.TBool, _) => true
        _ => false
      }
      if !scalar_elem {
        let index = lower_coerce(self, b, second, second_ty, ty_i64(), meta)
        let out = b.new_value(sig.ret)
        b.emit(instr_fixed_array_get(out, first, index))
        b.emit(instr_return(out))
        return true
      }
      let index64 = lower_coerce(self, b, second, second_ty, ty_i64(), meta)
      let raw = self.runtime_call(
        b, "运行库_定长数组取", [first, index64], ty_i64(), meta,
      )
      let result = self.ty_from_i64_bits(b, raw, sig.ret, meta)
      b.emit(instr_return(result))
      return true
    }
    if symbol == "%u64.mul_wide" {
      let left = lower_coerce(self, b, first, first_ty, ty_u64(), meta)
      let right = lower_coerce(self, b, second, second_ty, ty_u64(), meta)
      let (lo, hi) = self.lower_uint64_mul_wide_parts(b, left, right)
      match sig.ret {
        @ir.TStruct(id) => {
          let name = self.struct_name_of(id)
          let fields = match self.struct_fields.get(name) {
            Some(items) => items
            None => []
          }
          if fields.length() == 2 {
            let vals : Array[@ir.ValueId] = if fields[0] == "hi" &&
              fields[1] == "lo" {
              [hi, lo]
            } else {
              [lo, hi]
            }
            let result = b.new_value(@ir.TStruct(id))
            b.emit(instr_struct_new(result, id, vals))
            b.emit(instr_return(result))
            return true
          }
          self.report(
            meta,
            "原语函数“" + decl.name + "”的返回结构体必须包含低位与高位两个字段。",
          )
          b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
          return true
        }
        @ir.TTuple(items) if items.length() == 2 => {
          let result = b.new_value(@ir.TTuple(items))
          b.emit(instr_tuple_new(result, [lo, hi]))
          b.emit(instr_return(result))
          return true
        }
        _ => {
          self.report(
            meta,
            "原语函数“" + decl.name + "”的返回类型必须是含低位与高位的结构体或二元组。",
          )
          b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
          return true
        }
      }
    }
    match lower_primitive_binary_kind(symbol) {
      Some("v128_make") => {
        let vector = b.new_value(@ir.TVector(@ir.V128Bits))
        b.emit(instr_vector_make(vector, first, second))
        b.emit(instr_return(vector))
        return true
      }
      _ => ()
    }
    let suffix = lower_primitive_member(symbol)
    let operands_float = match (first_ty, second_ty) {
      (@ir.TFloat(_), @ir.TFloat(_)) => true
      _ => false
    }
    if operands_float {
      let op_name = lower_float_binary_op(suffix)
      match op_name {
        Some(op) => {
          let wide = b.new_value(ty_f64())
          b.emit(instr_float_bin(op, wide, first, second))
          let result = if sig.ret is @ir.TFloat(@ir.F32) {
            let v = b.new_value(@ir.TFloat(@ir.F32))
            b.emit(instr_convert(@ir.FloatCast, v, wide))
            v
          } else { wide }
          b.emit(instr_return(result))
          return true
        }
        None => ()
      }
      let pred = lower_float_predicate(suffix)
      match pred {
        Some(found) => {
          let cmp = b.new_value(@ir.TBool)
          b.emit(instr_float_cmp(found, cmp, first, second))
          b.emit(instr_return(cmp))
          return true
        }
        None => ()
      }
      if suffix == "compare" {
        let less = b.new_value(@ir.TBool)
        b.emit(instr_float_cmp(@ir.PLess, less, first, second))
        let greater = b.new_value(@ir.TBool)
        b.emit(instr_float_cmp(@ir.PGreater, greater, first, second))
        let result = self.lower_three_way(b, less, greater, meta)
        b.emit(instr_return(result))
        return true
      }
    } else {
      // 整数的点号后缀运算（如 `%i64.lt`、`%u64.add`）：按操作数类型发整数指令，不能走浮点路径。
      if first_ty is @ir.TBool && second_ty is @ir.TBool {
        // IR 没有布尔比较指令：布尔值先转整数表示再比较。
        match lower_float_predicate(suffix) {
          Some(pred) => {
            let li = self.lower_bool_int(b, first)
            let ri = self.lower_bool_int(b, second)
            let cmp = b.new_value(@ir.TBool)
            b.emit(instr_int_cmp(pred, cmp, li, ri))
            b.emit(instr_return(cmp))
            return true
          }
          None => ()
        }
      }
      let operands_int = match (first_ty, second_ty) {
        (@ir.TInt(_, _), @ir.TInt(_, _)) | (@ir.TChar, @ir.TChar) => true
        _ => false
      }
      if operands_int {
        if suffix == "compare" {
          let less = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PLess, less, first, second))
          let greater = b.new_value(@ir.TBool)
          b.emit(instr_int_cmp(@ir.PGreater, greater, first, second))
          let result = self.lower_three_way(b, less, greater, meta)
          b.emit(instr_return(result))
          return true
        }
        match lower_integer_suffix_op(suffix) {
          Some(op) => {
            let r = b.new_value(sig.ret)
            b.emit(instr_int_bin(op, r, first, second))
            b.emit(instr_return(r))
            return true
          }
          None => ()
        }
        match lower_float_predicate(suffix) {
          Some(pred) => {
            let cmp = b.new_value(@ir.TBool)
            b.emit(instr_int_cmp(pred, cmp, first, second))
            b.emit(instr_return(cmp))
            return true
          }
          None => ()
        }
      }
    }
  }
  if env.length() == 1 {
    if symbol == "%fixedarray.length" {
      let result = self.runtime_call(
        b, "运行库_定长数组长度", [first], ty_i32(), meta,
      )
      let coerced = lower_coerce(self, b, result, ty_i32(), sig.ret, meta)
      b.emit(instr_return(coerced))
      return true
    }
    if symbol == "%unsafe_is_unique_ref" {
      // 保守返回「不唯一」，让调用方走复制路径（语义安全）。
      let result = self.bool_const(b, false)
      b.emit(instr_return(result))
      return true
    }
    if symbol == "%fixedarray.make_uninit" {
      let length64 = lower_coerce(self, b, first, first_ty, ty_i64(), meta)
      let raw = self.runtime_call(
        b, "运行库_定长数组新建", [length64], @ir.TRawPtr, meta,
      )
      let result = lower_coerce(self, b, raw, @ir.TRawPtr, sig.ret, meta)
      b.emit(instr_return(result))
      return true
    }
    let unary_kind = lower_primitive_unary_kind(symbol)
    match unary_kind {
      Some("debug") => {
        let result = self.lower_derive_debug_body(b, first, first_ty, meta)
        b.emit(instr_return(result))
        return true
      }
      Some("error_repr") => {
        let (value, _) = self.lower_error_to_repr(b, first, meta)
        b.emit(instr_return(value))
        return true
      }
      Some("v128_lo") | Some("v128_hi") => {
        let half = if unary_kind is Some("v128_lo") {
          @ir.LowHalf
        } else {
          @ir.HighHalf
        }
        let loaded = b.new_value(ty_i64())
        b.emit(instr_vector_half_extract(loaded, first, half))
        let result = lower_coerce(self, b, loaded, ty_i64(), sig.ret, meta)
        b.emit(instr_return(result))
        return true
      }
      Some("identity") => {
        let result = lower_coerce(self, b, first, first_ty, sig.ret, meta)
        b.emit(instr_return(result))
        return true
      }
      Some("float_neg") => {
        let wide = self.widen_float_for_primitive(b, first, first_ty)
        let negated = b.new_value(ty_f64())
        b.emit(instr_float_neg(negated, wide))
        let result = if sig.ret is @ir.TFloat(@ir.F32) {
          let v = b.new_value(@ir.TFloat(@ir.F32))
          b.emit(instr_convert(@ir.FloatCast, v, negated))
          v
        } else { negated }
        b.emit(instr_return(result))
        return true
      }
      Some("float_abs") => {
        if first_ty is @ir.TFloat(@ir.F32) && sig.ret is @ir.TFloat(@ir.F32) {
          let bits = b.new_value(ty_i32())
          b.emit(instr_convert(@ir.Bitcast, bits, first))
          let mask = self.int_const(b, ty_i32(), 2147483647L)
          let masked = b.new_value(ty_i32())
          b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
          let result = b.new_value(@ir.TFloat(@ir.F32))
          b.emit(instr_convert(@ir.Bitcast, result, masked))
          b.emit(instr_return(result))
          return true
        }
        if first_ty is @ir.TFloat(@ir.F64) && sig.ret is @ir.TFloat(@ir.F64) {
          let bits = b.new_value(ty_i64())
          b.emit(instr_convert(@ir.Bitcast, bits, first))
          let mask = self.int_const(b, ty_i64(), 9223372036854775807L)
          let masked = b.new_value(ty_i64())
          b.emit(instr_int_bin(@ir.IntAnd, masked, bits, mask))
          let result = b.new_value(@ir.TFloat(@ir.F64))
          b.emit(instr_convert(@ir.Bitcast, result, masked))
          b.emit(instr_return(result))
          return true
        }
      }
      Some("float_sqrt") => {
        let wide = self.widen_float_for_primitive(b, first, first_ty)
        let root = self.runtime_call(b, "运行库_数值平方根", [wide], ty_f64(), meta)
        let result = if sig.ret is @ir.TFloat(@ir.F32) {
          let v = b.new_value(@ir.TFloat(@ir.F32))
          b.emit(instr_convert(@ir.FloatCast, v, root))
          v
        } else { root }
        b.emit(instr_return(result))
        return true
      }
      Some("bitcast") => {
        let result = b.new_value(sig.ret)
        b.emit(instr_convert(@ir.Bitcast, result, first))
        b.emit(instr_return(result))
        return true
      }
      _ => ()
    }
    match (first_ty, sig.ret) {
      (@ir.TInt(_, _), @ir.TInt(_, _)) |
      (@ir.TChar, @ir.TInt(_, _)) |
      (@ir.TInt(_, _), @ir.TChar) |
      (@ir.TInt(_, _), @ir.TFloat(_)) |
      (@ir.TFloat(_), @ir.TInt(_, _)) |
      (@ir.TFloat(_), @ir.TFloat(_)) => {
        let result = lower_coerce(self, b, first, first_ty, sig.ret, meta)
        b.emit(instr_return(result))
        return true
      }
      _ => ()
    }
  }
  if symbol == "%string.unsafe_from_uint16_fixedarray" {
    if env.length() == 1 && ty_equal(sig.ret, @ir.TText) {
      let len = self.runtime_call(
        b, "运行库_定长数组长度", [first], ty_i32(), meta,
      )
      let len64 = lower_coerce(self, b, len, ty_i32(), ty_i64(), meta)
      let raw = self.runtime_call(
        b, "运行库_文本新建", [len64], @ir.TRawPtr, meta,
      )
      let text = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TText, meta)
      let text_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, text_ptr, text))
      let idx_slot = b.add_slot(self.fresh("码元序号"), ty_i64(), true, false)
      let zero = self.int_const(b, ty_i64(), 0L)
      b.emit(instr_slot_write(idx_slot, zero))
      let cond_block = b.add_block(b.fresh_label("码元条件"))
      let body_block = b.add_block(b.fresh_label("码元体"))
      let step_block = b.add_block(b.fresh_label("码元步"))
      let exit_block = b.add_block(b.fresh_label("码元出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let idx = b.new_value(ty_i64())
      b.emit(instr_slot_read(idx, idx_slot))
      let cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, cond, idx, len64))
      b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
      b.set_block(body_block)
      let code = self.runtime_call(
        b, "运行库_定长数组取", [first, idx], ty_i64(), meta,
      )
      let doubled = b.new_value(ty_i64())
      let two = self.int_const(b, ty_i64(), 2L)
      b.emit(instr_int_bin(@ir.IntMul, doubled, idx, two))
      let offset = b.new_value(ty_i64())
      let base = self.int_const(b, ty_i64(), 24L)
      b.emit(instr_int_bin(@ir.IntAdd, offset, doubled, base))
      let addr = b.new_value(@ir.TRawPtr)
      b.emit(instr_ptr_offset(addr, text_ptr, offset))
      b.emit(instr_mem_store(addr, code, @ir.W16))
      b.emit(instr_jump(step_block, []))
      b.set_block(step_block)
      let one = self.int_const(b, ty_i64(), 1L)
      let next = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, next, idx, one))
      b.emit(instr_slot_write(idx_slot, next))
      b.emit(instr_jump(cond_block, []))
      b.set_block(exit_block)
      b.emit(instr_return(text))
      return true
    }
  }
  // `#intrinsic` 标注的函数带源码函数体，原语尚未实现时回落到函数体，
  // 避免依赖包里个别未实现的原语让整包失败；真正的外部原语没有函数体可回落，
  // 仍按未实现报告。
  if decl.intrinsic is Some(_) && decl.body is Some(_) {
    return false
  }
  // 浮点二元运算。
  match lower_float_bin_op(symbol) {
    Some(op) => {
      if decl.params.length() >= 2 {
        let r = b.new_value(sig.ret)
        b.emit(instr_float_bin(op, r, 取参数(0), 取参数(1)))
        b.emit(instr_return(r))
        return true
      }
    }
    None => ()
  }
  // 浮点比较。
  match lower_float_cmp_op(symbol) {
    Some(pred) => {
      if decl.params.length() >= 2 {
        let r = b.new_value(@ir.TBool)
        b.emit(instr_float_cmp(pred, r, 取参数(0), 取参数(1)))
        b.emit(instr_return(r))
        return true
      }
    }
    None => ()
  }
  // 与零比较的一元谓词。
  match lower_sign_test_op(symbol) {
    Some(pred) => {
      if decl.params.length() >= 1 {
        let zero = self.int_const(b, sig.params[0], 0L)
        let r = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(pred, r, 取参数(0), zero))
        b.emit(instr_return(r))
        return true
      }
    }
    None => ()
  }
  // 字符与布尔的相等、布尔取反。
  if symbol == "%char_eq" || symbol == "%bool_eq" {
    if decl.params.length() >= 2 {
      let lhs = if symbol == "%bool_eq" {
        self.lower_bool_int(b, 取参数(0))
      } else {
        取参数(0)
      }
      let rhs = if symbol == "%bool_eq" {
        self.lower_bool_int(b, 取参数(1))
      } else {
        取参数(1)
      }
      let r = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PEqual, r, lhs, rhs))
      b.emit(instr_return(r))
      return true
    }
  }
  if symbol == "%bool_not" {
    if decl.params.length() >= 1 {
      let r = b.new_value(@ir.TBool)
      b.emit(instr_bool_not(r, 取参数(0)))
      b.emit(instr_return(r))
      return true
    }
  }
  // 视图字段：持有缓冲十六、起始二十四、结束三十二。
  match lower_view_field_offset(symbol) {
    Some(offset) => {
      if decl.params.length() >= 1 {
        // `lower_view_word` 接收原始指针：先把视图值 `RefToPtr` 成地址再取字段。
        let view_ptr = b.new_value(@ir.TRawPtr)
        b.emit(instr_convert(@ir.RefToPtr, view_ptr, 取参数(0)))
        let word = lower_view_word(self, b, view_ptr, offset, meta)
        let out = match sig.ret {
          @ir.TText | @ir.TBytes => {
            let ptr = b.new_value(@ir.TRawPtr)
            b.emit(instr_convert(@ir.IntToPtr, ptr, word))
            let rf = b.new_value(sig.ret)
            b.emit(instr_convert(@ir.PtrToRef, rf, ptr))
            rf
          }
          _ => lower_coerce(self, b, word, ty_i64(), sig.ret, meta)
        }
        b.emit(instr_return(out))
        return true
      }
    }
    None => ()
  }
  // 三分比较：整数、字符与布尔走整数比较，浮点走浮点比较。
  match lower_three_way_cmp_kind(symbol) {
    Some(is_float) => {
      if decl.params.length() >= 2 {
        // 布尔三分比较：先转整数表示再比较。
        let lhs = if sig.params.length() > 0 && sig.params[0] is @ir.TBool {
          self.lower_bool_int(b, 取参数(0))
        } else {
          取参数(0)
        }
        let rhs = if sig.params.length() > 1 && sig.params[1] is @ir.TBool {
          self.lower_bool_int(b, 取参数(1))
        } else {
          取参数(1)
        }
        let r = self.emit_three_way_compare(b, lhs, rhs, is_float, meta)
        let typed = lower_coerce(self, b, r, ty_i32(), sig.ret, meta)
        b.emit(instr_return(typed))
        return true
      }
    }
    None => ()
  }
  // `moonbit_get_ms_since_epoch`：core/env 的纪元时间原语，返回自 Unix 纪元的毫秒数。
  if symbol == "moonbit_get_ms_since_epoch" {
    let 毫秒 = self.runtime_call(b, "运行库_纪元毫秒", [], ty_i64(), meta)
    let out = lower_coerce(self, b, 毫秒, ty_i64(), sig.ret, meta)
    b.emit(instr_return(out))
    return true
  }
  // `moonbit_rt_get_current_dir`：core/env 的当前目录原语，返回单字段结构体（OsString）。
  if symbol == "moonbit_rt_get_current_dir" {
    match sig.ret {
      @ir.TStruct(elem_id) => {
        let field_ty = self.struct_field_ty(elem_id, 0)
        let text = self.runtime_call(b, "运行库_当前目录", [], @ir.TText, meta)
        let item = if ty_equal(field_ty, @ir.TBytes) {
          self.runtime_call(
            b, "运行库_文本转字节串", [text], @ir.TBytes, meta,
          )
        } else {
          text
        }
        let out = b.new_value(sig.ret)
        b.emit(instr_struct_new(out, elem_id, [item]))
        b.emit(instr_return(out))
        return true
      }
      _ => ()
    }
  }
  // `exit`：core/env 与 core/async 的进程退出原语，转运行库退出（不返回）。
  if symbol == "exit" {
    if decl.params.length() >= 1 {
      ignore(self.runtime_call(b, "运行库_退出", [取参数(0)], @ir.TUnit, meta))
      b.emit(instr_return_unit())
      return true
    }
  }
  if symbol == "$moonbit.unsafe_make_string" {
    if decl.params.length() >= 2 {
      let len = 取参数(0)
      let ch_text = self.runtime_call(b, "运行库_字符转文本", [取参数(1)], @ir.TText, meta)
      let out = self.runtime_call(b, "运行库_文本倍构", [ch_text, len], @ir.TText, meta)
      b.emit(instr_return(out))
      return true
    }
  }
  if symbol == "$moonbit.unsafe_bytes_sub_string" {
    if decl.params.length() >= 3 {
      let bytes = 取参数(0)
      let start = 取参数(1)
      let len = 取参数(2)
      let empty_idx = self.module.add_constant(@ir.CText(""))
      let empty = b.new_value(@ir.TText)
      b.emit(instr_const_text(empty, empty_idx))
      let acc_slot = b.add_slot(self.fresh("字节串转文本"), @ir.TText, true, false)
      b.emit(instr_slot_write(acc_slot, empty))
      let i_slot = b.add_slot(self.fresh("字节序号"), ty_i32(), true, false)
      b.emit(instr_slot_write(i_slot, self.int_const(b, ty_i32(), 0L)))
      let cond_block = b.add_block(b.fresh_label("字节文本条件"))
      let body_block = b.add_block(b.fresh_label("字节文本体"))
      let step_block = b.add_block(b.fresh_label("字节文本步"))
      let exit_block = b.add_block(b.fresh_label("字节文本出"))
      b.emit(instr_jump(cond_block, []))
      b.set_block(cond_block)
      let i0 = b.new_value(ty_i32())
      b.emit(instr_slot_read(i0, i_slot))
      let cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, cond, i0, len))
      b.emit(instr_cond_jump(cond, body_block, [], exit_block, []))
      b.set_block(body_block)
      let i1 = b.new_value(ty_i32())
      b.emit(instr_slot_read(i1, i_slot))
      let at = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntAdd, at, start, i1))
      let byte = self.runtime_call(b, "运行库_字节串取字节", [bytes, at], ty_i32(), meta)
      let ch_text = self.runtime_call(b, "运行库_字符转文本", [byte], @ir.TText, meta)
      let acc = b.new_value(@ir.TText)
      b.emit(instr_slot_read(acc, acc_slot))
      let next = self.runtime_call(b, "运行库_文本连接", [acc, ch_text], @ir.TText, meta)
      b.emit(instr_slot_write(acc_slot, next))
      b.emit(instr_jump(step_block, []))
      b.set_block(step_block)
      let i2 = b.new_value(ty_i32())
      b.emit(instr_slot_read(i2, i_slot))
      let i_next = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntAdd, i_next, i2, self.int_const(b, ty_i32(), 1L)))
      b.emit(instr_slot_write(i_slot, i_next))
      b.emit(instr_jump(cond_block, []))
      b.set_block(exit_block)
      let out = b.new_value(@ir.TText)
      b.emit(instr_slot_read(out, acc_slot))
      b.emit(instr_return(out))
      return true
    }
  }
  if symbol == "moonbit_rt_get_random" {
    let seed = self.runtime_call(b, "运行库_哈希随机种子", [], ty_i64(), meta)
    let out = lower_coerce(self, b, seed, ty_i64(), ty_i32(), meta)
    b.emit(instr_return(out))
    return true
  }
  if symbol == "%ignore" {
    b.emit(instr_return_unit())
    return true
  }
  // 整数二元原语：算术走 instr_int_bin，比较走 instr_int_cmp。
  match lower_integer_bin_op(symbol) {
    Some(op) => {
      if decl.params.length() >= 2 && sig.params.length() >= 2 {
        // 移位右操作数是移位量（可窄于左操作数，如 `i64_shl : Int64, Int32`）：
        // 两侧整数宽度必须一致，先把移位量强转到左操作数类型。
        let rhs = match op {
          @ir.IntShl | @ir.IntShr =>
            lower_coerce(self, b, 取参数(1), sig.params[1], sig.params[0], meta)
          _ => 取参数(1)
        }
        let r = b.new_value(sig.ret)
        b.emit(instr_int_bin(op, r, 取参数(0), rhs))
        b.emit(instr_return(r))
        return true
      }
    }
    None => ()
  }
  match lower_integer_cmp_op(symbol) {
    Some(pred) => {
      if decl.params.length() >= 2 && sig.params.length() >= 2 {
        let r = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(pred, r, 取参数(0), 取参数(1)))
        b.emit(instr_return(r))
        return true
      }
    }
    None => ()
  }
  // 兜底：按内建目录登记的运行库符号发调用，覆盖尚未逐条实现的原语。
  match @catalog.lookup_builtin_spec(symbol) {
    Some(spec) => if spec.runtime_symbol.length() > 0 {
      let args : Array[@ir.ValueId] = []
      for i in 0..<decl.params.length() {
        args.push(取参数(i))
      }
      let r = self.runtime_call(b, spec.runtime_symbol, args, sig.ret, meta)
      if ty_equal(sig.ret, @ir.TUnit) {
        b.emit(instr_return_unit())
      } else {
        b.emit(instr_return(r))
      }
      return true
    }
    None => ()
  }
  self.report(
    meta,
    "原语函数“" + decl.name + "”的函数体“" + symbol + "”尚未实现对应降级。",
  )
  if ty_equal(sig.ret, @ir.TUnit) {
    b.emit(instr_return_unit())
  } else {
    b.emit(instr_return(lower_default_value(self, b, sig.ret, meta)))
  }
  true
}
