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
  m.with_entry(0)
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
  let bad = m.with_name("")
  let result = validate_module(bad)
  assert_true(!result.通过)
  assert_true(result.诊断列表.length() == 1)
  assert_true(result.诊断列表[0].code == "SI1001")
  assert_true(result.诊断列表[0].stage == @pub.Stage::Internal)
}

fn negative_module(b : FuncBuilder) -> Module {
  let m = new_module("校验负例")
  ignore(m.add_function(b.finish()))
  m.with_entry(0)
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
      struct_type_desc(default_target_layout(), 0, "记录", [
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
  assert_invalid(m.with_entry(0), "构造字段数量")

  let m2 = new_module("结构负例2")
  ignore(
    m2.add_type(
      struct_type_desc(default_target_layout(), 0, "记录", [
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
  assert_invalid(m2.with_entry(0), "不可写入不可变结构体字段")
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
      enum_type_desc(default_target_layout(), 1, "枚举", [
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
  assert_invalid(m.with_entry(0), "不存在判别子 3")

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
  b.emit(
    instr_platform_prim(
      @ir.ValueId::from_int(-1), PlatformPrimitive::Initialize,
      @ir.FunctionId::from_int(99), [],
    ),
  )
  b.emit(instr_return_unit())
  assert_invalid(negative_module(b), "目标函数编号越界")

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

test "校验：间接调用校验完整结果与错误效应签名" {
  let m = new_module("间接效应")
  ignore(
    m.add_type(
      error_type_desc(default_target_layout(), 0, "失败", [], ""),
    ),
  )
  let b = new_func_builder("效应调用", "sunlot_效应调用", CInternal)
  b.set_return_type(ty_i32())
  let ft = @ir.TFunc([ty_i32()], ty_i32(), [0])
  let p = b.add_param("被调", ft)
  let callee = b.new_value(ft)
  b.emit(instr_slot_read(callee, p))
  let arg = b.new_value(ty_i32())
  b.emit(instr_const_int(arg, 1L))
  let r = b.new_value(ty_i32())
  b.emit(instr_call_indirect(callee, [arg], r))
  b.emit(instr_return(r))
  ignore(m.add_function(b.finish()))
  assert_invalid(m.with_entry(0), "结果类型")

  let m2 = new_module("间接效应2")
  ignore(m2.add_constant(CText("错")))
  ignore(
    m2.add_type(
      error_type_desc(default_target_layout(), 0, "失败", [], ""),
    ),
  )
  let b2 = new_func_builder("错实参调用", "sunlot_错实参调用", CInternal)
  b2.set_return_type(ty_i32())
  let p2 = b2.add_param("被调", ft)
  let callee2 = b2.new_value(ft)
  b2.emit(instr_slot_read(callee2, p2))
  let bad = b2.new_value(TText)
  b2.emit(instr_const_text(bad, 0))
  let r2 = b2.new_value(TErrorResult(ty_i32(), [0]))
  b2.emit(instr_call_indirect(callee2, [bad], r2))
  let z = b2.new_value(ty_i32())
  b2.emit(instr_const_int(z, 0L))
  b2.emit(instr_return(z))
  ignore(m2.add_function(b2.finish()))
  assert_invalid(m2.with_entry(0), "第 1 个实参类型不匹配")

  let ok_module = build_valid_module()
  ignore(
    ok_module.add_type(
      error_type_desc(default_target_layout(), 0, "失败", [], ""),
    ),
  )
  let ok_builder = new_func_builder("效应结果", "sunlot_效应结果", CInternal)
  ok_builder.set_return_type(ty_i32())
  let ft_ok = @ir.TFunc([ty_i32()], ty_i32(), [0])
  let param = ok_builder.add_param("被调", ft_ok)
  let callee_ok = ok_builder.new_value(ft_ok)
  ok_builder.emit(instr_slot_read(callee_ok, param))
  let arg_ok = ok_builder.new_value(ty_i32())
  ok_builder.emit(instr_const_int(arg_ok, 1L))
  let er = ok_builder.new_value(TErrorResult(ty_i32(), [0]))
  ok_builder.emit(instr_call_indirect(callee_ok, [arg_ok], er))
  let normal = ok_builder.new_value(ty_i32())
  ok_builder.emit(instr_unwrap_normal(normal, er))
  ok_builder.emit(instr_return(normal))
  ignore(ok_module.add_function(ok_builder.finish()))
  assert_true(validate_module(ok_module.with_entry(0)).通过)
}

test "校验：聚合类型载荷、映射值类型与闭包入口签名被拒绝" {
  let map_module = new_module("映射负例")
  ignore(map_module.add_constant(CText("键")))
  let b = new_func_builder("映射值类型", "sunlot_映射值类型", CInternal)
  b.set_return_type(ty_i32())
  let p = b.add_param("映射", TMap(TText, ty_i32()))
  let map_val = b.new_value(TMap(TText, ty_i32()))
  b.emit(instr_slot_read(map_val, p))
  let key = b.new_value(TText)
  b.emit(instr_const_text(key, 0))
  b.emit(instr_map_set(map_val, key, key))
  let z = b.new_value(ty_i32())
  b.emit(instr_const_int(z, 0L))
  b.emit(instr_return(z))
  ignore(map_module.add_function(b.finish()))
  assert_invalid(map_module.with_entry(0), "类型应兼容")

  let b2 = new_func_builder("元组元素类型", "sunlot_元组元素类型", CInternal)
  b2.set_return_type(ty_i32())
  let c = b2.new_value(ty_i32())
  b2.emit(instr_const_int(c, 1L))
  let tp = b2.new_value(TTuple([ty_i32()]))
  b2.emit(instr_tuple_new(tp, [c]))
  let bad_tuple = b2.new_value(TTuple([TText]))
  b2.emit(instr_tuple_new(bad_tuple, [c]))
  b2.emit(instr_return(c))
  assert_invalid(negative_module(b2), "类型应兼容")

  let m = new_module("闭包负例")
  let cb = new_func_builder("闭包入口", "sunlot_闭包入口", CInternal)
  cb.set_return_type(ty_i32())
  let cv = cb.new_value(ty_i32())
  cb.emit(instr_const_int(cv, 0L))
  cb.emit(instr_return(cv))
  ignore(m.add_function(cb.finish()))
  let b3 = new_func_builder("错闭包", "sunlot_错闭包", CInternal)
  b3.set_return_type(TUnit)
  let ft = @ir.TFunc([ty_i32()], TText, [])
  let cl = b3.new_value(ft)
  let env = b3.new_value(ty_i64())
  b3.emit(instr_const_int(env, 0L))
  let envp = b3.new_value(TRawPtr)
  b3.emit(instr_convert(IntToPtr, envp, env))
  b3.emit(instr_closure_new(cl, 0, envp))
  b3.emit(instr_return_unit())
  ignore(m.add_function(b3.finish()))
  assert_invalid(m.with_entry(1), "闭包入口函数参数数量")

  let em = new_module("错误载荷负例")
  ignore(em.add_constant(CText("消息")))
  ignore(em.add_type(error_type_desc(
    default_target_layout(),
    0,
    "失败",
    [{ name: "文本错误", tag: 0, payload: [TText] }],
    "",
  )))
  let eb = new_func_builder("错误载荷", "sunlot_错误载荷", CInternal)
  eb.set_return_type(ty_i32())
  let msg = eb.new_value(TText)
  eb.emit(instr_const_text(msg, 0))
  let payload = eb.new_value(ty_i32())
  eb.emit(instr_const_int(payload, 1L))
  let err = eb.new_value(TError(Some(0)))
  eb.emit(instr_error_new(err, @ir.TypeId::from_int(0), msg, msg, payload))
  let z = eb.new_value(ty_i32())
  eb.emit(instr_const_int(z, 0L))
  eb.emit(instr_return(z))
  ignore(em.add_function(eb.finish()))
  assert_invalid(em.with_entry(0), "错误载荷类型")
}

test "校验：类型描述布局、错误名、多路标签与平台原语契约被拒绝" {
  let bad_layout = { ..default_target_layout(), pointer_bytes: 3 }
  let lb = new_func_builder("坏布局", "sunlot_坏布局", CInternal)
  lb.set_return_type(TUnit)
  lb.emit(instr_return_unit())
  let lm = new_module_with_layout("坏布局", bad_layout)
  ignore(lm.add_function(lb.finish()))
  assert_invalid(lm.with_entry(0), "目标布局契约无效")

  let m = new_module("类型描述负例")
  let mut desc = struct_type_desc(
    default_target_layout(), 0, "记录",
    [{ name: "文本", ty: TText, mutable: false }], "",
  )
  desc = { ..desc, size: desc.size + 8 }
  ignore(m.add_type(desc))
  let b = new_func_builder("类型负例", "sunlot_类型负例", CInternal)
  b.set_return_type(TUnit)
  b.emit(instr_return_unit())
  ignore(m.add_function(b.finish()))
  assert_invalid(m.with_entry(0), "结构体大小")

  let em = new_module("错误名负例")
  let mut err_desc = error_type_desc(
    default_target_layout(), 0, "包::错误", [], "",
  )
  err_desc = { ..err_desc, error_name: "别名" }
  ignore(em.add_type(err_desc))
  let eb = new_func_builder("错误名", "sunlot_错误名", CInternal)
  eb.set_return_type(TUnit)
  eb.emit(instr_return_unit())
  ignore(em.add_function(eb.finish()))
  assert_invalid(em.with_entry(0), "未对应类型名称")

  let local_m = new_module("字段负例")
  ignore(local_m.add_type(enum_type_desc(
    default_target_layout(), 0, "枚举",
    [{ name: "无", tag: 0, payload: [] }], "",
  )))
  let b2 = new_func_builder("多路标签", "sunlot_多路标签", CInternal)
  b2.set_return_type(ty_i32())
  let s = b2.new_value(ty_i32())
  b2.emit(instr_const_int(s, 0L))
  let t = b2.add_block("目标")
  b2.emit(instr_switch(s, [switch_case(2, t, [])]))
  b2.set_block(t)
  let r = b2.new_value(ty_i32())
  b2.emit(instr_const_int(r, 0L))
  b2.emit(instr_return(r))
  ignore(local_m.add_function(b2.finish()))
  assert_invalid(local_m.with_entry(0), "判别标签")

  let b3 = new_func_builder("平台契约", "sunlot_平台契约", CInternal)
  b3.set_return_type(ty_i32())
  let z = b3.new_value(ty_i32())
  b3.emit(instr_const_int(z, 0L))
  b3.emit(
    instr_platform_prim(
      z, PlatformPrimitive::Initialize, @ir.FunctionId::from_int(0), [],
    ),
  )
  b3.emit(instr_return(z))
  let pm = new_module("平台负例")
  let pb = new_func_builder("平台_初始化", "sunlot_平台_初始化", CInternal)
  pb.set_return_type(ty_i32())
  let pv = pb.new_value(ty_i32())
  pb.emit(instr_const_int(pv, 0L))
  pb.emit(instr_return(pv))
  ignore(pm.add_function(pb.finish()))
  ignore(pm.add_function(b3.finish()))
  assert_invalid(pm.with_entry(1), "未标记为平台")

  let mismatch = new_module("平台名不匹配")
  let wrong_target = new_func_builder("普通", "sunlot_普通", CInternal)
  wrong_target.set_return_type(ty_i32())
  let wv = wrong_target.new_value(ty_i32())
  wrong_target.emit(instr_const_int(wv, 0L))
  wrong_target.emit(instr_return(wv))
  let mut wrong_func = wrong_target.finish()
  wrong_func = { ..wrong_func, is_platform: true }
  ignore(mismatch.add_function(wrong_func))
  ignore(mismatch.add_function(b3.finish()))
  assert_invalid(mismatch.with_entry(1), "绑定的目标函数名")

  let ok_platform = new_module("平台正例")
  let ok_target = new_func_builder("平台_初始化", "sunlot_平台_初始化", CInternal)
  ok_target.set_return_type(ty_i32())
  let tv = ok_target.new_value(ty_i32())
  ok_target.emit(instr_const_int(tv, 0L))
  ok_target.emit(instr_return(tv))
  let mut ok_target_func = ok_target.finish()
  ok_target_func = { ..ok_target_func, is_platform: true }
  ignore(ok_platform.add_function(ok_target_func))
  let ok_caller = new_func_builder("平台调用", "sunlot_平台调用", CInternal)
  ok_caller.set_return_type(ty_i32())
  let rv = ok_caller.new_value(ty_i32())
  ok_caller.emit(
    instr_platform_prim(
      rv, PlatformPrimitive::Initialize, @ir.FunctionId::from_int(0), [],
    ),
  )
  ok_caller.emit(instr_return(rv))
  ignore(ok_platform.add_function(ok_caller.finish()))
  assert_true(validate_module(ok_platform.with_entry(1)).通过)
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
  assert_invalid(m.with_entry(1), "可错调用目标返回类型必须为错误结果")

  let b2 = new_func_builder("清理越界", "sunlot_清理越界", CInternal)
  b2.set_return_type(ty_i32())
  let c2 = b2.new_value(ty_i32())
  b2.emit(instr_const_int(c2, 0L))
  b2.emit(instr_cleanup_push(CleanupId::from_int(0)))
  b2.emit(instr_return(c2))
  assert_invalid(negative_module(b2), "清理动作下标 0 越界")

  let b3 = new_func_builder("安全点非根", "sunlot_安全点非根", CInternal)
  b3.set_return_type(ty_i32())
  let slot = b3.add_slot("普通", ty_i32(), true, false)
  let c3 = b3.new_value(ty_i32())
  b3.emit(instr_const_int(c3, 0L))
  b3.emit(instr_slot_write(slot, c3))
  b3.emit(instr_safepoint(SafepointKind::Call, [slot]))
  b3.emit(instr_return(c3))
  assert_invalid(negative_module(b3), "安全点根映射引用了非根槽位")
}


test "校验：向量构造、广播与取半的形状和标量类型被严格检查" {
  let b = new_func_builder("向量半部类型", "sunlot_向量半部类型", CInternal)
  b.set_return_type(TVector(V128Bits))
  let low = b.new_value(ty_i32())
  b.emit(instr_const_int(low, 1L))
  let high = b.new_value(ty_i64())
  b.emit(instr_const_int(high, 2L))
  let vec = b.new_value(TVector(V128Bits))
  b.emit(instr_vector_make(vec, low, high))
  b.emit(instr_return(vec))
  assert_invalid(negative_module(b), "向量构造半部操作数必须为整数64")

  let b2 = new_func_builder("向量广播通道", "sunlot_向量广播通道", CInternal)
  b2.set_return_type(TVector(I8x16))
  let scalar = b2.new_value(ty_i32())
  b2.emit(instr_const_int(scalar, 1L))
  let vec2 = b2.new_value(TVector(I8x16))
  b2.emit(instr_vector_splat(vec2, scalar, I8x16))
  b2.emit(instr_return(vec2))
  assert_invalid(negative_module(b2), "广播标量必须为")

  let b3 = new_func_builder("向量取半源形状", "sunlot_向量取半源形状", CInternal)
  b3.set_return_type(ty_i64())
  let lane = b3.new_value(TInt(I8, Signed))
  b3.emit(instr_const_int(lane, 1L))
  let zero = b3.new_value(TVector(I8x16))
  b3.emit(instr_vector_splat(zero, lane, I8x16))
  let out = b3.new_value(ty_i64())
  b3.emit(instr_vector_half_extract(out, zero, LowHalf))
  b3.emit(instr_return(out))
  assert_invalid(negative_module(b3), "向量取半操作数必须为 128 位向量")
}

test "校验：向量广播支持全部形状并拒绝错误通道标量" {
  let cases : Array[(VecShape, Ty)] = [
    (V128Bits, TInt(I64, Signed)),
    (I8x16, TInt(I8, Signed)),
    (I16x8, TInt(I16, Signed)),
    (I32x4, TInt(I32, Signed)),
    (I64x2, TInt(I64, Signed)),
    (F32x4, TFloat(F32)),
    (F64x2, TFloat(F64)),
  ]
  for entry in cases {
    let shape = entry.0
    let lane_ty = entry.1
    let b = new_func_builder("广播正例", "sunlot_广播正例", CInternal)
    b.set_return_type(TVector(shape))
    let scalar = b.new_value(lane_ty)
    match lane_ty {
      TFloat(_) => b.emit(instr_const_float(scalar, 1.5))
      _ => b.emit(instr_const_int(scalar, 3L))
    }
    let vec = b.new_value(TVector(shape))
    b.emit(instr_vector_splat(vec, scalar, shape))
    b.emit(instr_return(vec))
    assert_true(validate_module(negative_module(b)).通过)
  }
  let wrong = new_func_builder("广播负例", "sunlot_广播负例", CInternal)
  wrong.set_return_type(TVector(I16x8))
  let scalar = wrong.new_value(TInt(I32, Signed))
  wrong.emit(instr_const_int(scalar, 3L))
  let vec = wrong.new_value(TVector(I16x8))
  wrong.emit(instr_vector_splat(vec, scalar, I16x8))
  wrong.emit(instr_return(vec))
  assert_invalid(negative_module(wrong), "向量[i16x8]广播标量必须为")
  let wrong_float = new_func_builder("广播浮点负例", "sunlot_广播浮点负例", CInternal)
  wrong_float.set_return_type(TVector(F32x4))
  let f32 = wrong_float.new_value(TFloat(F64))
  wrong_float.emit(instr_const_float(f32, 1.5))
  let vec_f = wrong_float.new_value(TVector(F32x4))
  wrong_float.emit(instr_vector_splat(vec_f, f32, F32x4))
  wrong_float.emit(instr_return(vec_f))
  assert_invalid(negative_module(wrong_float), "向量[f32x4]广播标量必须为")
}

test "校验：安全点表与指令不一致及根栈不平衡被拒绝" {
  let b = new_func_builder("非安全点条目", "sunlot_非安全点条目", CInternal)
  b.set_return_type(ty_i32())
  let v = b.new_value(ty_i32())
  b.emit(instr_const_int(v, 0L))
  b.emit(instr_return(v))
  let bad_sp = {
    ..b.finish(),
    safepoints: [{
      block: @ir.BlockId::from_int(0),
      instr_index: 0,
      kind: SafepointKind::Call,
      live_slots: [],
    }],
  }
  let m = new_module("安全点表非指令")
  ignore(m.add_function(bad_sp))
  assert_invalid(m.with_entry(0), "未指向安全点指令")

  let b2 = new_func_builder("种类不一致", "sunlot_种类不一致", CInternal)
  b2.set_return_type(ty_i32())
  let v2 = b2.new_value(ty_i32())
  b2.emit(instr_const_int(v2, 0L))
  b2.emit(instr_safepoint(SafepointKind::Check, []))
  b2.emit(instr_return(v2))
  let bad_kind = {
    ..b2.finish(),
    safepoints: [{
      block: @ir.BlockId::from_int(0),
      instr_index: 1,
      kind: SafepointKind::Call,
      live_slots: [],
    }],
  }
  let m2 = new_module("安全点表种类")
  ignore(m2.add_function(bad_kind))
  assert_invalid(m2.with_entry(0), "种类与目标指令的安全点种类不一致")

  let b3 = new_func_builder("根栈欠压", "sunlot_根栈欠压", CInternal)
  b3.set_return_type(TUnit)
  let p = b3.add_param("文本", TText)
  let text = b3.new_value(TText)
  b3.emit(instr_slot_read(text, p))
  b3.emit(instr_root_pop(text))
  b3.emit(instr_return_unit())
  assert_invalid(negative_module(b3), "临时根弹出次数多于压入次数")
}


test "校验：转换位宽、内存存储宽度与尾调用返回类型被严格检查" {
  let b = new_func_builder("截断同宽", "sunlot_截断同宽", CInternal)
  b.set_return_type(ty_i32())
  let p = b.add_param("值", ty_i32())
  let src = b.new_value(ty_i32())
  b.emit(instr_slot_read(src, p))
  let dst = b.new_value(ty_i32())
  b.emit(instr_convert(IntTrunc, dst, src))
  b.emit(instr_return(dst))
  assert_invalid(negative_module(b), "整数截断要求目标位宽小于源位宽")

  let b2 = new_func_builder("存储超宽", "sunlot_存储超宽", CInternal)
  b2.set_return_type(TUnit)
  let pa = b2.add_param("地址", TRawPtr)
  let addr = b2.new_value(TRawPtr)
  b2.emit(instr_slot_read(addr, pa))
  let val = b2.new_value(ty_i32())
  b2.emit(instr_const_int(val, 1L))
  b2.emit(instr_mem_store(addr, val, W64))
  b2.emit(instr_return_unit())
  assert_invalid(negative_module(b2), "存储宽度超过值类型宽度")

  let m = new_module("尾调用负例")
  let cb = new_func_builder("长返回", "sunlot_长返回", CInternal)
  cb.set_return_type(ty_i64())
  let cv = cb.new_value(ty_i64())
  cb.emit(instr_const_int(cv, 1L))
  cb.emit(instr_return(cv))
  let callee = m.add_function(cb.finish())
  let tb = new_func_builder("尾调用者", "sunlot_尾调用者", CInternal)
  tb.set_return_type(ty_i32())
  tb.emit(instr_tail_call(callee, []))
  tb.emit(instr_unreachable())
  ignore(m.add_function(tb.finish()))
  assert_invalid(m.with_entry(1), "尾调用目标返回类型应为")
}
