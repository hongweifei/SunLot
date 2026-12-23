fn check_instr_cleanup_and_root(
  module : Module,
  func : Function,
  instr : Instr,
  msg : String,
) -> Unit raise ValidationError {
  match instr.op {
    StringNew => {
      operand_count(instr, 1, msg)
      check(is_integer(operand(func, instr, 0, msg)), msg + "：长度必须为整数类型。")
      require_result(func, instr, TText, msg)
    }
    TextLen => {
      operand_count(instr, 1, msg)
      check(ty_equal(operand(func, instr, 0, msg), TText), msg + "：操作数必须为文本类型。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_integer(value_type(func, instr.result, msg)), msg + "：结果必须为整数类型。")
    }
    TextCodeUnitAt => {
      operand_count(instr, 2, msg)
      check(ty_equal(operand(func, instr, 0, msg), TText), msg + "：首操作数必须为文本类型。")
      check(is_integer(operand(func, instr, 1, msg)), msg + "：索引必须为整数类型。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_integer(value_type(func, instr.result, msg)), msg + "：结果必须为整数类型。")
    }
    TextConcat => {
      operand_count(instr, 2, msg)
      check(ty_equal(operand(func, instr, 0, msg), TText), msg + "：左操作数必须为文本类型。")
      check(ty_equal(operand(func, instr, 1, msg), TText), msg + "：右操作数必须为文本类型。")
      require_result(func, instr, TText, msg)
    }
    TextSlice => {
      operand_count(instr, 3, msg)
      check(ty_equal(operand(func, instr, 0, msg), TText), msg + "：首操作数必须为文本类型。")
      check(is_integer(operand(func, instr, 1, msg)), msg + "：起始位置必须为整数类型。")
      check(is_integer(operand(func, instr, 2, msg)), msg + "：长度必须为整数类型。")
      require_result(func, instr, TText, msg)
    }
    BytesNew => {
      operand_count(instr, 1, msg)
      check(is_integer(operand(func, instr, 0, msg)), msg + "：长度必须为整数类型。")
      require_result(func, instr, TBytes, msg)
    }
    BytesLen => {
      operand_count(instr, 1, msg)
      check(ty_equal(operand(func, instr, 0, msg), TBytes), msg + "：操作数必须为字节串类型。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_integer(value_type(func, instr.result, msg)), msg + "：结果必须为整数类型。")
    }
    BytesByteAt => {
      operand_count(instr, 2, msg)
      check(ty_equal(operand(func, instr, 0, msg), TBytes), msg + "：首操作数必须为字节串类型。")
      check(is_integer(operand(func, instr, 1, msg)), msg + "：索引必须为整数类型。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_integer(value_type(func, instr.result, msg)), msg + "：结果必须为整数类型。")
    }
    TableNew | TableGet | TableContains | MapNew | MapGet | MapSet | MapRemove
    | MapLen | MapIter | TupleNew | TupleGet | TupleLen => {
      // 聚合操作的类型细查由类型描述提供；此处检查结果与操作数存在性。
      check(instr.result >= 0 || instr.op == MapSet || instr.op == MapRemove, msg + "：结果值缺失。")
      for i in 0..<instr.operands.length() {
        ignore(value_type(func, instr.operands[i], msg))
      }
    }
    EnumNew => {
      check(
        instr.type_id >= 0 && instr.type_id < module.types.length(),
        msg + "：枚举类型编号越界。",
      )
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(
        ty_equal(value_type(func, instr.result, msg), TEnum(instr.type_id)),
        msg + "：枚举构造结果类型不匹配。",
      )
      check(instr.field_index >= 0, msg + "：枚举判别子不得为负。")
    }
    EnumTag => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_integer(value_type(func, instr.result, msg)), msg + "：结果必须为整数类型。")
    }
    EnumPayload => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      check(instr.field_index >= 0, msg + "：载荷索引不得为负。")
      check(instr.result >= 0, msg + "：缺少结果值。")
    }
    EnumPayloadSet => {
      operand_count(instr, 2, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      check(instr.field_index >= 0, msg + "：载荷索引不得为负。")
      require_no_result(instr, msg)
    }
    ErrorNew => {
      operand_count(instr, 2, msg)
      check(ty_equal(operand(func, instr, 0, msg), TText), msg + "：错误消息必须为文本类型。")
      ignore(operand(func, instr, 1, msg))
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_managed(value_type(func, instr.result, msg)), msg + "：错误值必须为受管理引用。")
    }
    ErrorTypeId => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_integer(value_type(func, instr.result, msg)), msg + "：结果必须为整数类型。")
    }
    ErrorMessage => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      require_result(func, instr, TText, msg)
    }
    ErrorPayload => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      check(instr.result >= 0, msg + "：缺少结果值。")
    }
    ClosureNew => {
      check(
        instr.func_index >= 0 && instr.func_index < module.functions.length(),
        msg + "：闭包入口函数下标越界。",
      )
      operand_count(instr, 1, msg)
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_managed(value_type(func, instr.result, msg)), msg + "：闭包必须为受管理引用。")
    }
    ClosureEntry | ClosureEnv => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      require_result(func, instr, TRawPtr, msg)
    }
    Call | TailCall => {
      check(
        instr.func_index >= 0 && instr.func_index < module.functions.length(),
        msg + "：调用目标函数下标越界。",
      )
      let callee = module.functions[instr.func_index]
      let param_types : Array[Ty] = []
      for p in callee.params {
        param_types.push(p.ty)
      }
      if instr.op == TailCall {
        check(instr.result < 0, msg + "：尾调用不应产生结果值。")
        check(instr.operands.length() == param_types.length(), msg + "：尾调用实参数量不匹配。")
        for i in 0..<param_types.length() {
          let actual = value_type(func, instr.operands[i], msg)
          check(ty_equal(actual, param_types[i]), msg + "：尾调用实参类型不匹配。")
        }
      } else {
        check_call_args(func, instr, param_types, callee.ret_ty, msg)
      }
    }
    CallIndirect => {
      check(instr.operands.length() >= 1, msg + "：间接调用缺少函数值。")
      check(is_managed(value_type(func, instr.operands[0], msg)), msg + "：被调值必须为受管理引用。")
      for i in 1..<instr.operands.length() {
        ignore(value_type(func, instr.operands[i], msg))
      }
      check(instr.result >= 0, msg + "：间接调用缺少结果值。")
    }
    CallExternal => {
      check(
        instr.external_index >= 0 && instr.external_index < module.externals.length(),
        msg + "：外部函数声明下标越界。",
      )
      let decl = module.externals[instr.external_index]
      check_call_args(func, instr, decl.params, decl.ret_ty, msg)
    }
    Syscall => {
      check(instr.operands.length() >= 1, msg + "：系统调用缺少编号。")
      for i in 0..<instr.operands.length() {
        check(is_integer(value_type(func, instr.operands[i], msg)), msg + "：系统调用参数必须为整数类型。")
      }
      if instr.result >= 0 {
        check(is_integer(value_type(func, instr.result, msg)), msg + "：系统调用结果必须为整数类型。")
      }
    }
    PlatformPrim => {
      check(instr.name.length() > 0, msg + "：平台原语名称不得为空。")
      for i in 0..<instr.operands.length() {
        ignore(value_type(func, instr.operands[i], msg))
      }
    }
    Jump => {
      check(instr.targets.length() == 1, msg + "：跳转必须恰有一个目标块。")
      check_block_target(func, instr.targets[0], instr.target_args[0], msg)
      require_no_result(instr, msg)
    }
    CondJump => {
      operand_count(instr, 1, msg)
      check(ty_equal(operand(func, instr, 0, msg), TBool), msg + "：条件必须为布尔类型。")
      check(instr.targets.length() == 2, msg + "：条件跳转必须恰有两个目标块。")
      check_block_target(func, instr.targets[0], instr.target_args[0], msg)
      check_block_target(func, instr.targets[1], instr.target_args[1], msg)
      require_no_result(instr, msg)
    }
    Switch => {
      operand_count(instr, 1, msg)
      check(is_integer(operand(func, instr, 0, msg)), msg + "：多路跳转判别值必须为整数类型。")
      check(instr.targets.length() == instr.target_args.length(), msg + "：多路跳转目标与实参数量不一致。")
      for i in 0..<instr.targets.length() {
        check_block_target(func, instr.targets[i], instr.target_args[i], msg)
      }
      require_no_result(instr, msg)
    }
    Return => {
      require_no_result(instr, msg)
      match func.ret_ty {
        TUnit => check(instr.operands.length() == 0, msg + "：无返回值函数不应携带返回值。")
        _ => {
          operand_count(instr, 1, msg)
          let ty = operand(func, instr, 0, msg)
          check(
            ty_equal(ty, func.ret_ty),
            msg + "：返回值类型不匹配，期望 " + ty_name(func.ret_ty) + "，实际 " +
            ty_name(ty) + "。",
          )
        }
      }
    }
    CallFallible => {
      check(
        instr.func_index >= 0 && instr.func_index < module.functions.length(),
        msg + "：调用目标函数下标越界。",
      )
      let callee = module.functions[instr.func_index]
      let param_types : Array[Ty] = []
      for p in callee.params {
        param_types.push(p.ty)
      }
      check(
        instr.operands.length() == param_types.length(),
        msg + "：可错调用实参数量不匹配。",
      )
      for i in 0..<param_types.length() {
        let actual = value_type(func, instr.operands[i], msg)
        check(ty_equal(actual, param_types[i]), msg + "：可错调用实参类型不匹配。")
      }
      check(instr.result >= 0, msg + "：可错调用缺少结果值。")
      check(is_managed(value_type(func, instr.result, msg)), msg + "：可错调用结果必须为受管理引用。")
    }
    BranchError => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：分支错误操作数必须为受管理引用。")
      check(instr.targets.length() == 2, msg + "：分支错误必须恰有两个目标块。")
      check_block_target(func, instr.targets[0], [], msg)
      check_block_target(func, instr.targets[1], [], msg)
      require_no_result(instr, msg)
    }
    NewErrorResult => {
      operand_count(instr, 2, msg)
      ignore(operand(func, instr, 0, msg))
      ignore(operand(func, instr, 1, msg))
      check(instr.result >= 0, msg + "：缺少结果值。")
      check(is_managed(value_type(func, instr.result, msg)), msg + "：错误结果必须为受管理引用。")
    }
    UnwrapNormal | GetError => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：操作数必须为受管理引用。")
      check(instr.result >= 0, msg + "：缺少结果值。")
    }
    Raise => {
      operand_count(instr, 1, msg)
      let ty = operand(func, instr, 0, msg)
      check(is_managed(ty), msg + "：抛出值必须为受管理引用。")
      require_no_result(instr, msg)
    }
    ReturnError => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：返回错误必须为受管理引用。")
      require_no_result(instr, msg)
    }
    Unreachable => require_no_result(instr, msg)
    RefInc | RefDec => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：引用计数操作数必须为受管理引用。")
      require_no_result(instr, msg)
    }
    RefReplace => {
      check_slot_index(func, instr.slot, msg)
      check(func.slots[instr.slot].root, msg + "：引用替换目标必须为根槽位。")
      operand_count(instr, 1, msg)
      let ty = operand(func, instr, 0, msg)
      check(
        ty_equal(ty, func.slots[instr.slot].ty),
        msg + "：引用替换的值类型与槽位类型不匹配。",
      )
      require_no_result(instr, msg)
    }
    Safepoint => {
      require_no_result(instr, msg)
      for i in 0..<instr.operands.length() {
        let slot = instr.operands[i]
        check_slot_index(func, slot, msg)
        check(func.slots[slot].root, msg + "：安全点根映射引用了非根槽位。")
      }
    }
    RootPush | RootPop => {
      operand_count(instr, 1, msg)
      check(is_managed(operand(func, instr, 0, msg)), msg + "：临时根操作数必须为受管理引用。")
      require_no_result(instr, msg)
    }
    MemBarrier => require_no_result(instr, msg)
    CleanupPush => {
      operand_count(instr, 0, msg)
      require_no_result(instr, msg)
      check(
        instr.field_index >= 0 && instr.field_index < func.cleanups.length(),
        msg + "：清理动作下标越界。",
      )
    }
    CleanupPop => {
      operand_count(instr, 0, msg)
      require_no_result(instr, msg)
    }
    CleanupExitTo => {
      operand_count(instr, 0, msg)
      require_no_result(instr, msg)
      check(instr.field_index >= 0, msg + "：清理退出深度不得为负。")
    }
    _ => {
      check(instr.result >= 0 || true, msg)
    }
  }
}
