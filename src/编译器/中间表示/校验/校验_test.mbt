fn build_valid_module() -> Module {
  let b = new_func_builder("甲", "sunlot_甲", CInternal)
  let p = b.add_param("值", ty_i32())
  b.set_return_type(ty_i32())
  let v = b.new_value(ty_i32())
  b.emit(instr_const_int(v, 7L))
  let s = b.add_slot("局部", ty_i32(), true, false)
  b.emit(instr_slot_write(s, v))
  let r = b.new_value(ty_i32())
  b.emit(instr_slot_read(r, s))
  b.emit(instr_return(r))
  let m = new_module("测试")
  ignore(m.add_function(b.finish()))
  { ..m, entry_func: 0 }
}

test "校验：合法模块通过并生成转储" {
  let m = build_valid_module()
  let result = validate_module(m)
  assert_true(result.通过)
  assert_true(result.诊断列表.length() == 0)
  let text = dump_module(m)
  assert_true(text.length() > 0)
}

test "校验：非法模块返回 SI1xxx 诊断列表" {
  let m = build_valid_module()
  let bad = { ..m, name: "" }
  let result = validate_module(bad)
  assert_true(!result.通过)
  assert_true(result.诊断列表.length() == 1)
  assert_true(result.诊断列表[0].code == "SI1001")
  assert_true(result.诊断列表[0].stage == @pub.Stage::Internal)
}

fn negative_module(b : FuncBuilder) -> Module {
  let m = new_module("校验负例")
  ignore(m.add_function(b.finish()))
  { ..m, entry_func: 0 }
}

fn assert_invalid(m : Module, needle : String) -> Unit raise {
  let result = validate_module(m)
  assert_true(!result.通过)
  assert_true(result.诊断列表.length() == 1)
  assert_true(result.诊断列表[0].code == "SI1001")
  if !result.诊断列表[0].message.contains(needle) {
    fail("期望诊断包含“" + needle + "”，实际为：" + result.诊断列表[0].message)
  }
}

test "校验：标量指令结果类型与常量池越界被拒绝" {
  let b = new_func_builder("坏常量类型", "sunlot_坏常量类型", CInternal)
  b.set_return_type(TBool)
  let v = b.new_value(TBool)
  b.emit(instr_const_int(v, 1L))
  b.emit(instr_return(v))
  assert_invalid(negative_module(b), "整数常量结果必须为整数类型")

  let b2 = new_func_builder("坏常量池", "sunlot_坏常量池", CInternal)
  b2.set_return_type(TText)
  let t = b2.new_value(TText)
  b2.emit(instr_const_text(t, 0))
  b2.emit(instr_return(t))
  assert_invalid(negative_module(b2), "文本常量下标")
}

test "校验：槽位未初始化读取与内存装载宽度越界被拒绝" {
  let b = new_func_builder("未初始化槽", "sunlot_未初始化槽", CInternal)
  b.set_return_type(ty_i32())
  let slot = b.add_slot("局部", ty_i32(), true, false)
  let v = b.new_value(ty_i32())
  b.emit(instr_slot_read(v, slot))
  b.emit(instr_return(v))
  assert_invalid(negative_module(b), "在初始化前被读取")

  let b2 = new_func_builder("宽装载", "sunlot_宽装载", CInternal)
  b2.set_return_type(ty_i32())
  let p = b2.add_param("地址", TRawPtr)
  let addr = b2.new_value(TRawPtr)
  b2.emit(instr_slot_read(addr, p))
  let r = b2.new_value(ty_i32())
  b2.emit(instr_mem_load(r, addr, W64, false))
  b2.emit(instr_return(r))
  assert_invalid(negative_module(b2), "装载宽度超过结果类型宽度")
}

test "校验：间接调用要求函数类型与完整实参签名" {
  let b = new_func_builder("非函数被调", "sunlot_非函数被调", CInternal)
  b.set_return_type(ty_i32())
  let p = b.add_param("被调", TText)
  let callee = b.new_value(TText)
  b.emit(instr_slot_read(callee, p))
  let r = b.new_value(ty_i32())
  b.emit(instr_call_indirect(callee, [], r))
  b.emit(instr_return(r))
  assert_invalid(negative_module(b), "被调值必须为函数类型")

  let b2 = new_func_builder("缺实参被调", "sunlot_缺实参被调", CInternal)
  b2.set_return_type(ty_i32())
  let ft = @ir.TFunc([ty_i32()], ty_i32(), [])
  let p2 = b2.add_param("被调", ft)
  let callee2 = b2.new_value(ft)
  b2.emit(instr_slot_read(callee2, p2))
  let r2 = b2.new_value(ty_i32())
  b2.emit(instr_call_indirect(callee2, [], r2))
  b2.emit(instr_return(r2))
  assert_invalid(negative_module(b2), "实参数量应为 1")
}

test "校验：结构体构造字段数量与不可变字段写入被拒绝" {
  let m = new_module("结构负例")
  ignore(
    m.add_type(
      struct_type_desc(0, "记录", [
        { name: "文本", ty: TText, mutable: false },
      ], ""),
    ),
  )
  let b = new_func_builder("缺字段", "sunlot_缺字段", CInternal)
  b.set_return_type(ty_i32())
  let s = b.new_value(TStruct(0))
  b.emit(instr_struct_new(s, 0, []))
  let z = b.new_value(ty_i32())
  b.emit(instr_const_int(z, 0L))
  b.emit(instr_return(z))
  ignore(m.add_function(b.finish()))
  assert_invalid({ ..m, entry_func: 0 }, "构造字段数量")

  let m2 = new_module("结构负例2")
  ignore(
    m2.add_type(
      struct_type_desc(0, "记录", [
        { name: "文本", ty: TText, mutable: false },
      ], ""),
    ),
  )
  let b3 = new_func_builder("写只读字段2", "sunlot_写只读字段2", CInternal)
  b3.set_return_type(ty_i32())
  let p3 = b3.add_param("文本", TText)
  let t3 = b3.new_value(TText)
  b3.emit(instr_slot_read(t3, p3))
  let s3 = b3.new_value(TStruct(0))
  b3.emit(instr_struct_new(s3, 0, [t3]))
  b3.emit(instr_struct_set(s3, 0, t3))
  let z3 = b3.new_value(ty_i32())
  b3.emit(instr_const_int(z3, 0L))
  b3.emit(instr_return(z3))
  ignore(m2.add_function(b3.finish()))
  assert_invalid({ ..m2, entry_func: 0 }, "不可写入不可变结构体字段")
}

test "校验：数组、枚举与元组聚合索引和类型被拒绝" {
  let b = new_func_builder("数组元素类型", "sunlot_数组元素类型", CInternal)
  b.set_return_type(TText)
  let p = b.add_param("数组", TArray(ty_i32()))
  let arr = b.new_value(TArray(ty_i32()))
  b.emit(instr_slot_read(arr, p))
  let idx = b.new_value(ty_i32())
  b.emit(instr_const_int(idx, 0L))
  let r = b.new_value(TText)
  b.emit(instr_array_get(r, arr, idx))
  b.emit(instr_return(r))
  assert_invalid(negative_module(b), "结果类型应兼容 整数32")

  let m = new_module("枚举负例")
  ignore(
    m.add_type(
      enum_type_desc(1, "枚举", [
        { name: "无", tag: 0, payload: [] },
      ], ""),
    ),
  )
  let b2 = new_func_builder("非法判别子", "sunlot_非法判别子", CInternal)
  b2.set_return_type(ty_i32())
  let en = b2.new_value(TEnum(1))
  b2.emit(instr_enum_new(en, 1, 3, []))
  let z = b2.new_value(ty_i32())
  b2.emit(instr_const_int(z, 0L))
  b2.emit(instr_return(z))
  ignore(m.add_function(b2.finish()))
  assert_invalid({ ..m, entry_func: 0 }, "不存在判别子 3")

  let b3 = new_func_builder("元组越界", "sunlot_元组越界", CInternal)
  b3.set_return_type(ty_i32())
  let c = b3.new_value(ty_i32())
  b3.emit(instr_const_int(c, 0L))
  let tp = b3.new_value(TTuple([ty_i32()]))
  b3.emit(instr_tuple_new(tp, [c]))
  let r3 = b3.new_value(ty_i32())
  b3.emit(instr_tuple_get(r3, tp, 2))
  b3.emit(instr_return(r3))
  assert_invalid(negative_module(b3), "元组字段索引 2 越界")
}

test "校验：平台原语、多路跳转与错误结果协议被拒绝" {
  let b = new_func_builder("缺原语", "sunlot_缺原语", CInternal)
  b.set_return_type(TUnit)
  b.emit(instr_platform_prim(-1, "缺失原语", []))
  b.emit(instr_return_unit())
  assert_invalid(negative_module(b), "未在模块函数表中提供")

  let b2 = new_func_builder("空多路", "sunlot_空多路", CInternal)
  b2.set_return_type(ty_i32())
  let c = b2.new_value(ty_i32())
  b2.emit(instr_const_int(c, 0L))
  b2.emit(instr_switch(c, []))
  assert_invalid(negative_module(b2), "多路跳转至少需要一个目标块")

  let b3 = new_func_builder("错误操作数", "sunlot_错误操作数", CInternal)
  b3.set_return_type(ty_i32())
  let c3 = b3.new_value(ty_i32())
  b3.emit(instr_const_int(c3, 0L))
  let er = b3.new_value(TErrorResult(ty_i32(), []))
  b3.emit(instr_new_error_result(er, c3, c3))
  b3.emit(instr_return(c3))
  assert_invalid(negative_module(b3), "错误操作数必须为错误类型")
}

test "校验：可错调用目标与清理根协议被拒绝" {
  let m = new_module("可错负例")
  let cb = new_func_builder("普通被调", "sunlot_普通被调", CInternal)
  cb.set_return_type(ty_i32())
  let cv = cb.new_value(ty_i32())
  cb.emit(instr_const_int(cv, 0L))
  cb.emit(instr_return(cv))
  let callee = m.add_function(cb.finish())
  let b = new_func_builder("可错调用", "sunlot_可错调用", CInternal)
  b.set_return_type(ty_i32())
  let c = b.new_value(ty_i32())
  b.emit(instr_const_int(c, 0L))
  let res = b.new_value(TErrorResult(ty_i32(), []))
  b.emit(instr_call_fallible(callee, [], res))
  b.emit(instr_return(c))
  ignore(m.add_function(b.finish()))
  assert_invalid({ ..m, entry_func: 1 }, "可错调用目标返回类型必须为错误结果")

  let b2 = new_func_builder("清理越界", "sunlot_清理越界", CInternal)
  b2.set_return_type(ty_i32())
  let c2 = b2.new_value(ty_i32())
  b2.emit(instr_const_int(c2, 0L))
  b2.emit(instr_cleanup_push(0))
  b2.emit(instr_return(c2))
  assert_invalid(negative_module(b2), "清理动作下标 0 越界")

  let b3 = new_func_builder("安全点非根", "sunlot_安全点非根", CInternal)
  b3.set_return_type(ty_i32())
  let slot = b3.add_slot("普通", ty_i32(), true, false)
  let c3 = b3.new_value(ty_i32())
  b3.emit(instr_const_int(c3, 0L))
  b3.emit(instr_slot_write(slot, c3))
  b3.emit(instr_safepoint("调用", [slot]))
  b3.emit(instr_return(c3))
  assert_invalid(negative_module(b3), "安全点根映射引用了非根槽位")
}
