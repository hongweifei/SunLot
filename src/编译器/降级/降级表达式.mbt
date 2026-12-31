fn lower_binary_op_to_ir(op : @sem.BinaryOp) -> IntBinOp? {
  match op {
    @sem.BinaryOp::Add => Some(@ir.IntAdd)
    @sem.BinaryOp::Sub => Some(@ir.IntSub)
    @sem.BinaryOp::Mul => Some(@ir.IntMul)
    @sem.BinaryOp::Div => Some(@ir.IntDiv)
    @sem.BinaryOp::Mod => Some(@ir.IntRem)
    @sem.BinaryOp::BitAnd => Some(@ir.IntAnd)
    @sem.BinaryOp::BitOr => Some(@ir.IntOr)
    @sem.BinaryOp::BitXor => Some(@ir.IntXor)
    @sem.BinaryOp::Shl => Some(@ir.IntShl)
    @sem.BinaryOp::Shr => Some(@ir.IntShr)
    _ => None
  }
}

fn lower_pred_of(op : @sem.BinaryOp) -> Pred {
  match op {
    @sem.BinaryOp::Eq => @ir.PEqual
    @sem.BinaryOp::Ne => @ir.PNotEqual
    @sem.BinaryOp::Lt => @ir.PLess
    @sem.BinaryOp::Le => @ir.PLessEqual
    @sem.BinaryOp::Gt => @ir.PGreater
    @sem.BinaryOp::Ge => @ir.PGreaterEqual
    _ => @ir.PEqual
  }
}

fn lower_assign_op_to_bin(op : @sem.AssignOp) -> @sem.BinaryOp? {
  match op {
    @sem.AssignOp::Assign => None
    @sem.AssignOp::AddAssign => Some(@sem.BinaryOp::Add)
    @sem.AssignOp::SubAssign => Some(@sem.BinaryOp::Sub)
    @sem.AssignOp::MulAssign => Some(@sem.BinaryOp::Mul)
    @sem.AssignOp::DivAssign => Some(@sem.BinaryOp::Div)
    @sem.AssignOp::ModAssign => Some(@sem.BinaryOp::Mod)
    @sem.AssignOp::BitAndAssign => Some(@sem.BinaryOp::BitAnd)
    @sem.AssignOp::BitOrAssign => Some(@sem.BinaryOp::BitOr)
    @sem.AssignOp::BitXorAssign => Some(@sem.BinaryOp::BitXor)
    @sem.AssignOp::ShlAssign => Some(@sem.BinaryOp::Shl)
    @sem.AssignOp::ShrAssign => Some(@sem.BinaryOp::Shr)
  }
}

fn lower_builtin_name(name : String) -> Bool {
  name == "文本长度" || name == "文本取码元" || name == "读内存字节" ||
  name == "写内存字节" || name == "读内存半字" || name == "写内存半字" ||
  name == "读内存双字" || name == "写内存双字" || name == "读内存长字" ||
  name == "写内存长字" || name == "读内存数值" || name == "写内存数值" ||
  name == "读端口字节" || name == "写端口字节" || name == "读端口双字" ||
  name == "写端口双字" || name == "内存屏障" || name == "文本地址" ||
  name == "地址转长整数" ||
  name == "长整数转地址" || name == "文本转长整数" || name == "长整数转文本" ||
  name == "整数转长整数" || name == "长整数转整数" || name == "数值转长整数" ||
  name == "长整数转数值"
}

fn legacy_builtin_param_types(name : String) -> Array[Ty] {
  match name {
    "文本长度" => [@ir.TText]
    "文本取码元" => [@ir.TText, ty_i32()]
    "读内存字节" | "读内存半字" | "读内存双字" | "读内存长字" |
    "读内存数值" => [@ir.TRawPtr]
    "写内存字节" => [@ir.TRawPtr, @ir.TInt(@ir.I8, @ir.Unsigned)]
    "写内存半字" => [@ir.TRawPtr, @ir.TInt(@ir.I16, @ir.Unsigned)]
    "写内存双字" | "写内存长字" => [@ir.TRawPtr, ty_i32()]
    "写内存数值" => [@ir.TRawPtr, ty_f64()]
    "读端口字节" | "读端口双字" => [@ir.TInt(@ir.I16, @ir.Unsigned)]
    "写端口字节" => [@ir.TInt(@ir.I16, @ir.Unsigned), @ir.TInt(@ir.I8, @ir.Unsigned)]
    "写端口双字" => [@ir.TInt(@ir.I16, @ir.Unsigned), ty_i32()]
    "文本地址" => [@ir.TText]
    "地址转长整数" => [@ir.TRawPtr]
    "长整数转地址" => [ty_i64()]
    "文本转长整数" => [@ir.TText]
    "长整数转文本" => [ty_i64()]
    "整数转长整数" => [ty_i32()]
    "长整数转整数" => [ty_i64()]
    "数值转长整数" => [ty_f64()]
    "长整数转数值" => [ty_i64()]
    _ => []
  }
}

fn builtin_legacy_name(func : @builtin.BuiltinFunction) -> String? {
  match func {
    @builtin.BuiltinFunction::AddressToInt64 => Some("地址转长整数")
    @builtin.BuiltinFunction::Int64ToAddress => Some("长整数转地址")
    @builtin.BuiltinFunction::TextToInt64 => Some("文本转长整数")
    @builtin.BuiltinFunction::Int64ToText => Some("长整数转文本")
    @builtin.BuiltinFunction::ToInt64 => Some("整数转长整数")
    @builtin.BuiltinFunction::ToInt32 => Some("长整数转整数")
    @builtin.BuiltinFunction::FloatToInt64 => Some("数值转长整数")
    @builtin.BuiltinFunction::Int64ToDouble => Some("长整数转数值")
    @builtin.BuiltinFunction::TextLength => Some("文本长度")
    @builtin.BuiltinFunction::TextCharAt => Some("文本取码元")
    @builtin.BuiltinFunction::TextCodeUnit => Some("文本取码元")
    _ => None
  }
}

fn LowerCtx::lower_physical_equal(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  args : Array[@sem.Expr],
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  if args.length() != 2 {
    self.report(meta, "物理相等比较需要两个实参。")
    return (self.bool_const(b, false), @ir.TBool)
  }
  let (left, left_ty) = self.lower_expr(b, env, args[0], None)
  let (right, right_ty) = self.lower_expr(b, env, args[1], Some(left_ty))
  let right = lower_coerce(self, b, right, right_ty, left_ty, meta)
  let lw = self.value_to_word(b, left, left_ty, meta)
  let rw = self.value_to_word(b, right, left_ty, meta)
  let result = b.new_value(@ir.TBool)
  b.emit(instr_int_cmp(@ir.PEqual, result, lw, rw))
  (result, @ir.TBool)
}

fn LowerCtx::lower_semantic_builtin(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  func : @builtin.BuiltinFunction,
  args : Array[@sem.Expr],
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  match func {
    @builtin.BuiltinFunction::PhysicalEqual =>
      self.lower_physical_equal(b, env, args, meta)
    @builtin.BuiltinFunction::Assert => {
      // `assert_true` 与名字分派走同一实现：开关关闭时只求值不判。
      if args.length() == 1 {
        if self.assertions_enabled {
          let (value, value_ty) = self.lower_expr(b, env, args[0], Some(@ir.TBool))
          let cond = lower_coerce(self, b, value, value_ty, @ir.TBool, meta)
          let negated = b.new_value(@ir.TBool)
          b.emit(instr_bool_not(negated, cond))
          ignore(self.guard_runtime_error(
            b, meta, negated, 2, "R4001", "断言失败。",
          ))
        } else {
          let (value, _) = self.lower_expr(b, env, args[0], Some(@ir.TBool))
          ignore(value)
        }
      }
      (@ir.ValueId::from_int(-1), @ir.TUnit)
    }
    @builtin.BuiltinFunction::ArrayMakei =>
      self.lower_array_makei_expr(b, env, args, meta, expected)
    @builtin.BuiltinFunction::ToUInt16 | @builtin.BuiltinFunction::ToUInt8 => {
      let target_ty = if func is @builtin.BuiltinFunction::ToUInt16 {
        @ir.TInt(@ir.I16, @ir.Unsigned)
      } else {
        @ir.TInt(@ir.I8, @ir.Unsigned)
      }
      if args.length() == 1 {
        let (value, value_ty) = self.lower_expr(b, env, args[0], Some(ty_i32()))
        let out = lower_coerce(self, b, value, value_ty, target_ty, meta)
        (out, target_ty)
      } else {
        self.report(meta, "整数截断需要一个实参。")
        (lower_default_value(self, b, target_ty, meta), target_ty)
      }
    }
    @builtin.BuiltinFunction::StringParseInt |
    @builtin.BuiltinFunction::StringParseInt64 |
    @builtin.BuiltinFunction::StringParseUint |
    @builtin.BuiltinFunction::StringParseUint64 |
    @builtin.BuiltinFunction::StringParseBool |
    @builtin.BuiltinFunction::StringParseDouble =>
      self.lower_string_parse_builtin(b, env, func, args, meta)
    @builtin.BuiltinFunction::MemReadByte => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "读内存字节", values, meta)
    }
    @builtin.BuiltinFunction::MemWriteByte => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "写内存字节", values, meta)
    }
    @builtin.BuiltinFunction::MemReadHalf => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "读内存半字", values, meta)
    }
    @builtin.BuiltinFunction::MemWriteHalf => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "写内存半字", values, meta)
    }
    @builtin.BuiltinFunction::MemReadWord => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "读内存双字", values, meta)
    }
    @builtin.BuiltinFunction::MemWriteWord => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "写内存双字", values, meta)
    }
    @builtin.BuiltinFunction::MemReadLong => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "读内存长字", values, meta)
    }
    @builtin.BuiltinFunction::MemWriteLong => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "写内存长字", values, meta)
    }
    @builtin.BuiltinFunction::MemReadNumber => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "读内存数值", values, meta)
    }
    @builtin.BuiltinFunction::MemWriteNumber => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "写内存数值", values, meta)
    }
    @builtin.BuiltinFunction::PortReadByte => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "读端口字节", values, meta)
    }
    @builtin.BuiltinFunction::PortWriteByte => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "写端口字节", values, meta)
    }
    @builtin.BuiltinFunction::PortReadWord => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "读端口双字", values, meta)
    }
    @builtin.BuiltinFunction::PortWriteWord => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "写端口双字", values, meta)
    }
    @builtin.BuiltinFunction::MemBarrier => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "内存屏障", values, meta)
    }
    @builtin.BuiltinFunction::TextAddress => {
      let values : Array[@ir.ValueId] = []
      for arg in args {
        let (v, _) = self.lower_expr(b, env, arg, None)
        values.push(v)
      }
      self.lower_builtin(b, "文本地址", values, meta)
    }
    @builtin.BuiltinFunction::IntAbs32 => {
      if args.length() != 1 {
        self.report(meta, "整数绝对值需要一个整数实参。")
        return (self.int_const(b, ty_i32(), 0L), ty_i32())
      }
      let (value, value_ty) = self.lower_expr(b, env, args[0], Some(ty_i32()))
      let value = lower_coerce(self, b, value, value_ty, ty_i32(), meta)
      let shift = self.int_const(b, ty_i32(), 31L)
      let sign = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntShr, sign, value, shift))
      let xor_value = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntXor, xor_value, value, sign))
      let result = b.new_value(ty_i32())
      b.emit(instr_int_bin(@ir.IntSub, result, xor_value, sign))
      (result, ty_i32())
    }
    @builtin.BuiltinFunction::ArrayMakeUninit => {
      if args.length() != 1 {
        self.report(meta, "未初始化数组需要长度实参。")
        return (lower_default_value(self, b, @ir.TArray(@ir.TRawPtr), meta), @ir.TArray(@ir.TRawPtr))
      }
      let (length_value, length_ty) = self.lower_expr(b, env, args[0], Some(ty_i32()))
      let length64 = lower_coerce(self, b, length_value, length_ty, ty_i64(), meta)
      let elem = match self.checked_type_of(meta) {
        Some(@ir.TArray(inner)) => inner
        _ => match expected {
          Some(@ir.TArray(inner)) => inner
          _ => @ir.TRawPtr
        }
      }
      let result_ty = @ir.TArray(elem)
      let result = b.new_value(result_ty)
      b.emit(instr_array_new(result, length64))
      (result, result_ty)
    }
    @builtin.BuiltinFunction::ArrayMake => {
      if args.length() != 2 {
        self.report(meta, "数组分配需要长度与初始值两个实参。")
        return (lower_default_value(self, b, @ir.TArray(@ir.TRawPtr), meta), @ir.TArray(@ir.TRawPtr))
      }
      let (length_value, length_ty) = self.lower_expr(b, env, args[0], Some(ty_i32()))
      let length64 = lower_coerce(self, b, length_value, length_ty, ty_i64(), meta)
      let (initial_value, initial_ty) = self.lower_expr(b, env, args[1], None)
      let result_ty = @ir.TArray(initial_ty)
      let result = b.new_value(result_ty)
      b.emit(instr_array_new(result, length64))
      let initial = lower_coerce(self, b, initial_value, initial_ty, initial_ty, meta)
      let zero = self.int_const(b, ty_i64(), 0L)
      let one = self.int_const(b, ty_i64(), 1L)
      let header = b.add_block(b.fresh_label("数组填充头"))
      let body = b.add_block(b.fresh_label("数组填充体"))
      let done = b.add_block(b.fresh_label("数组填充尾"))
      let index_slot = b.add_slot(self.fresh("数组填充"), ty_i64(), true, false)
      b.emit(instr_slot_write(index_slot, zero))
      b.emit(instr_jump(header, []))
      b.set_block(header)
      let current = b.new_value(ty_i64())
      b.emit(instr_slot_read(current, index_slot))
      let cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, cond, current, length64))
      b.emit(instr_cond_jump(cond, body, [], done, []))
      b.set_block(body)
      let fill = b.new_value(ty_i64())
      b.emit(instr_slot_read(fill, index_slot))
      b.emit(instr_array_set(result, fill, initial))
      let next_index = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, next_index, fill, one))
      b.emit(instr_slot_write(index_slot, next_index))
      b.emit(instr_jump(header, []))
      b.set_block(done)
      (result, result_ty)
    }
    @builtin.BuiltinFunction::FixedArrayMake => {
      if args.length() == 1 {
        let (length_value, length_ty) = self.lower_expr(b, env, args[0], Some(ty_i32()))
        let length_value = lower_coerce(self, b, length_value, length_ty, ty_i64(), meta)
        let elem = match self.checked_type_of(meta) {
          Some(@ir.TFixedArray(inner, _)) => inner
          _ => match expected {
            Some(@ir.TFixedArray(inner, _)) => inner
            _ => @ir.TRawPtr
          }
        }
        let raw = self.runtime_call(b, "运行库_定长数组新建", [length_value], @ir.TRawPtr, meta)
        let result_ty = @ir.TFixedArray(elem, 0)
        let result = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
        return (result, result_ty)
      }
      if args.length() != 2 {
        self.report(meta, "定长数组新建需要长度与初始值两个实参。")
        return (lower_default_value(self, b, @ir.TFixedArray(@ir.TRawPtr, 0), meta), @ir.TFixedArray(@ir.TRawPtr, 0))
      }
      let (length_value, length_ty) = self.lower_expr(b, env, args[0], Some(ty_i32()))
      let length_value = lower_coerce(self, b, length_value, length_ty, ty_i64(), meta)
      // 元素类型优先取调用点已检查的类型或期望类型：`FixedArray::make(n, 0)`
      // 的初始值字面量默认推断成整数32，若据此定元素类型会与字段类型不符。
      let expected_elem = match self.checked_type_of(meta) {
        Some(@ir.TFixedArray(inner, _)) => Some(inner)
        _ => match expected {
          Some(@ir.TFixedArray(inner, _)) => Some(inner)
          _ => None
        }
      }
      let (initial_value, initial_ty) = self.lower_expr(b, env, args[1], expected_elem)
      let initial_word = self.value_to_word(b, initial_value, initial_ty, meta)
      let raw = self.runtime_call(b, "运行库_定长数组新建", [length_value], @ir.TRawPtr, meta)
      let zero = self.int_const(b, ty_i64(), 0L)
      let _ = self.runtime_call(
        b, "运行库_定长数组填充", [raw, zero, length_value, initial_word], @ir.TUnit, meta,
      )
      let elem_ty = match expected_elem {
        Some(inner) => inner
        None => initial_ty
      }
      let result_ty = @ir.TFixedArray(elem_ty, 0)
      let result = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
      (result, result_ty)
    }
    @builtin.BuiltinFunction::FixedArrayMakeAndBlit => {
      if args.length() < 4 {
        self.report(meta, "定长数组分配复制至少需要四个实参。")
        return (lower_default_value(self, b, @ir.TFixedArray(@ir.TRawPtr, 0), meta), @ir.TFixedArray(@ir.TRawPtr, 0))
      }
      let (src, src_ty) = self.lower_expr(b, env, args[0], None)
      let elem_ty = match src_ty {
        @ir.TFixedArray(elem, _) => elem
        _ => @ir.TRawPtr
      }
      let (allocate_len, allocate_ty) = self.lower_expr(b, env, args[1], Some(ty_i32()))
      let allocate_len = lower_coerce(self, b, allocate_len, allocate_ty, ty_i64(), meta)
      let (init_value, init_ty) = self.lower_expr(b, env, args[2], Some(elem_ty))
      let init_word = lower_coerce(self, b, init_value, init_ty, ty_i64(), meta)
      let (copy_len, copy_ty) = self.lower_expr(b, env, args[3], Some(ty_i32()))
      let copy_len = lower_coerce(self, b, copy_len, copy_ty, ty_i64(), meta)
      let src_offset = if args.length() >= 5 {
        let (v, vt) = self.lower_expr(b, env, args[4], Some(ty_i32()))
        lower_coerce(self, b, v, vt, ty_i64(), meta)
      } else {
        self.int_const(b, ty_i64(), 0L)
      }
      let dst_offset = if args.length() >= 6 {
        let (v, vt) = self.lower_expr(b, env, args[5], Some(ty_i32()))
        lower_coerce(self, b, v, vt, ty_i64(), meta)
      } else {
        self.int_const(b, ty_i64(), 0L)
      }
      let raw = self.runtime_call(b, "运行库_定长数组新建", [allocate_len], @ir.TRawPtr, meta)
      let zero = self.int_const(b, ty_i64(), 0L)
      let _ = self.runtime_call(
        b, "运行库_定长数组填充", [raw, zero, allocate_len, init_word], @ir.TUnit, meta,
      )
      let _ = self.runtime_call(
        b, "运行库_定长数组复制",
        [raw, dst_offset, src, src_offset, copy_len], @ir.TUnit, meta,
      )
      let result_ty = @ir.TFixedArray(elem_ty, 0)
      let result = lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
      (result, result_ty)
    }
    @builtin.BuiltinFunction::BytesMake => {
      if args.length() != 2 {
        self.report(meta, "创建字节串需要长度与初始字节两个实参。")
        return (lower_default_value(self, b, @ir.TBytes, meta), @ir.TBytes)
      }
      let (len_val, len_ty) = self.lower_expr(b, env, args[0], Some(ty_i32()))
      let len64 = lower_coerce(self, b, len_val, len_ty, ty_i64(), meta)
      let (fill_val, fill_ty) = self.lower_expr(
        b, env, args[1], Some(@ir.TInt(@ir.I8, @ir.Unsigned)),
      )
      let fill = lower_coerce(
        self, b, fill_val, fill_ty, ty_i32(), meta,
      )
      let raw = self.runtime_call(
        b, "运行库_字节串新建", [len64], @ir.TRawPtr, meta,
      )
      let bytes = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TBytes, meta)
      let zero = self.int_const(b, ty_i64(), 0L)
      let one = self.int_const(b, ty_i64(), 1L)
      let header = b.add_block(b.fresh_label("字节串填充头"))
      let body = b.add_block(b.fresh_label("字节串填充体"))
      let done = b.add_block(b.fresh_label("字节串填充尾"))
      let idx_slot = b.add_slot(self.fresh("字节串填充"), ty_i64(), true, false)
      b.emit(instr_slot_write(idx_slot, zero))
      b.emit(instr_jump(header, []))
      b.set_block(header)
      let current = b.new_value(ty_i64())
      b.emit(instr_slot_read(current, idx_slot))
      let cond = b.new_value(@ir.TBool)
      b.emit(instr_int_cmp(@ir.PLess, cond, current, len64))
      b.emit(instr_cond_jump(cond, body, [], done, []))
      b.set_block(body)
      let index = b.new_value(ty_i64())
      b.emit(instr_slot_read(index, idx_slot))
      let _ = self.runtime_call(
        b, "运行库_字节串设置字节", [bytes, index, fill], @ir.TUnit, meta,
      )
      let next = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, next, index, one))
      b.emit(instr_slot_write(idx_slot, next))
      b.emit(instr_jump(header, []))
      b.set_block(done)
      (bytes, @ir.TBytes)
    }
    @builtin.BuiltinFunction::BytesFromArray => {
      if args.length() != 1 {
        self.report(meta, "字节串自数组需要一个实参。")
        return (lower_default_value(self, b, @ir.TBytes, meta), @ir.TBytes)
      }
      let (arr, arr_ty) = self.lower_expr(b, env, args[0], None)
      if arr_ty is @ir.TArrayView(_, _) {
        let raw = self.runtime_call(
          b, "运行库_数组视图转字节串", [arr], @ir.TRawPtr, meta,
        )
        let result = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TBytes, meta)
        return (result, @ir.TBytes)
      }
      let (array, len32) = match arr_ty {
        @ir.TArray(elem) =>
          (arr, self.runtime_call(b, "运行库_数组长度", [arr], ty_i32(), meta))
        @ir.TFixedArray(elem, _) => {
          let raw_array = self.runtime_call(
            b, "运行库_定长数组转数组", [arr], @ir.TRawPtr, meta,
          )
          let arr_ty = @ir.TArray(elem)
          let array = lower_coerce(self, b, raw_array, @ir.TRawPtr, arr_ty, meta)
          (array, self.runtime_call(b, "运行库_数组长度", [array], ty_i32(), meta))
        }
        _ => {
          self.report(meta, "字节串自数组参数必须为数组视图。")
          (arr, self.int_const(b, ty_i32(), 0L))
        }
      }
      let len64 = lower_coerce(self, b, len32, ty_i32(), ty_i64(), meta)
      let raw = self.runtime_call(
        b, "运行库_字节串复制自数组", [array, len64], @ir.TRawPtr, meta,
      )
      let result = lower_coerce(self, b, raw, @ir.TRawPtr, @ir.TBytes, meta)
      (result, @ir.TBytes)
    }
    @builtin.BuiltinFunction::V128Make => {
      let result_ty = @ir.TVector(@ir.V128Bits)
      if args.length() != 2 {
        self.report(meta, "128 位向量构造需要两个长整数实参。")
        return (lower_default_value(self, b, result_ty, meta), result_ty)
      }
      let (low_raw, low_ty) = self.lower_expr(b, env, args[0], Some(ty_i64()))
      let low = lower_coerce(self, b, low_raw, low_ty, ty_i64(), meta)
      let (high_raw, high_ty) = self.lower_expr(b, env, args[1], Some(ty_i64()))
      let high = lower_coerce(self, b, high_raw, high_ty, ty_i64(), meta)
      let result = b.new_value(result_ty)
      b.emit(instr_vector_make(result, low, high))
      (result, result_ty)
    }
    @builtin.BuiltinFunction::V128Splat => {
      let result_ty = @ir.TVector(@ir.V128Bits)
      if args.length() != 1 {
        self.report(meta, "128 位向量广播需要一个数值实参。")
        return (lower_default_value(self, b, result_ty, meta), result_ty)
      }
      let (scalar, scalar_ty) = self.lower_expr(b, env, args[0], Some(ty_f64()))
      let wide = lower_coerce(self, b, scalar, scalar_ty, ty_f64(), meta)
      let bits = b.new_value(ty_i64())
      b.emit(instr_convert(@ir.Bitcast, bits, wide))
      let result = b.new_value(result_ty)
      b.emit(instr_vector_splat(result, bits, @ir.V128Bits))
      (result, result_ty)
    }
    @builtin.BuiltinFunction::ArrayViewLength => {
      if args.length() != 1 {
        self.report(meta, "表视图长度需要一个实参。")
        return (self.int_const(b, ty_i32(), 0L), ty_i32())
      }
      let (view, view_ty) = self.lower_expr(b, env, args[0], None)
      let result = match view_ty {
        @ir.TArray(_) =>
          self.runtime_call(b, "运行库_数组长度", [view], ty_i32(), meta)
        @ir.TFixedArray(_, _) =>
          self.runtime_call(b, "运行库_定长数组长度", [view], ty_i32(), meta)
        @ir.TArrayView(_, _) =>
          self.runtime_call(b, "运行库_数组视图长度", [view], ty_i32(), meta)
        _ => {
          self.report(meta, "表视图长度实参必须为表、定长表或表视图类型。")
          self.int_const(b, ty_i32(), 0L)
        }
      }
      (result, ty_i32())
    }
    @builtin.BuiltinFunction::ArrayViewGet => {
      if args.length() != 2 {
        self.report(meta, "表视图取需要一个视图与一个索引实参。")
        return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
      }
      let (raw_view, source_ty) = self.lower_expr(b, env, args[0], None)
      let (elem_ty, view) = match source_ty {
        @ir.TArrayView(elem, _) => (elem, raw_view)
        @ir.TArray(elem) | @ir.TFixedArray(elem, _) => {
          let target_ty = @ir.TArrayView(elem, @ir.ViewReadOnly)
          (elem, lower_coerce(self, b, raw_view, source_ty, target_ty, meta))
        }
        _ => {
          self.report(meta, "表视图取首实参必须为表、定长表或表视图类型。")
          (@ir.TRawPtr, raw_view)
        }
      }
      let (idx, idx_ty) = self.lower_expr(b, env, args[1], Some(ty_i64()))
      let index = lower_coerce(self, b, idx, idx_ty, ty_i64(), meta)
      let raw = self.runtime_call(
        b, "运行库_数组视图取", [view, index], ty_i64(), meta,
      )
      let result = self.ty_from_i64_bits(b, raw, elem_ty, meta)
      (result, elem_ty)
    }
    @builtin.BuiltinFunction::MutArrayViewSet => {
      if args.length() != 3 {
        self.report(meta, "可变表视图置需要视图、索引与值三个实参。")
        return (-1, @ir.TUnit)
      }
      let (view, view_ty) = self.lower_expr(b, env, args[0], None)
      let elem_ty = match view_ty {
        @ir.TArrayView(elem, _) => elem
        _ => {
          self.report(meta, "可变表视图置首实参必须为表视图类型。")
          @ir.TRawPtr
        }
      }
      let (idx, idx_ty) = self.lower_expr(b, env, args[1], Some(ty_i64()))
      let index = lower_coerce(self, b, idx, idx_ty, ty_i64(), meta)
      let (value, value_ty) = self.lower_expr(b, env, args[2], Some(elem_ty))
      let coerced = lower_coerce(self, b, value, value_ty, elem_ty, meta)
      let word = self.value_to_word(b, coerced, elem_ty, meta)
      let _ = self.runtime_call(
        b, "运行库_数组视图置", [view, index, word], @ir.TUnit, meta,
      )
      (-1, @ir.TUnit)
    }
    @builtin.BuiltinFunction::BytesViewLength => {
      if args.length() != 1 {
        self.report(meta, "字节视图长度需要一个实参。")
        return (self.int_const(b, ty_i32(), 0L), ty_i32())
      }
      let (view, view_ty) = self.lower_expr(b, env, args[0], None)
      let result = match view_ty {
        @ir.TBytesView =>
          self.runtime_call(b, "运行库_字节视图长度", [view], ty_i32(), meta)
        _ => {
          self.report(meta, "字节视图长度实参必须为字节视图类型。")
          self.int_const(b, ty_i32(), 0L)
        }
      }
      (result, ty_i32())
    }
    @builtin.BuiltinFunction::StringViewLength => {
      if args.length() != 1 {
        self.report(meta, "文本视图长度需要一个实参。")
        return (self.int_const(b, ty_i32(), 0L), ty_i32())
      }
      let (view, view_ty) = self.lower_expr(b, env, args[0], None)
      let result = match view_ty {
        @ir.TStringView =>
          self.runtime_call(b, "运行库_文本视图长度", [view], ty_i32(), meta)
        _ => {
          self.report(meta, "文本视图长度实参必须为文本视图类型。")
          self.int_const(b, ty_i32(), 0L)
        }
      }
      (result, ty_i32())
    }
    @builtin.BuiltinFunction::RefNew => {
      if args.length() != 1 {
        self.report(meta, "引用单元新建需要一个实参。")
        let result_ty = match expected {
          Some(@ir.TRefCell(_) as found) => found
          _ => @ir.TRefCell(@ir.TRawPtr)
        }
        return (lower_default_value(self, b, result_ty, meta), result_ty)
      }
      let expected_inner : Ty? = match expected {
        Some(@ir.TRefCell(inner)) => Some(inner)
        _ => None
      }
      let (value, value_ty) = self.lower_expr(b, env, args[0], expected_inner)
      let inner_ty = match expected_inner {
        Some(inner) => inner
        None => value_ty
      }
      let coerced = lower_coerce(self, b, value, value_ty, inner_ty, meta)
      let result_ty = @ir.TRefCell(inner_ty)
      let result = b.new_value(result_ty)
      b.emit(instr_ref_cell_new(result, coerced))
      (result, result_ty)
    }
    @builtin.BuiltinFunction::RefGet => {
      if args.length() != 1 {
        self.report(meta, "引用单元读取需要一个实参。")
        return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
      }
      let (cell, cell_ty) = self.lower_expr(b, env, args[0], None)
      match cell_ty {
        @ir.TRefCell(inner) => {
          let result = b.new_value(inner)
          b.emit(instr_ref_cell_get(result, cell))
          (result, inner)
        }
        _ => {
          self.report(meta, "引用单元读取实参必须为引用单元类型。")
          (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
        }
      }
    }
    @builtin.BuiltinFunction::Ignore => {
      for arg in args {
        let _ = self.lower_expr(b, env, arg, None)
      }
      (-1, @ir.TUnit)
    }
    @builtin.BuiltinFunction::Panic => {
      let text = if args.length() == 1 {
        let (value, value_ty) = self.lower_expr(b, env, args[0], Some(@ir.TText))
        lower_coerce(self, b, value, value_ty, @ir.TText, meta)
      } else {
        let empty_index = self.module.add_constant(@ir.CText(""))
        let empty = b.new_value(@ir.TText)
        b.emit(instr_const_text(empty, empty_index))
        empty
      }
      self.emit_runtime_error_text(b, meta, 2, "R2001", text)
      (-1, @ir.TUnit)
    }
    @builtin.BuiltinFunction::Println | @builtin.BuiltinFunction::Eprintln => {
      let stderr = func == @builtin.BuiltinFunction::Eprintln
      for arg in args {
        let (value, value_ty) = self.lower_expr(b, env, arg, None)
        let text = self.to_text(b, value, value_ty, meta)
        if stderr {
          let _ = self.runtime_call(b, "写出错误", [text], @ir.TUnit, meta)
        } else {
          let _ = self.runtime_call(b, "写出文本", [text], @ir.TUnit, meta)
          let _ = self.runtime_call(b, "写出换行", [], @ir.TUnit, meta)
        }
      }
      (-1, @ir.TUnit)
    }
    @builtin.BuiltinFunction::WriteError => {
      if args.length() == 1 {
        let (value, value_ty) = self.lower_expr(b, env, args[0], Some(@ir.TText))
        let text = lower_coerce(self, b, value, value_ty, @ir.TText, meta)
        let _ = self.runtime_call(b, "写出错误", [text], @ir.TUnit, meta)
      } else {
        self.report(meta, "写出错误需要一个文本实参。")
      }
      (-1, @ir.TUnit)
    }
    @builtin.BuiltinFunction::Exit => {
      if args.length() == 1 {
        let (value, value_ty) = self.lower_expr(b, env, args[0], Some(ty_i32()))
        let code = self.guard_exit_code(b, meta, value, value_ty)
        let _ = self.runtime_call(b, "运行库_设置退出码", [code], @ir.TUnit, meta)
      } else {
        self.report(meta, "设置退出码需要一个整数实参。")
      }
      (-1, @ir.TUnit)
    }
    _ => match builtin_legacy_name(func) {
      Some(legacy_name) => {
        let expected_args = legacy_builtin_param_types(legacy_name)
        let values : Array[@ir.ValueId] = []
        for i in 0..<args.length() {
          let expected = if i < expected_args.length() {
            Some(expected_args[i])
          } else {
            None
          }
          let (value, value_ty) = self.lower_expr(b, env, args[i], expected)
          let coerced = if i < expected_args.length() {
            lower_coerce(self, b, value, value_ty, expected_args[i], meta)
          } else {
            value
          }
          values.push(coerced)
        }
        self.lower_builtin(b, legacy_name, values, meta)
      }
      None => {
        self.report(meta, "当前降级尚未支持内建函数“" + @builtin.builtin_function_rule_name(func) + "”。")
        let result_ty = match expected {
          Some(ty) => ty
          None => @ir.TRawPtr
        }
        (lower_default_value(self, b, result_ty, meta), result_ty)
      }
    }
  }
}

fn LowerCtx::lower_builtin(
  self : LowerCtx,
  b : FuncBuilder,
  name : String,
  args : Array[@ir.ValueId],
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let i32 = ty_i32()
  let i64 = ty_i64()
  let port_ty = @ir.TInt(@ir.I16, @ir.Unsigned)
  match name {
    "读内存字节" => {
      let r = b.new_value(@ir.TInt(@ir.I8, @ir.Unsigned))
      b.emit(instr_mem_load(r, args[0], @ir.W8, false))
      (r, @ir.TInt(@ir.I8, @ir.Unsigned))
    }
    "写内存字节" => {
      let value = lower_coerce(
        self, b, args[1], b.value_ty(args[1]), @ir.TInt(@ir.I8, @ir.Unsigned), meta,
      )
      b.emit(instr_mem_store(args[0], value, @ir.W8))
      (-1, @ir.TUnit)
    }
    "读内存半字" => {
      let r = b.new_value(@ir.TInt(@ir.I16, @ir.Unsigned))
      b.emit(instr_mem_load(r, args[0], @ir.W16, false))
      (r, @ir.TInt(@ir.I16, @ir.Unsigned))
    }
    "写内存半字" => {
      let value = lower_coerce(
        self, b, args[1], b.value_ty(args[1]), @ir.TInt(@ir.I16, @ir.Unsigned), meta,
      )
      b.emit(instr_mem_store(args[0], value, @ir.W16))
      (-1, @ir.TUnit)
    }
    "读内存双字" => {
      let r = b.new_value(i32)
      b.emit(instr_mem_load(r, args[0], @ir.W32, true))
      (r, i32)
    }
    "写内存双字" => {
      let value = lower_coerce(self, b, args[1], b.value_ty(args[1]), i32, meta)
      b.emit(instr_mem_store(args[0], value, @ir.W32))
      (-1, @ir.TUnit)
    }
    "读内存长字" => {
      let r = b.new_value(i64)
      b.emit(instr_mem_load(r, args[0], @ir.W64, true))
      (r, i64)
    }
    "写内存长字" => {
      let value = lower_coerce(self, b, args[1], b.value_ty(args[1]), i64, meta)
      b.emit(instr_mem_store(args[0], value, @ir.W64))
      (-1, @ir.TUnit)
    }
    "读内存数值" => {
      let bits = b.new_value(i64)
      b.emit(instr_mem_load(bits, args[0], @ir.W64, false))
      let r = b.new_value(ty_f64())
      b.emit(instr_convert(@ir.Bitcast, r, bits))
      (r, ty_f64())
    }
    "写内存数值" => {
      let value = lower_coerce(self, b, args[1], b.value_ty(args[1]), ty_f64(), meta)
      let bits = b.new_value(i64)
      b.emit(instr_convert(@ir.Bitcast, bits, value))
      b.emit(instr_mem_store(args[0], bits, @ir.W64))
      (-1, @ir.TUnit)
    }
    "读端口字节" | "写端口字节" | "读端口双字" | "写端口双字" => {
      // 端口 I/O 只有 x86 架构具备硬件能力；其它目标在编译期直接报诊断，
      // 不发射会在运行期触发的特权指令。
      if self.arch != "x86_64" {
        self.report(meta, "端口访问只支持 x86 架构，当前目标架构为“" + self.arch + "”。")
        let fallback_ty = if name == "读端口字节" {
          @ir.TInt(@ir.I8, @ir.Unsigned)
        } else if name == "读端口双字" {
          ty_i32()
        } else {
          @ir.TUnit
        }
        return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
      }
      let port = lower_coerce(self, b, args[0], b.value_ty(args[0]), port_ty, meta)
      if name == "读端口字节" {
        let r = b.new_value(@ir.TInt(@ir.I8, @ir.Unsigned))
        b.emit(instr_port_read(r, port, @ir.W8))
        (r, @ir.TInt(@ir.I8, @ir.Unsigned))
      } else if name == "读端口双字" {
        let r = b.new_value(i32)
        b.emit(instr_port_read(r, port, @ir.W32))
        (r, i32)
      } else {
        let width = if name == "写端口字节" { @ir.W8 } else { @ir.W32 }
        let value_ty = if name == "写端口字节" { @ir.TInt(@ir.I8, @ir.Unsigned) } else { i32 }
        let value = lower_coerce(self, b, args[1], b.value_ty(args[1]), value_ty, meta)
        b.emit(instr_port_write(port, value, width))
        (-1, @ir.TUnit)
      }
    }
    "内存屏障" => {
      b.emit(instr_mem_barrier())
      (-1, @ir.TUnit)
    }
    "文本地址" => {
      // 文本对象载荷依次为长度与 UTF-16 码元；数据起始地址由目标布局给出。
      let ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, ptr, args[0]))
      let offset = self.int_const(b, i64, self.module.layout.sequence_data_offset().to_int64())
      let r = b.new_value(@ir.TRawPtr)
      b.emit(instr_ptr_offset(r, ptr, offset))
      (r, @ir.TRawPtr)
    }
    "文本长度" => {
      let r = b.new_value(i32)
      b.emit(instr_text_len(r, args[0]))
      (r, i32)
    }
    "文本取码元" => {
      let r = b.new_value(i32)
      b.emit(instr_text_code_unit_at(r, args[0], args[1]))
      (r, i32)
    }
    "地址转长整数" => {
      let r = b.new_value(i64)
      b.emit(instr_convert(@ir.PtrToInt, r, args[0]))
      (r, i64)
    }
    "长整数转地址" => {
      let r = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, r, args[0]))
      (r, @ir.TRawPtr)
    }
    "文本转长整数" => {
      let p = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, p, args[0]))
      let r = b.new_value(i64)
      b.emit(instr_convert(@ir.PtrToInt, r, p))
      (r, i64)
    }
    "长整数转文本" => {
      let p = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, p, args[0]))
      let r = b.new_value(@ir.TText)
      b.emit(instr_convert(@ir.PtrToRef, r, p))
      (r, @ir.TText)
    }
    "整数转长整数" => {
      let r = b.new_value(i64)
      b.emit(instr_convert(@ir.IntExtend, r, args[0]))
      (r, i64)
    }
    "长整数转整数" => {
      let r = b.new_value(i32)
      b.emit(instr_convert(@ir.IntTrunc, r, args[0]))
      (r, i32)
    }
    "数值转长整数" => {
      let r = b.new_value(i64)
      b.emit(instr_convert(@ir.FloatToInt, r, args[0]))
      (r, i64)
    }
    "长整数转数值" => {
      let r = b.new_value(ty_f64())
      b.emit(instr_convert(@ir.IntToFloat, r, args[0]))
      (r, ty_f64())
    }
    _ => {
      self.report(meta, "未知内建原语“" + name + "”。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
}

fn LowerCtx::infer_expr_type(
  self : LowerCtx,
  env : Array[LowerVar],
  expr : @sem.Expr,
) -> Ty? {
  match expr.kind {
    @sem.ExprKind::Var(name) => {
      let mut lookup = env.length()
      while lookup > 0 {
        lookup = lookup - 1
        if env[lookup].name == name {
          return Some(env[lookup].ty)
        }
      }
      match self.globals.get(name) {
        Some(ty) => return Some(ty)
        None => ()
      }
      match self.find_sig(name) {
        Some(sig) if sig.params.length() == 0 => return Some(sig.ret)
        _ => ()
      }
      match self.checked_type_of(expr.meta) {
        Some(ty) => return Some(ty)
        None => ()
      }
    }
    _ => match self.checked_type_of(expr.meta) {
      Some(ty) => return Some(ty)
      None => ()
    }
  }
  match expr.kind {
    @sem.ExprKind::Literal(lit) => match lit {
      @sem.Literal::Unit => Some(@ir.TUnit)
      @sem.Literal::Bool(_) => Some(@ir.TBool)
      @sem.Literal::Int(_) => Some(ty_i32())
      @sem.Literal::UInt(_) => Some(ty_u32())
      @sem.Literal::Byte(_) => Some(@ir.TInt(@ir.I8, @ir.Unsigned))
      @sem.Literal::Int64(_) => Some(ty_i64())
      @sem.Literal::UInt64(_) => Some(ty_u64())
      @sem.Literal::Float(_) => Some(ty_f64())
      @sem.Literal::Char(_) => Some(@ir.TChar)
      @sem.Literal::String(_) => Some(@ir.TText)
      @sem.Literal::Bytes(_) => Some(@ir.TBytes)
      @sem.Literal::BigInt(_) => self.checked_type_of(expr.meta)
    }
    @sem.ExprKind::StringInterp(_) => Some(@ir.TText)
    @sem.ExprKind::Var(name) => {
      let mut lookup = env.length()
      while lookup > 0 {
        lookup = lookup - 1
        if env[lookup].name == name {
          return Some(env[lookup].ty)
        }
      }
      match self.globals.get(name) {
        Some(ty) => Some(ty)
        None => match self.find_sig(name) {
          Some(sig) if sig.params.length() == 0 => Some(sig.ret)
          _ => None
        }
      }
    }
    @sem.ExprKind::Binary(bin) => {
      let left = self.infer_expr_type(env, bin.left)
      let right = self.infer_expr_type(env, bin.right)
      match bin.op {
        @sem.BinaryOp::Eq | @sem.BinaryOp::Ne | @sem.BinaryOp::Lt | @sem.BinaryOp::Le
        | @sem.BinaryOp::Gt | @sem.BinaryOp::Ge | @sem.BinaryOp::And | @sem.BinaryOp::Or =>
          Some(@ir.TBool)
        @sem.BinaryOp::Add => match (left, right) {
          (Some(@ir.TText), _) | (_, Some(@ir.TText)) => Some(@ir.TText)
          (Some(ty), _) => Some(ty)
          (_, Some(ty)) => Some(ty)
          _ => None
        }
        _ => match left {
          Some(ty) => Some(ty)
          None => right
        }
      }
    }
    @sem.ExprKind::Unary(un) => match un.op {
      @sem.UnaryOp::Not => Some(@ir.TBool)
      _ => self.infer_expr_type(env, un.operand)
    }
    @sem.ExprKind::Call(call) => match call.callee.kind {
      @sem.ExprKind::Var(name) => {
        match self.find_sig(name) {
          Some(sig) => Some(sig.ret)
          None => if lower_builtin_name(name) {
            match name {
              "地址转长整数" | "整数转长整数" | "数值转长整数" => Some(ty_i64())
              "长整数转整数" => Some(ty_i32())
              "长整数转文本" => Some(@ir.TText)
              "长整数转地址" => Some(@ir.TRawPtr)
              "长整数转数值" => Some(ty_f64())
              "写内存长字" | "写内存双字" | "写内存半字" | "写内存字节" | "写内存数值" => Some(@ir.TUnit)
              "文本长度" | "文本取码元" => Some(ty_i32())
              _ => None
            }
          } else if self.ctor_owner.get(name) is Some(_) {
            Some(@ir.TRawPtr)
          } else {
            None
          }
        }
      }
      @sem.ExprKind::Member(member) => match member.object.kind {
        @sem.ExprKind::Var(obj) => {
          let combined = obj + "." + member.member_name
          match self.find_sig(combined) {
            Some(sig) => Some(sig.ret)
            None => match self.find_sig(member.member_name) {
              Some(sig) => Some(sig.ret)
              None => None
            }
          }
        }
        _ => None
      }
      _ => None
    }
    @sem.ExprKind::ArrayLiteral(arr) => {
      let elem = if arr.elements.length() > 0 {
        match self.infer_expr_type(env, arr.elements[0]) {
          Some(t) => t
          None => @ir.TRawPtr
        }
      } else {
        @ir.TRawPtr
      }
      if arr.is_fixed {
        Some(@ir.TFixedArray(elem, 0))
      } else {
        Some(@ir.TArray(elem))
      }
    }
    @sem.ExprKind::Tuple(items) => {
      let tys : Array[Ty] = []
      for item in items {
        match self.infer_expr_type(env, item) {
          Some(t) => tys.push(t)
          None => tys.push(@ir.TRawPtr)
        }
      }
      Some(@ir.TTuple(tys))
    }
    @sem.ExprKind::Member(member) => {
      match self.infer_expr_type(env, member.object) {
        Some(@ir.TStruct(id)) => {
          let idx = self.field_index(self.struct_name_of(id), member.member_name)
          if idx >= 0 {
            Some(self.struct_field_ty(id, idx))
          } else {
            None
          }
        }
        Some(@ir.TEnum(id)) => {
          let (idx, fty) = self.enum_payload_field(id, member.member_name)
          if idx >= 0 {
            Some(fty)
          } else if member.member_name == "枚举序" {
            Some(ty_i32())
          } else if member.member_name == "枚举名" {
            Some(@ir.TText)
          } else {
            None
          }
        }
        Some(@ir.TError(_)) => match member.member_name {
          "说明" | "message" | "代码" | "code" => Some(@ir.TText)
          _ => None
        }
        Some(ty) => match member.member_name {
          "length" | "长度" => Some(ty_i32())
          "start" | "end" => Some(ty_i64())
          "str" | "text" => Some(@ir.TText)
          "bytes" => Some(@ir.TBytes)
          "buf" => match ty {
            @ir.TArrayView(elem, _) => Some(@ir.TArray(elem))
            _ => None
          }
          _ => None
        }
        None => None
      }
    }
    @sem.ExprKind::Index(index) => {
      match self.infer_expr_type(env, index.object) {
        Some(@ir.TArray(elem)) | Some(@ir.TFixedArray(elem, _)) |
        Some(@ir.TArrayView(elem, _)) | Some(@ir.TMap(_, elem)) => Some(elem)
        Some(@ir.TText) => Some(@ir.TInt(@ir.I16, @ir.Unsigned))
        Some(@ir.TBytes) => Some(@ir.TInt(@ir.I8, @ir.Unsigned))
        Some(@ir.TStringView) => Some(@ir.TInt(@ir.I16, @ir.Unsigned))
        Some(@ir.TBytesView) => Some(@ir.TInt(@ir.I8, @ir.Unsigned))
        Some(@ir.TTuple(tys)) => match index.index.kind {
          @sem.ExprKind::Literal(@sem.Literal::Int(i)) =>
            if i >= 0 && i < tys.length() {
              Some(tys[i])
            } else {
              None
            }
          _ => None
        }
        _ => None
      }
    }
    @sem.ExprKind::ListComprehension(comp) => {
      let body_ty = match self.infer_expr_type(env, comp.body) {
        Some(ty) => ty
        None => @ir.TRawPtr
      }
      Some(@ir.TArray(body_ty))
    }
    @sem.ExprKind::MapLiteral(_) => Some(@ir.TMap(@ir.TRawPtr, @ir.TRawPtr))
    @sem.ExprKind::StructLiteral(lit) => match lit.type_name {
      Some(name) => match self.struct_ids.get(name) {
        Some(id) => Some(@ir.TStruct(id))
        None => None
      }
      None => None
    }
    @sem.ExprKind::EnumLiteral(lit) => {
      let owner = self.enum_case_owner(lit.constructor)
      if owner >= 0 {
        Some(@ir.TEnum(owner))
      } else {
        None
      }
    }
    @sem.ExprKind::IfExpr(ifexpr) => {
      match ifexpr.then_block.tail {
        Some(e) => self.infer_expr_type(env, e)
        None => Some(@ir.TUnit)
      }
    }
    @sem.ExprKind::BlockExpr(block) => match block.tail {
      Some(e) => self.infer_expr_type(env, e)
      None => Some(@ir.TUnit)
    }
    @sem.ExprKind::Constraint(c) => Some(self.resolve_type(c.type_expr))
    @sem.ExprKind::Conversion(c) => {
      let fake : @sem.TypeExpr = {
        kind: @sem.TypeKind::Named(c.type_name, None, []),
        meta: expr.meta,
      }
      Some(self.resolve_type(fake))
    }
    @sem.ExprKind::Closure(cl) => {
      let ps : Array[Ty] = []
      for p in cl.params {
        match p.type_expr {
          Some(te) => ps.push(self.resolve_type(te))
          None => ps.push(@ir.TRawPtr)
        }
      }
      let r = match cl.return_type {
        Some(te) => self.resolve_type(te)
        None => @ir.TUnit
      }
      Some(@ir.TFunc(ps, r, []))
    }
    _ => None
  }
}

fn LowerCtx::lower_slice_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  slice : @sem.SliceExpr,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let (obj, obj_ty) = self.lower_expr(b, env, slice.object, None)
  let length = match obj_ty {
    @ir.TText => self.runtime_call(b, "运行库_文本长度", [obj], ty_i32(), meta)
    @ir.TBytes => self.runtime_call(b, "运行库_字节串长度", [obj], ty_i32(), meta)
    @ir.TArray(_) => self.runtime_call(b, "运行库_数组长度", [obj], ty_i32(), meta)
    @ir.TFixedArray(_, _) =>
      self.runtime_call(b, "运行库_定长数组长度", [obj], ty_i32(), meta)
    @ir.TStringView =>
      self.runtime_call(b, "运行库_文本视图长度", [obj], ty_i32(), meta)
    @ir.TBytesView =>
      self.runtime_call(b, "运行库_字节视图长度", [obj], ty_i32(), meta)
    @ir.TArrayView(_, _) =>
      self.runtime_call(b, "运行库_数组视图长度", [obj], ty_i32(), meta)
    _ => {
      self.report(meta, "类型“" + ty_name(obj_ty) + "”不支持切片。")
      self.int_const(b, ty_i32(), 0L)
    }
  }
  let start = match slice.start_index {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i64(), meta)
    }
    None => self.int_const(b, ty_i64(), 0L)
  }
  let end = match slice.end_index {
    Some(expr) => {
      let (v, vt) = self.lower_expr(b, env, expr, Some(ty_i32()))
      lower_coerce(self, b, v, vt, ty_i64(), meta)
    }
    None => lower_coerce(self, b, length, ty_i32(), ty_i64(), meta)
  }
  let raw = match obj_ty {
    @ir.TText =>
      self.runtime_call(
        b, "运行库_文本视图构造", [obj, start, end], @ir.TRawPtr, meta,
      )
    @ir.TBytes =>
      self.runtime_call(
        b, "运行库_字节视图构造", [obj, start, end], @ir.TRawPtr, meta,
      )
    @ir.TArray(_) =>
      self.runtime_call(
        b, "运行库_数组视图构造", [obj, start, end], @ir.TRawPtr, meta,
      )
    @ir.TFixedArray(_, _) => {
      let converted = self.runtime_call(
        b, "运行库_定长数组转数组", [obj], @ir.TRawPtr, meta,
      )
      let arr_ty = match obj_ty {
        @ir.TFixedArray(elem, _) => @ir.TArray(elem)
        _ => obj_ty
      }
      let arr = lower_coerce(self, b, converted, @ir.TRawPtr, arr_ty, meta)
      self.runtime_call(
        b, "运行库_数组视图构造", [arr, start, end], @ir.TRawPtr, meta,
      )
    }
    @ir.TStringView => {
      let view_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, view_ptr, obj))
      let source_word = lower_view_word(
        self, b, view_ptr, self.module.layout.view_source_offset(), meta,
      )
      let base = lower_view_word(
        self, b, view_ptr, self.module.layout.view_start_offset(), meta,
      )
      let source_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, source_ptr, source_word))
      let source = b.new_value(@ir.TText)
      b.emit(instr_convert(@ir.PtrToRef, source, source_ptr))
      let abs_start = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, abs_start, base, start))
      let abs_end = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, abs_end, base, end))
      self.runtime_call(
        b, "运行库_文本视图构造", [source, abs_start, abs_end], @ir.TRawPtr, meta,
      )
    }
    @ir.TBytesView => {
      let view_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, view_ptr, obj))
      let source_word = lower_view_word(
        self, b, view_ptr, self.module.layout.view_source_offset(), meta,
      )
      let base = lower_view_word(
        self, b, view_ptr, self.module.layout.view_start_offset(), meta,
      )
      let source_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, source_ptr, source_word))
      let source = b.new_value(@ir.TBytes)
      b.emit(instr_convert(@ir.PtrToRef, source, source_ptr))
      let abs_start = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, abs_start, base, start))
      let abs_end = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, abs_end, base, end))
      self.runtime_call(
        b, "运行库_字节视图构造", [source, abs_start, abs_end], @ir.TRawPtr, meta,
      )
    }
    @ir.TArrayView(elem, _) => {
      let view_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.RefToPtr, view_ptr, obj))
      let source_word = lower_view_word(
        self, b, view_ptr, self.module.layout.view_source_offset(), meta,
      )
      let base = lower_view_word(
        self, b, view_ptr, self.module.layout.view_start_offset(), meta,
      )
      let source_ptr = b.new_value(@ir.TRawPtr)
      b.emit(instr_convert(@ir.IntToPtr, source_ptr, source_word))
      let source = b.new_value(@ir.TArray(elem))
      b.emit(instr_convert(@ir.PtrToRef, source, source_ptr))
      let abs_start = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, abs_start, base, start))
      let abs_end = b.new_value(ty_i64())
      b.emit(instr_int_bin(@ir.IntAdd, abs_end, base, end))
      self.runtime_call(
        b, "运行库_数组视图构造", [source, abs_start, abs_end], @ir.TRawPtr, meta,
      )
    }
    _ => {
      let idx = self.module.add_constant(@ir.CText(""))
      let empty = b.new_value(@ir.TText)
      b.emit(instr_const_text(empty, idx))
      empty
    }
  }
  let result_ty = match obj_ty {
    @ir.TText => @ir.TStringView
    @ir.TBytes => @ir.TBytesView
    @ir.TArray(elem) => @ir.TArrayView(elem, @ir.ViewReadOnly)
    @ir.TFixedArray(elem, _) => @ir.TArrayView(elem, @ir.ViewReadOnly)
    @ir.TStringView => @ir.TStringView
    @ir.TBytesView => @ir.TBytesView
    @ir.TArrayView(elem, mutability) => @ir.TArrayView(elem, mutability)
    _ => @ir.TStringView
  }
  let result = if is_managed(result_ty) {
    lower_coerce(self, b, raw, @ir.TRawPtr, result_ty, meta)
  } else {
    raw
  }
  (result, result_ty)
}

fn matches_float_bitcast(from_ty : Ty, to_ty : Ty) -> Bool {
  match (from_ty, to_ty) {
    (@ir.TFloat(@ir.F64), @ir.TInt(@ir.I64, _)) |
    (@ir.TInt(@ir.I64, _), @ir.TFloat(@ir.F64)) |
    (@ir.TFloat(@ir.F32), @ir.TInt(@ir.I32, _)) |
    (@ir.TInt(@ir.I32, _), @ir.TFloat(@ir.F32)) => true
    _ => false
  }
}

fn LowerCtx::lower_expr(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  expr : @sem.Expr,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let meta = expr.meta
  let (raw_value, raw_ty) = self.lower_expr_inner(b, env, expr, expected)
  if raw_ty is @ir.TErrorResult(ok_ty, _) &&
    (self.current_fallible || self.error_captures.length() > 0) {
    match expected {
      Some(@ir.TErrorResult(_, _)) => (raw_value, raw_ty)
      _ => {
        let unwrapped = self.implicit_unwrap_error(b, raw_value, ok_ty, meta)
        if expected is Some(target) && !ty_equal(target, ok_ty) {
          (lower_coerce(self, b, unwrapped, ok_ty, target, meta), target)
        } else {
          (unwrapped, ok_ty)
        }
      }
    }
  } else {
    (raw_value, raw_ty)
  }
}

///|
/// 整数字面量的语义类型是否为命名 `BigInt`。降级侧无法从 IR 类型看出这一点
/// （`struct_name_of` 拿不到该名字），只能查语义类型表。
fn LowerCtx::decimal_bigint_expected(self : LowerCtx, meta : @sem.NodeMeta) -> Bool {
  match self.checked_semantic_types.get(checked_meta_key(meta)) {
    Some(found) => is_bigint_named_sem_ty(found)
    None => false
  }
}

fn is_bigint_named_sem_ty(ty : @sem.Type) -> Bool {
  match ty {
    @sem.Type::Struct(id) => id.name == "BigInt"
    @sem.Type::StructInst(id, _) => id.name == "BigInt"
    @sem.Type::Enum(id) => id.name == "BigInt"
    @sem.Type::EnumInst(id, _) => id.name == "BigInt"
    _ => false
  }
}

fn LowerCtx::lower_expr_inner(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  expr : @sem.Expr,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let meta = expr.meta
  match expr.kind {
    @sem.ExprKind::Call(call) => {
      let raw = self.lower_call(b, env, call, meta, expected)
      if raw.1 is @ir.TErrorResult(ok_ty, _) {
        match expected {
          Some(@ir.TOption(inner_ty)) => {
            let opt_ty = @ir.TOption(inner_ty)
            // 泛型可失败调用的正常载荷已经是目标可选类型时只需展开错误结果，
            // 不能再按内部类型二次包装为「可选的可选」。
            if ty_equal(ok_ty, opt_ty) {
              let unwrapped = self.implicit_unwrap_error(b, raw.0, opt_ty, meta)
              return (unwrapped, opt_ty)
            }
            let opt = self.lower_error_result_to_option(b, raw.0, ok_ty, opt_ty, meta)
            return (opt, opt_ty)
          }
          _ => ()
        }
      }
      return raw
    }
    @sem.ExprKind::Literal(lit) => match lit {
      @sem.Literal::Unit => match expected {
        Some(@ir.TEnum(id)) => {
          let tag = match self.ctor_tag.get("Null") {
            Some(found) => found
            None => 0
          }
          let r = b.new_value(@ir.TEnum(id))
          b.emit(instr_enum_new(r, id, tag, []))
          (r, @ir.TEnum(id))
        }
        _ => (-1, @ir.TUnit)
      }
      @sem.Literal::Bool(value) => match expected {
        Some(@ir.TEnum(id)) => {
          let variant = if value { "True" } else { "False" }
          let tag = match self.ctor_tag.get(variant) {
            Some(found) => found
            None => 0
          }
          let r = b.new_value(@ir.TEnum(id))
          b.emit(instr_enum_new(r, id, tag, []))
          (r, @ir.TEnum(id))
        }
        _ => {
          let r = b.new_value(@ir.TBool)
          b.emit(instr_const_bool(r, value))
          (r, @ir.TBool)
        }
      }
      @sem.Literal::Int(value) => match self.decimal_bigint_expected(meta) {
        true => self.lower_bigint_literal(b, value.to_string(), expected, meta)
        false => match expected {
        Some(@ir.TEnum(id)) => {
          let number = b.new_value(ty_f64())
          b.emit(instr_const_float(number, value.to_double()))
          let tag = match self.ctor_tag.get("Number") {
            Some(found) => found
            None => 0
          }
          let none_ty = @ir.TOption(@ir.TText)
          let none = self.lower_option_none(b, none_ty, meta)
          let r = b.new_value(@ir.TEnum(id))
          b.emit(instr_enum_new(r, id, tag, [number, none]))
          (r, @ir.TEnum(id))
        }
        _ => {
        let ty = match expected {
          Some(@ir.TInt(_, _) as t) => t
          Some(@ir.TFloat(_) as t) => t
          _ => ty_i32()
        }
        let r = b.new_value(ty)
        match ty {
          @ir.TFloat(_) => b.emit(instr_const_float(r, value.to_double()))
          _ => b.emit(instr_const_int(r, value.to_int64()))
        }
        (r, ty)
        }
      }
      }
      @sem.Literal::UInt(value) => {
        let ty = match expected {
          Some(@ir.TInt(_, _) as t) => t
          _ => ty_u32()
        }
        let r = b.new_value(ty)
        b.emit(instr_const_int(r, value.to_int64()))
        (r, ty)
      }
      @sem.Literal::Byte(value) => {
        let ty = if expected is Some(@ir.TInt(_, _)) {
          match expected {
            Some(@ir.TInt(_, _) as t) => t
            _ => @ir.TInt(@ir.I8, @ir.Unsigned)
          }
        } else {
          @ir.TInt(@ir.I8, @ir.Unsigned)
        }
        let r = b.new_value(ty)
        b.emit(instr_const_int(r, value.to_int64()))
        (r, ty)
      }
      @sem.Literal::Int64(value) => {
        let ty = match expected {
          Some(@ir.TInt(_, _) as t) => t
          _ => ty_i64()
        }
        let r = b.new_value(ty)
        b.emit(instr_const_int(r, value))
        (r, ty)
      }
      @sem.Literal::UInt64(value) => {
        let ty = match expected {
          Some(@ir.TInt(_, _) as t) => t
          _ => ty_u64()
        }
        let r = b.new_value(ty)
        b.emit(instr_const_int(r, value.reinterpret_as_int64()))
        (r, ty)
      }
      @sem.Literal::Float(value) => match expected {
        Some(@ir.TEnum(id)) => {
          let number = b.new_value(ty_f64())
          b.emit(instr_const_float(number, value))
          let tag = match self.ctor_tag.get("Number") {
            Some(found) => found
            None => 0
          }
          let none_ty = @ir.TOption(@ir.TText)
          let none = self.lower_option_none(b, none_ty, meta)
          let r = b.new_value(@ir.TEnum(id))
          b.emit(instr_enum_new(r, id, tag, [number, none]))
          (r, @ir.TEnum(id))
        }
        _ => {
          let ty = match expected {
            Some(@ir.TFloat(_) as t) => t
            _ => ty_f64()
          }
          let r = b.new_value(ty)
          b.emit(instr_const_float(r, value))
          (r, ty)
        }
      }
      @sem.Literal::Char(ch) => {
        let r = b.new_value(@ir.TChar)
        b.emit(instr_const_char(r, ch.to_int()))
        (r, @ir.TChar)
      }
      @sem.Literal::String(text) => match expected {
        Some(@ir.TEnum(id)) => {
          let index = self.module.add_constant(@ir.CText(text))
          let inner = b.new_value(@ir.TText)
          b.emit(instr_const_text(inner, index))
          let tag = match self.ctor_tag.get("String") {
            Some(found) => found
            None => 0
          }
          let r = b.new_value(@ir.TEnum(id))
          b.emit(instr_enum_new(r, id, tag, [inner]))
          (r, @ir.TEnum(id))
        }
        _ => {
          let index = self.module.add_constant(@ir.CText(text))
          let r = b.new_value(@ir.TText)
          b.emit(instr_const_text(r, index))
          (r, @ir.TText)
        }
      }
      @sem.Literal::BigInt(text) => self.lower_bigint_literal(b, text, expected, meta)
      @sem.Literal::Bytes(text) => {
        let data : Array[Byte] = []
        for i in 0..<text.length() {
          data.push(text.at(i).to_int().to_byte())
        }
        let index = self.module.add_constant(@ir.CBytes(Bytes::from_array(data)))
        let r = b.new_value(@ir.TBytes)
        b.emit(instr_const_bytes(r, index))
        (r, @ir.TBytes)
      }
    }
    @sem.ExprKind::StringInterp(interp) => {
      // 模板写入把各片段直接写入接收者；普通文本插值拼接为文本。
      let receiver : @ir.ValueId? = match interp.receiver {
        Some(receiver_expr) => Some(self.lower_expr(b, env, receiver_expr, None).0)
        None => None
      }
      // 回调片段（`Callback`，或求值后为「单参、返回单元」的 `Expr`）需要一个写入接收者。
      // 没有显式接收者时按需新建字符串构建器，故先预扫描片段类型。
      let mut needs_sink = false
      for part in interp.parts {
        match part {
          @sem.StringPart::Callback(_) => needs_sink = true
          @sem.StringPart::Expr(inner) => if inner.kind is @sem.ExprKind::Closure(_) {
            // `\{sb => …}` 这类回调片段按语法即可判定，不依赖已检查类型。
            needs_sink = true
          }
          _ => ()
        }
      }
      let implicit_sink = if receiver is None && needs_sink {
        let layout_id = self.ensure_string_builder_layout()
        let sb_ty = @ir.TStruct(layout_id)
        let empty_index = self.module.add_constant(@ir.CText(""))
        let empty = b.new_value(@ir.TText)
        b.emit(instr_const_text(empty, empty_index))
        let sb = b.new_value(sb_ty)
        b.emit(instr_struct_new(sb, layout_id, [empty]))
        Some(sb)
      } else {
        None
      }
      let sink_binding = match receiver {
        Some(found) => Some((found, false))
        None => match implicit_sink {
          Some(found) => Some((found, true))
          None => None
        }
      }
      match sink_binding {
        Some((sink, is_implicit)) => {
          for part in interp.parts {
            match part {
              @sem.StringPart::Text(text) => {
                let index = self.module.add_constant(@ir.CText(text))
                let piece = b.new_value(@ir.TText)
                b.emit(instr_const_text(piece, index))
                self.write_text_to_logger(b, sink, piece, meta)
              }
              @sem.StringPart::Expr(e) => {
                let sink_ty = b.value_ty(sink)
                // 只有闭包片段才期望「写入接收者」的函数类型；普通片段按自身类型求值。
                let part_expected : Ty? = if e.kind is @sem.ExprKind::Closure(_) {
                  Some(@ir.TFunc([sink_ty], @ir.TUnit, []))
                } else {
                  None
                }
                let (v, ty) = self.lower_expr(b, env, e, part_expected)
                match ty {
                  @ir.TFunc(params, ret, _) => if params.length() == 1 &&
                    ty_equal(ret, @ir.TUnit) {
                    let param_ty = params[0]
                    let arg = lower_coerce(self, b, sink, sink_ty, param_ty, meta)
                    b.emit(instr_call_indirect(v, [arg], @ir.ValueId::from_int(-1)))
                  } else {
                    let text = self.to_text(b, v, ty, meta)
                    self.write_text_to_logger(b, sink, text, meta)
                  }
                  _ => {
                    let text = self.to_text(b, v, ty, meta)
                    self.write_text_to_logger(b, sink, text, meta)
                  }
                }
              }
              @sem.StringPart::Callback(callback) => {
                // 回调按当前接收者具体类型特化，避免特质对象形参丢失动态类型。
                let sink_ty = b.value_ty(sink)
                let (f, f_ty) = self.lower_expr(
                  b, env, callback, Some(@ir.TFunc([sink_ty], @ir.TUnit, [])),
                )
                let param_ty = match f_ty {
                  @ir.TFunc(params, _, _) =>
                    if params.length() == 1 { params[0] } else { sink_ty }
                  _ => sink_ty
                }
                let arg = lower_coerce(self, b, sink, sink_ty, param_ty, meta)
                let unit_like = match f_ty {
                  @ir.TFunc(_, @ir.TUnit, _) => true
                  _ => false
                }
                let result = if unit_like {
                  @ir.ValueId::from_int(-1)
                } else {
                  let result_ty = match f_ty {
                    @ir.TFunc(_, ret, _) => ret
                    _ => @ir.TUnit
                  }
                  b.new_value(result_ty)
                }
                b.emit(instr_call_indirect(f, [arg], result))
              }
            }
          }
          if is_implicit {
            let text = b.new_value(@ir.TText)
            b.emit(instr_struct_get(text, sink, 0))
            (text, @ir.TText)
          } else {
            (-1, @ir.TUnit)
          }
        }
        None => {
          let empty_index = self.module.add_constant(@ir.CText(""))
          let mut acc = b.new_value(@ir.TText)
          b.emit(instr_const_text(acc, empty_index))
          for part in interp.parts {
            match part {
              @sem.StringPart::Text(text) => {
                let index = self.module.add_constant(@ir.CText(text))
                let piece = b.new_value(@ir.TText)
                b.emit(instr_const_text(piece, index))
                let next = self.runtime_call(b, "运行库_文本连接", [acc, piece], @ir.TText, meta)
                acc = next
              }
              @sem.StringPart::Expr(e) => {
                let (v, ty) = self.lower_expr(b, env, e, None)
                let text = self.to_text(b, v, ty, meta)
                let next = self.runtime_call(b, "运行库_文本连接", [acc, text], @ir.TText, meta)
                acc = next
              }
              @sem.StringPart::Callback(_) =>
                self.report(meta, "普通文本插值不接受模板写入回调片段。")
            }
          }
          (acc, @ir.TText)
        }
      }
    }
    @sem.ExprKind::Var(name) => {
      // 期望是枚举时 `None` 可能是该枚举的零载荷构造子（如 `UnixPrefix::None`），不按可选值处理。
      let none_is_option = !(expected is Some(@ir.TEnum(_)))
      if (name == "None" || name == "无值") && none_is_option {
        let ty = match expected {
          Some(@ir.TOption(_) as t) => t
          _ => match self.checked_type_of(meta) {
            Some(@ir.TOption(_) as t) => t
            _ => @ir.TOption(@ir.TRawPtr)
          }
        }
        return (self.lower_option_none(b, ty, meta), ty)
      }
      match find_lower_var(env, name) {
        Some((_, item)) => return self.read_lower_var(b, item, meta)
        None => ()
      }
      if self.ctor_owner.get(name) is Some(owner) {
        let resolved_owner = match self.checked_type_of(meta) {
          Some(@ir.TEnum(id)) => id
          _ => owner
        }
        let tag = self.enum_case_tag(name)
        if self.is_error_owner(resolved_owner) {
          // 零载荷错误构造子必须产出错误对象，不能复用普通枚举标签指令。
          let msg_index = self.module.add_constant(@ir.CText(name))
          let message = b.new_value(@ir.TText)
          b.emit(instr_const_text(message, msg_index))
          let code_text = b.new_value(@ir.TText)
          b.emit(instr_const_text(code_text, msg_index))
          let payload = self.int_const(b, ty_i64(), 0L)
          let type_id = @ir.TypeId::from_int(
            self.error_variant_code(resolved_owner, tag),
          )
          let rty = @ir.TError(Some(resolved_owner))
          let r = b.new_value(rty)
          b.emit(instr_error_new(r, type_id, code_text, message, payload))
          return (r, rty)
        }
        let rty = @ir.TEnum(resolved_owner)
        let r = b.new_value(rty)
        b.emit(instr_enum_new(r, resolved_owner, tag, []))
        return (r, rty)
      }
      let target_ty : Ty? = match expected {
        Some(@ir.TFunc(_, _, _) as func_ty) => Some(func_ty)
        _ => match self.checked_type_of(meta) {
          Some(@ir.TFunc(_, _, _) as func_ty) => Some(func_ty)
          _ => None
        }
      }
      match target_ty {
        Some(func_ty) => match self.resolve_function_value_target(
          name, func_ty, meta,
        ) {
          Some(target) =>
            return self.lower_function_value_target(b, target, func_ty, meta)
          None => ()
        }
        None => ()
      }
      match self.globals.get(name) {
        Some(ty) => {
          let gi = self.module.find_global(name)
          let r = b.new_value(ty)
          b.emit(instr_get_global(r, gi))
          (r, ty)
        }
        None => {
          let mut context_found : (String, Ty)? = None
          if self.ignore_checked_metadata &&
            self.type_context_package.length() > 0 {
            let context_name = self.type_context_package + "::" + name
            match self.globals.get(context_name) {
              Some(found) => context_found = Some((context_name, found))
              None => match self.checked_type_of(meta) {
                Some(found) if !ty_equal(found, @ir.TRawPtr) &&
                  !ty_equal(found, @ir.TAny) => {
                  ignore(self.module.add_global({
                    name: context_name,
                    ty: found,
                    mutable: true,
                    root: is_managed(found),
                    has_init: false,
                    init_int: 0L,
                    line: meta.span.start.line,
                    col: meta.span.start.column,
                  }))
                  self.globals[context_name] = found
                  context_found = Some((context_name, found))
                }
                _ => ()
              }
            }
          }
          match context_found {
            Some((context_name, ty)) => {
              let gi = self.module.find_global(context_name)
              let r = b.new_value(ty)
              b.emit(instr_get_global(r, gi))
              (r, ty)
            }
            None => match self.find_sig(name) {
              Some(sig) if sig.params.length() == 0 =>
                self.call_named(b, name, [], [], meta, expected)
              _ => {
                self.report(meta, "未定义的变量“" + name + "”。")
                let ty = match expected {
                  Some(t) => t
                  None => @ir.TRawPtr
                }
                (lower_default_value(self, b, ty, meta), ty)
              }
            }
          }
        }
      }
    }
    @sem.ExprKind::PackageRef(name) => {
      self.report(meta, "当前降级不支持包引用“" + name + "”。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
    @sem.ExprKind::Binary(bin) => self.lower_binary(b, env, bin, meta, expected)
    @sem.ExprKind::Unary(un) => self.lower_unary(b, env, un, meta, expected)
    @sem.ExprKind::Member(member) => self.lower_member(b, env, member, meta, expected)
    @sem.ExprKind::Slice(slice) => self.lower_slice_expr(b, env, slice, meta)
    @sem.ExprKind::Index(index) => self.lower_index(b, env, index, meta)
    @sem.ExprKind::ArrayLiteral(arr) => self.lower_array_literal(b, env, arr, meta, expected)
    @sem.ExprKind::MapLiteral(map) => self.lower_map_literal(b, env, map, meta, expected)
    @sem.ExprKind::StructLiteral(lit) => self.lower_struct_literal(b, env, lit, meta, expected)
    @sem.ExprKind::EnumLiteral(lit) => self.lower_enum_literal(b, env, lit, meta, expected)
    @sem.ExprKind::Tuple(items) => {
      let expected_tys : Array[Ty] = match expected {
        Some(@ir.TTuple(found)) => found
        _ => match self.checked_type_of(meta) {
          Some(@ir.TTuple(found)) => found
          _ => []
        }
      }
      let vals : Array[@ir.ValueId] = []
      let tys : Array[Ty] = []
      for i in 0..<items.length() {
        let expected_item = if i < expected_tys.length() {
          Some(expected_tys[i])
        } else {
          None
        }
        let (v, ty) = self.lower_expr(b, env, items[i], expected_item)
        vals.push(v)
        tys.push(ty)
      }
      let rty = @ir.TTuple(tys)
      let r = b.new_value(rty)
      b.emit(instr_tuple_new(r, vals))
      (r, rty)
    }
    @sem.ExprKind::IfExpr(ifexpr) => self.lower_if_expr(b, env, ifexpr, meta, expected)
    @sem.ExprKind::BlockExpr(block) =>
      self.lower_block_value(
        b, env, block, expected, self.active_loops, self.active_cleanup_depth,
      )
    @sem.ExprKind::MatchExpr(match_expr) => self.lower_match_expr(b, env, match_expr, meta, expected)
    @sem.ExprKind::Closure(cl) => self.lower_closure_with_captures(b, env, cl, meta, expected)
    @sem.ExprKind::Conversion(conv) => {
      let (v, from) = self.lower_expr(b, env, conv.expr, None)
      let fake : @sem.TypeExpr = {
        kind: @sem.TypeKind::Named(conv.type_name, None, []),
        meta,
      }
      let to = self.resolve_type(fake)
      if conv.bit_pattern {
        let result = lower_coerce(self, b, v, from, to, meta)
        if matches_float_bitcast(from, to) {
          let cast = b.new_value(to)
          b.emit(instr_convert(@ir.Bitcast, cast, v))
          return (cast, to)
        }
        return (result, to)
      }
      let result = lower_coerce(self, b, v, from, to, meta)
      (result, to)
    }
    @sem.ExprKind::Constraint(c) => {
      let to = self.resolve_type(c.type_expr)
      self.lower_expr(b, env, c.expr, Some(to))
    }
    @sem.ExprKind::FunctionRef(inner) => {
      let name = function_ref_name(inner)
      let target_ty = match expected {
        Some(@ir.TFunc(_, _, _) as found) => Some(found)
        _ => match self.checked_type_of(meta) {
          Some(@ir.TFunc(_, _, _) as found) => Some(found)
          _ => None
        }
      }
      match target_ty {
        Some(func_ty) =>
          return self.lower_function_value_expr(b, env, inner, func_ty, meta)
        None => ()
      }
      let idx = self.module.find_function(name)
      if idx < 0 {
        self.report(meta, "找不到函数引用“" + name + "”。")
        (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
      } else {
        let r = b.new_value(@ir.TRawPtr)
        b.emit(instr_func_addr(r, idx))
        (r, @ir.TRawPtr)
      }
    }
    @sem.ExprKind::Propagate(prop) => {
      let (v, ty) = self.lower_expr(b, env, prop.expr, None)
      match ty {
        @ir.TErrorResult(ok_ty, _) => {
          let ok_block = b.add_block(b.fresh_label("传播正常"))
          let err_block = b.add_block(b.fresh_label("传播错误"))
          b.emit(instr_branch_error(v, ok_block, err_block))
          b.set_block(err_block)
          let err_val = b.new_value(@ir.TError(None))
          b.emit(instr_get_error(err_val, v))
          self.emit_error_escape(b, err_val, meta)
          b.set_block(ok_block)
          let ok_val = b.new_value(ok_ty)
          b.emit(instr_unwrap_normal(ok_val, v))
          (ok_val, ok_ty)
        }
        _ => {
          self.report(meta, "传播表达式需要错误结果类型。")
          (v, ty)
        }
      }
    }
    @sem.ExprKind::TryExpr(try_expr) => {
      let (v, ty) = self.lower_try_body(b, env, try_expr.body, meta, [], 0)
      match ty {
        @ir.TErrorResult(ok_ty, error_ids) => {
          let err_ty = if error_ids.length() == 1 {
            self.error_value_ty_for_id(error_ids[0])
          } else {
            @ir.TError(None)
          }
          let result_ty = match self.checked_type_of(meta) {
            Some(found) => found
            None => match expected {
              Some(found) => found
              None => ok_ty
            }
          }
          let ok_block = b.add_block(b.fresh_label("尝试正常"))
          let err_block = b.add_block(b.fresh_label("尝试错误"))
          let arm_blocks : Array[@ir.BlockId] = []
          let next_blocks : Array[@ir.BlockId] = []
          for _ in try_expr.catches {
            arm_blocks.push(b.add_block(b.fresh_label("捕获")))
            next_blocks.push(b.add_block(b.fresh_label("捕获下")))
          }
          let merge = b.add_block(b.fresh_label("尝试合"))
          let unit_result = ty_equal(result_ty, @ir.TUnit)
          let slot = if unit_result {
            @ir.SlotId::from_int(-1)
          } else {
            b.add_slot(self.fresh("尝试值"), result_ty, true, false)
          }
          b.emit(instr_branch_error(v, ok_block, err_block))
          b.set_block(ok_block)
          let ok_val = b.new_value(ok_ty)
          b.emit(instr_unwrap_normal(ok_val, v))
          let ok_result = match try_expr.no_error_expr {
            Some(no_err) => {
              let ok_env = env.copy()
              match try_expr.no_error_name {
                Some(name) => {
                  let bind_slot = b.add_slot(
                    self.fresh("无错误值"), ok_ty, true, false,
                  )
                  b.emit(instr_slot_write(bind_slot, ok_val))
                  ok_env.push({
                    name, slot: bind_slot, ty: ok_ty, mutable: false,
                  })
                }
                None => ()
              }
              let (nv, nvt) = self.lower_expr(
                b, ok_env, no_err, Some(result_ty),
              )
              if unit_result {
                @ir.ValueId::from_int(-1)
              } else {
                lower_coerce(self, b, nv, nvt, result_ty, meta)
              }
            }
            None => if unit_result {
              @ir.ValueId::from_int(-1)
            } else {
              lower_coerce(self, b, ok_val, ok_ty, result_ty, meta)
            }
          }
          if !b.current_terminated() {
            if unit_result {
              b.emit(instr_jump(merge, []))
            } else {
              b.emit(instr_slot_write(slot, ok_result))
              b.emit(instr_jump(merge, []))
            }
          }
          b.set_block(err_block)
          let err_val = b.new_value(err_ty)
          b.emit(instr_get_error(err_val, v))
          for arm_index, arm in try_expr.catches {
            let (cond, binds) = self.lower_pattern_test(b, err_val, err_ty, arm.pattern, meta)
            b.emit(instr_cond_jump(
              cond, arm_blocks[arm_index], [], next_blocks[arm_index], [],
            ))
            b.set_block(arm_blocks[arm_index])
            let arm_env = env.copy()
            self.bind_pattern_values(b, arm_env, binds)
            let (cv, _) = self.lower_expr(b, arm_env, arm.body, Some(result_ty))
            if !b.current_terminated() {
              if unit_result {
                b.emit(instr_jump(merge, []))
              } else {
                let coerced = lower_coerce(
                  self, b, cv, b.value_ty(cv), result_ty, meta,
                )
                b.emit(instr_slot_write(slot, coerced))
                b.emit(instr_jump(merge, []))
              }
            }
            b.set_block(next_blocks[arm_index])
          }
          self.emit_error_escape(b, err_val, meta)
          b.set_block(merge)
          if unit_result {
            (@ir.ValueId::from_int(-1), @ir.TUnit)
          } else {
            let result = b.new_value(result_ty)
            b.emit(instr_slot_read(result, slot))
            (result, result_ty)
          }
        }
        _ => {
          if try_expr.no_error_expr is Some(no_err) {
            self.lower_expr(b, env, no_err, expected)
          } else {
            (v, ty)
          }
        }
      }
    }
    @sem.ExprKind::IsExpr(is_expr) => {
      let (v, ty) = self.lower_expr(b, env, is_expr.expr, None)
      match is_expr.pattern.kind {
        @sem.PatternKind::Var(type_name) =>
          if self.refined_runtime.get(type_name) is Some(_) {
            match self.lower_refined_test(
              b, v, ty, type_name, is_expr.expr.meta, meta,
            ) {
              Some(cond) => return (cond, @ir.TBool)
              None => ()
            }
          }
        _ => ()
      }
      let (cond, binds) = self.lower_pattern_test(
        b, v, ty, is_expr.pattern, meta,
      )
      for bind in binds {
        let slot = b.add_slot(bind.name, bind.ty, true, false)
        b.emit(instr_slot_write(slot, bind.value))
        env.push({
          name: bind.name,
          slot,
          ty: bind.ty,
          mutable: false,
        })
      }
      (cond, @ir.TBool)
    }
    @sem.ExprKind::Range(_) => {
      self.report(meta, "范围表达式只能用于范围循环。")
      (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
    @sem.ExprKind::ListComprehension(comp) =>
      self.lower_list_comprehension(b, env, comp, meta, expected)
    @sem.ExprKind::ArraySpreadLiteral(lit) =>
      self.lower_array_spread_literal(b, env, lit, meta, expected)
    @sem.ExprKind::RegexLiteral(pattern) =>
      self.lower_regex_literal(b, pattern, meta)
    @sem.ExprKind::RegexMatch(rm) =>
      self.lower_regex_match(b, env, rm, meta)
    @sem.ExprKind::LexMatch(lm) =>
      self.lower_lex_match(b, env, lm, meta, expected)
    @sem.ExprKind::IterLiteral(elements) =>
      self.lower_iter_literal(b, env, elements, meta, expected)
    @sem.ExprKind::FoldLoop(fold) =>
      self.lower_fold_loop_expr(b, env, fold, meta, expected)
    @sem.ExprKind::ForLoop(state_loop) =>
      self.lower_for_loop_expr(b, env, state_loop, meta, expected)
  }
}
