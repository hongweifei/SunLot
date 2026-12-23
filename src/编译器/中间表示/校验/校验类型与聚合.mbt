fn check_instr(
  module : Module,
  func : Function,
  instr : Instr,
  msg : String,
) -> Unit raise ValidationError {
  match instr.op {
    ConstInt => {
      check(instr.result >= 0, msg + "：缺少结果值。")
      let ty = value_type(func, instr.result, msg)
      check(is_integer(ty), msg + "：结果类型必须为整数类型。")
    }
    ConstFloat => {
      check(instr.result >= 0, msg + "：缺少结果值。")
      let ty = value_type(func, instr.result, msg)
      check(is_float(ty), msg + "：结果类型必须为浮点类型。")
    }
    ConstBool => require_result(func, instr, TBool, msg)
    ConstChar => require_result(func, instr, TChar, msg)
    ConstText => {
      check(
        instr.const_index >= 0 && instr.const_index < module.constants.length(),
        msg + "：文本常量下标越界。",
      )
      match module.constants[instr.const_index] {
        CText(_) => ()
        _ => raise ValidationError(msg + "：常量池条目不是文本常量。")
      }
      require_result(func, instr, TText, msg)
    }
    ConstBytes => {
      check(
        instr.const_index >= 0 && instr.const_index < module.constants.length(),
        msg + "：字节串常量下标越界。",
      )
      match module.constants[instr.const_index] {
        CBytes(_) => ()
        _ => raise ValidationError(msg + "：常量池条目不是字节串常量。")
      }
      require_result(func, instr, TBytes, msg)
    }
    ConstTable => {
      check(
        instr.const_index >= 0 && instr.const_index < module.constants.length(),
        msg + "：表常量下标越界。",
      )
      match module.constants[instr.const_index] {
        CTable(_) => ()
        _ => raise ValidationError(msg + "：常量池条目不是表常量。")
      }
      check(instr.result >= 0, msg + "：缺少结果值。")
    }
    GetGlobal => {
      check(
        instr.global >= 0 && instr.global < module.globals.length(),
        msg + "：全局变量下标越界。",
      )
      require_result(func, instr, module.globals[instr.global].ty, msg)
    }
    SetGlobal => {
      check(
        instr.global >= 0 && instr.global < module.globals.length(),
        msg + "：全局变量下标越界。",
      )
      check(module.globals[instr.global].mutable, msg + "：不可写入只读全局变量。")
      operand_count(instr, 1, msg)
      let ty = operand(func, instr, 0, msg)
      check(
        ty_equal(ty, module.globals[instr.global].ty),
        msg + "：写入全局变量的类型不匹配。",
      )
      require_no_result(instr, msg)
    }
    GlobalAddr => {
      check(
        instr.global >= 0 && instr.global < module.globals.length(),
        msg + "：全局变量下标越界。",
      )
      require_result(func, instr, TRawPtr, msg)
    }
    SlotRead => {
      check_slot_index(func, instr.slot, msg)
      require_result(func, instr, func.slots[instr.slot].ty, msg)
    }
    SlotWrite => {
      check_slot_index(func, instr.slot, msg)
      check(func.slots[instr.slot].mutable, msg + "：不可写入不可变槽位。")
      operand_count(instr, 1, msg)
      let ty = operand(func, instr, 0, msg)
      check(
        ty_equal(ty, func.slots[instr.slot].ty),
        msg + "：写入槽位的类型不匹配。",
      )
      require_no_result(instr, msg)
    }
    SlotAddr => {
      check_slot_index(func, instr.slot, msg)
      require_result(func, instr, TRawPtr, msg)
    }
    FuncAddr => {
      check(
        instr.func_index >= 0 && instr.func_index < module.functions.length(),
        msg + "：函数下标越界。",
      )
      require_result(func, instr, TRawPtr, msg)
    }
    IntAdd | IntSub | IntMul | IntDiv | IntRem | IntAnd | IntOr | IntXor
    | IntShl | IntShr => check_int_binary(func, instr, msg)
    IntNeg => {
      operand_count(instr, 1, msg)
      let ty = operand(func, instr, 0, msg)
      check(is_integer(ty), msg + "：操作数必须为整数类型。")
      require_result(func, instr, ty, msg)
    }
    IntCmp => check_compare(func, instr, false, msg)
    BoolNot => {
      operand_count(instr, 1, msg)
      check(ty_equal(operand(func, instr, 0, msg), TBool), msg + "：操作数必须为布尔类型。")
      require_result(func, instr, TBool, msg)
    }
    BoolAnd | BoolOr => {
      operand_count(instr, 2, msg)
      check(ty_equal(operand(func, instr, 0, msg), TBool), msg + "：左操作数必须为布尔类型。")
      check(ty_equal(operand(func, instr, 1, msg), TBool), msg + "：右操作数必须为布尔类型。")
      require_result(func, instr, TBool, msg)
    }
    IntTrunc | IntExtend | IntZext | IntCast | FloatToInt | IntToFloat
    | FloatCast | Bitcast => check_conversion(func, instr, msg)
    FloatAdd | FloatSub | FloatMul | FloatDiv => check_float_binary(func, instr, msg)
    FloatNeg => {
      operand_count(instr, 1, msg)
      let ty = operand(func, instr, 0, msg)
      check(is_float(ty), msg + "：操作数必须为浮点类型。")
      require_result(func, instr, ty, msg)
    }
    FloatCmp => check_compare(func, instr, true, msg)
    RefIsNull | RefNonNull => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      require_result(func, instr, TBool, msg)
    }
    RefToPtr => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      require_result(func, instr, TRawPtr, msg)
    }
    PtrToRef => {
      operand_count(instr, 1, msg)
      check(ty_equal(operand(func, instr, 0, msg), TRawPtr), msg + "：操作数必须为原始指针。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_managed(value_type(func, instr.result, msg)), msg + "：结果必须为受管理引用类型。")
    }
    PtrOffset => {
      operand_count(instr, 2, msg)
      check(ty_equal(operand(func, instr, 0, msg), TRawPtr), msg + "：首操作数必须为原始指针。")
      check(is_integer(operand(func, instr, 1, msg)), msg + "：偏移必须为整数类型。")
      require_result(func, instr, TRawPtr, msg)
    }
    PtrToInt => {
      operand_count(instr, 1, msg)
      check(ty_equal(operand(func, instr, 0, msg), TRawPtr), msg + "：操作数必须为原始指针。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_integer(value_type(func, instr.result, msg)), msg + "：结果必须为整数类型。")
    }
    IntToPtr => {
      operand_count(instr, 1, msg)
      check(is_integer(operand(func, instr, 0, msg)), msg + "：操作数必须为整数类型。")
      require_result(func, instr, TRawPtr, msg)
    }
    MemLoad => {
      operand_count(instr, 1, msg)
      let addr = operand(func, instr, 0, msg)
      check(
        ty_equal(addr, TRawPtr) || is_integer(addr),
        msg + "：地址操作数必须为原始指针或整数。",
      )
      check(instr.result >= 0, msg + "：缺少结果值。")
      let ty = value_type(func, instr.result, msg)
      check(is_scalar(ty) || is_integer(ty) || is_float(ty), msg + "：装载结果必须为标量类型。")
    }
    MemStore => {
      operand_count(instr, 2, msg)
      let addr = operand(func, instr, 0, msg)
      check(
        ty_equal(addr, TRawPtr) || is_integer(addr),
        msg + "：地址操作数必须为原始指针或整数。",
      )
      let value = operand(func, instr, 1, msg)
      check(is_scalar(value) || is_integer(value) || is_float(value), msg + "：存储值必须为标量类型。")
      require_no_result(instr, msg)
    }
    MemCopy => {
      operand_count(instr, 3, msg)
      for i in 0..<3 {
        let ty = operand(func, instr, i, msg)
        check(ty_equal(ty, TRawPtr) || is_integer(ty), msg + "：内存复制操作数必须为指针或整数。")
      }
      require_no_result(instr, msg)
    }
    MemZero => {
      operand_count(instr, 2, msg)
      let addr = operand(func, instr, 0, msg)
      check(ty_equal(addr, TRawPtr) || is_integer(addr), msg + "：清零地址必须为指针或整数。")
      check(is_integer(operand(func, instr, 1, msg)), msg + "：清零长度必须为整数。")
      require_no_result(instr, msg)
    }
    AddrOf | Deref => ()
    Alloc => {
      check(
        instr.type_id >= 0 && instr.type_id < module.types.length(),
        msg + "：类型编号越界。",
      )
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_managed(value_type(func, instr.result, msg)), msg + "：分配结果必须为受管理引用。")
    }
    ObjectTypeId => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_integer(value_type(func, instr.result, msg)), msg + "：结果必须为整数类型。")
    }
    StructGet => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：结构体必须为受管理引用。")
      check(instr.field_index >= 0, msg + "：字段索引不得为负。")
      check(instr.result >= 0, msg + "：缺少结果值。")
    }
    StructSet => {
      operand_count(instr, 2, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：结构体必须为受管理引用。")
      check(instr.field_index >= 0, msg + "：字段索引不得为负。")
      require_no_result(instr, msg)
    }
    ArrayNew => {
      operand_count(instr, 1, msg)
      check(is_integer(operand(func, instr, 0, msg)), msg + "：长度必须为整数类型。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_managed(value_type(func, instr.result, msg)), msg + "：数组必须为受管理引用。")
    }
    ArrayGet | FixedArrayGet => {
      operand_count(instr, 2, msg)
      let arr = operand(func, instr, 0, msg)
      check(is_managed(arr), msg + "：首操作数必须为受管理引用。")
      check(is_integer(operand(func, instr, 1, msg)), msg + "：索引必须为整数类型。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      match arr {
        TArray(elem) | TFixedArray(elem, _) =>
          check(
            ty_equal(value_type(func, instr.result, msg), elem),
            msg + "：取出的元素类型不匹配。",
          )
        _ => ()
      }
    }
    ArraySet | FixedArraySet => {
      operand_count(instr, 3, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：首操作数必须为受管理引用。")
      check(is_integer(operand(func, instr, 1, msg)), msg + "：索引必须为整数类型。")
      require_no_result(instr, msg)
    }
    ArrayLen | FixedArrayLen => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_integer(value_type(func, instr.result, msg)), msg + "：结果必须为整数类型。")
    }
    ArrayGrow => {
      operand_count(instr, 2, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：数组必须为受管理引用。")
      check(is_integer(operand(func, instr, 1, msg)), msg + "：容量必须为整数类型。")
      require_no_result(instr, msg)
    }
    _ => check_instr_cleanup_and_root(module, func, instr, msg)
  }
}
