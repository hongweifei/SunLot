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

test "校验：向量结果类型放宽为向量类型，操作数形状仍严格检查" {
  // 正例：结果类型取 128 位向量、指令形状取 i8x16，与 MoonBit 的 V128 擦除一致。
  let ok = new_func_builder("向量结果擦除", "sunlot_向量结果擦除", CInternal)
  ok.set_return_type(TVector(V128Bits))
  let lane = ok.new_value(TInt(I8, Signed))
  ok.emit(instr_const_int(lane, 1L))
  let left = ok.new_value(TVector(I8x16))
  ok.emit(instr_vector_splat(left, lane, I8x16))
  let right = ok.new_value(TVector(I8x16))
  ok.emit(instr_vector_splat(right, lane, I8x16))
  let sum = ok.new_value(TVector(V128Bits))
  ok.emit(instr_vector_binary(VecAdd, sum, left, right, I8x16))
  ok.emit(instr_return(sum))
  let ok_result = validate_module(negative_module(ok))
  if !ok_result.通过 {
    fail("期望向量结果类型擦除后通过校验，实际诊断：" + ok_result.诊断列表[0].message)
  }

  // 负例：结果类型放宽后，操作数形状与指令形状不符仍须报错。
  let bad = new_func_builder("向量操作数形状", "sunlot_向量操作数形状", CInternal)
  bad.set_return_type(TVector(V128Bits))
  let lane2 = bad.new_value(TInt(I8, Signed))
  bad.emit(instr_const_int(lane2, 1L))
  let left2 = bad.new_value(TVector(I8x16))
  bad.emit(instr_vector_splat(left2, lane2, I8x16))
  let lane16 = bad.new_value(TInt(I16, Signed))
  bad.emit(instr_const_int(lane16, 2L))
  let right2 = bad.new_value(TVector(I16x8))
  bad.emit(instr_vector_splat(right2, lane16, I16x8))
  let sum2 = bad.new_value(TVector(V128Bits))
  bad.emit(instr_vector_binary(VecAdd, sum2, left2, right2, I8x16))
  bad.emit(instr_return(sum2))
  assert_invalid(negative_module(bad), "右操作数类型必须为向量[i8x16]")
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

test "校验：向量运算族合法组合通过且不含冗余诊断" {
  let b = new_func_builder("向量运算正例", "sunlot_向量运算正例", CInternal)
  let p = b.add_param("甲", TVector(I32x4))
  let a = b.new_value(TVector(I32x4))
  b.emit(instr_slot_read(a, p))
  let q = b.add_param("乙", TVector(I32x4))
  let c = b.new_value(TVector(I32x4))
  b.emit(instr_slot_read(c, q))
  let add = b.new_value(TVector(I32x4))
  b.emit(instr_vector_binary(VecAdd, add, a, c, I32x4))
  let neg = b.new_value(TVector(I32x4))
  b.emit(instr_vector_unary(VecNeg, neg, add, I32x4))
  let shl = b.new_value(TVector(I32x4))
  b.emit(instr_vector_shift(VecShl, shl, neg, 31, I32x4))
  let cmp = b.new_value(TVector(I32x4))
  b.emit(instr_vector_compare(VecGtS, cmp, shl, c, I32x4))
  let any = b.new_value(TBool)
  b.emit(instr_vector_reduce(VecAnyTrue, any, cmp, I32x4))
  let bits = b.new_value(ty_i32())
  b.emit(instr_vector_reduce(VecBitmask, bits, shl, I32x4))
  let all = b.new_value(TBool)
  b.emit(instr_vector_reduce(VecAllTrue, all, a, I32x4))
  let combined = b.new_value(TBool)
  b.emit(instr_bool_bin(BoolAnd, combined, all, any))
  b.set_return_type(TBool)
  b.emit(instr_return(combined))
  assert_true(validate_module(negative_module(b)).通过)
}

test "校验：向量运算族非法组合与类型错误被明确拒绝" {
  let mk = fn(op : VectorBinaryOp, shape : VecShape) -> Module {
    let b = new_func_builder("向量二元负例", "sunlot_向量二元负例", CInternal)
    let p = b.add_param("甲", TVector(shape))
    let a = b.new_value(TVector(shape))
    b.emit(instr_slot_read(a, p))
    let r = b.new_value(TVector(shape))
    b.emit(instr_vector_binary(op, r, a, a, shape))
    b.set_return_type(TVector(shape))
    b.emit(instr_return(r))
    negative_module(b)
  }
  assert_invalid(mk(VecDiv, I32x4), "向量除”不支持形状[i32x4]")
  assert_invalid(mk(VecMinS, F32x4), "向量有符号最小”不支持形状[f32x4]")
  assert_invalid(mk(VecMinF, I32x4), "向量浮点最小”不支持形状[i32x4]")
  assert_invalid(mk(VecPMaxF, I64x2), "向量浮点伪最大”不支持形状[i64x2]")
  assert_invalid(mk(VecMul, V128Bits), "向量乘”不支持形状[v128]")
  assert_invalid(mk(VecMinU, V128Bits), "向量无符号最小”不支持形状[v128]")

  let mk_ok = fn(op : VectorBinaryOp, shape : VecShape) -> Module {
    let b = new_func_builder("向量二元正例", "sunlot_向量二元正例", CInternal)
    let p = b.add_param("甲", TVector(shape))
    let a = b.new_value(TVector(shape))
    b.emit(instr_slot_read(a, p))
    let r = b.new_value(TVector(shape))
    b.emit(instr_vector_binary(op, r, a, a, shape))
    b.set_return_type(TVector(shape))
    b.emit(instr_return(r))
    negative_module(b)
  }
  for entry in [
    (@ir.VecMul, @ir.I8x16),
    (@ir.VecMinS, @ir.I64x2),
    (@ir.VecMaxU, @ir.I64x2),
    (@ir.VecMinF, @ir.F32x4),
    (@ir.VecMaxF, @ir.F64x2),
    (@ir.VecPMinF, @ir.F32x4),
    (@ir.VecPMaxF, @ir.F64x2),
  ] {
    let result = validate_module(mk_ok(entry.0, entry.1))
    if !result.通过 {
      fail(result.诊断列表[0].message)
    }
  }

  let b_lhs = new_func_builder("向量操作数类型", "sunlot_向量操作数类型", CInternal)
  let p = b_lhs.add_param("甲", TVector(I16x8))
  let a = b_lhs.new_value(TVector(I16x8))
  b_lhs.emit(instr_slot_read(a, p))
  let wrong = b_lhs.new_value(ty_i32())
  b_lhs.emit(instr_vector_binary(VecAdd, wrong, a, a, I16x8))
  b_lhs.set_return_type(TVector(I16x8))
  b_lhs.emit(instr_return(a))
  assert_invalid(negative_module(b_lhs), "向量二元运算结果类型必须为向量类型")

  let b_arg = new_func_builder("向量右操作数类型", "sunlot_向量右操作数类型", CInternal)
  let p_arg = b_arg.add_param("甲", TVector(I16x8))
  let a_arg = b_arg.new_value(TVector(I16x8))
  b_arg.emit(instr_slot_read(a_arg, p_arg))
  let p_arg2 = b_arg.add_param("乙", TVector(F32x4))
  let other = b_arg.new_value(TVector(F32x4))
  b_arg.emit(instr_slot_read(other, p_arg2))
  let r_arg = b_arg.new_value(TVector(I16x8))
  b_arg.emit(instr_vector_binary(VecAdd, r_arg, a_arg, other, I16x8))
  b_arg.set_return_type(TVector(I16x8))
  b_arg.emit(instr_return(r_arg))
  assert_invalid(negative_module(b_arg), "右操作数类型必须为向量[i16x8]")

  let b_shift_shape = new_func_builder("浮点移位负例", "sunlot_浮点移位负例", CInternal)
  let ps = b_shift_shape.add_param("甲", TVector(F32x4))
  let fs = b_shift_shape.new_value(TVector(F32x4))
  b_shift_shape.emit(instr_slot_read(fs, ps))
  let rs = b_shift_shape.new_value(TVector(F32x4))
  b_shift_shape.emit(instr_vector_shift(VecShl, rs, fs, 1, F32x4))
  b_shift_shape.set_return_type(TVector(F32x4))
  b_shift_shape.emit(instr_return(rs))
  assert_invalid(negative_module(b_shift_shape), "向量左移”不支持形状[f32x4]")

  let b_shift_amount = new_func_builder("移位越界负例", "sunlot_移位越界负例", CInternal)
  let pa = b_shift_amount.add_param("甲", TVector(I8x16))
  let va = b_shift_amount.new_value(TVector(I8x16))
  b_shift_amount.emit(instr_slot_read(va, pa))
  let ra = b_shift_amount.new_value(TVector(I8x16))
  b_shift_amount.emit(instr_vector_shift(VecShl, ra, va, 8, I8x16))
  b_shift_amount.set_return_type(TVector(I8x16))
  b_shift_amount.emit(instr_return(ra))
  assert_invalid(negative_module(b_shift_amount), "移位立即数必须在 0 到 7 之间")

  let b_shift_neg = new_func_builder("移位负量负例", "sunlot_移位负量负例", CInternal)
  let pn = b_shift_neg.add_param("甲", TVector(I8x16))
  let vn = b_shift_neg.new_value(TVector(I8x16))
  b_shift_neg.emit(instr_slot_read(vn, pn))
  let rn = b_shift_neg.new_value(TVector(I8x16))
  b_shift_neg.emit(instr_vector_shift(VecShrU, rn, vn, -1, I8x16))
  b_shift_neg.set_return_type(TVector(I8x16))
  b_shift_neg.emit(instr_return(rn))
  assert_invalid(negative_module(b_shift_neg), "实际为 -1")

  let b_cmp_u64 = new_func_builder("无符号64比较正例", "sunlot_无符号64比较正例", CInternal)
  let pu = b_cmp_u64.add_param("甲", TVector(I64x2))
  let vu = b_cmp_u64.new_value(TVector(I64x2))
  b_cmp_u64.emit(instr_slot_read(vu, pu))
  let ru = b_cmp_u64.new_value(TVector(I64x2))
  b_cmp_u64.emit(instr_vector_compare(VecLtU, ru, vu, vu, I64x2))
  b_cmp_u64.set_return_type(TVector(I64x2))
  b_cmp_u64.emit(instr_return(ru))
  let cmp_u64_result = validate_module(negative_module(b_cmp_u64))
  if !cmp_u64_result.通过 {
    fail(cmp_u64_result.诊断列表[0].message)
  }

  let b_cmp_fp = new_func_builder("浮点有符号比较负例", "sunlot_浮点有符号比较负例", CInternal)
  let pf = b_cmp_fp.add_param("甲", TVector(F64x2))
  let vf = b_cmp_fp.new_value(TVector(F64x2))
  b_cmp_fp.emit(instr_slot_read(vf, pf))
  let rf = b_cmp_fp.new_value(TVector(F64x2))
  b_cmp_fp.emit(instr_vector_compare(VecGtS, rf, vf, vf, F64x2))
  b_cmp_fp.set_return_type(TVector(F64x2))
  b_cmp_fp.emit(instr_return(rf))
  assert_invalid(negative_module(b_cmp_fp), "向量有符号大于”不支持形状[f64x2]")

  let b_cmp_wrong = new_func_builder("比较结果类型负例", "sunlot_比较结果类型负例", CInternal)
  let pcw = b_cmp_wrong.add_param("甲", TVector(F32x4))
  let vcw = b_cmp_wrong.new_value(TVector(F32x4))
  b_cmp_wrong.emit(instr_slot_read(vcw, pcw))
  let rwrong = b_cmp_wrong.new_value(ty_i32())
  b_cmp_wrong.emit(instr_vector_compare(VecEq, rwrong, vcw, vcw, F32x4))
  b_cmp_wrong.set_return_type(TVector(F32x4))
  b_cmp_wrong.emit(instr_return(vcw))
  assert_invalid(negative_module(b_cmp_wrong), "向量比较结果类型必须为向量类型")

  let b_red = new_func_builder("位型规约正例", "sunlot_位型规约正例", CInternal)
  let pr = b_red.add_param("甲", TVector(V128Bits))
  let vr = b_red.new_value(TVector(V128Bits))
  b_red.emit(instr_slot_read(vr, pr))
  let out = b_red.new_value(TBool)
  b_red.emit(instr_vector_reduce(VecAllTrue, out, vr, V128Bits))
  let bits_out = b_red.new_value(ty_i32())
  b_red.emit(instr_vector_reduce(VecBitmask, bits_out, vr, V128Bits))
  b_red.set_return_type(ty_i32())
  b_red.emit(instr_return(bits_out))
  let bits_reduce_result = validate_module(negative_module(b_red))
  if !bits_reduce_result.通过 {
    fail(bits_reduce_result.诊断列表[0].message)
  }

  let b_red_fp = new_func_builder("浮点规约负例", "sunlot_浮点规约负例", CInternal)
  let prf = b_red_fp.add_param("甲", TVector(F32x4))
  let vrf = b_red_fp.new_value(TVector(F32x4))
  b_red_fp.emit(instr_slot_read(vrf, prf))
  let out_fp = b_red_fp.new_value(TBool)
  b_red_fp.emit(instr_vector_reduce(VecAllTrue, out_fp, vrf, F32x4))
  b_red_fp.set_return_type(TBool)
  b_red_fp.emit(instr_return(out_fp))
  assert_invalid(negative_module(b_red_fp), "向量全真”不支持形状[f32x4]")

  let b_shift_bits = new_func_builder("位型移位负例", "sunlot_位型移位负例", CInternal)
  let psb = b_shift_bits.add_param("甲", TVector(V128Bits))
  let vsb = b_shift_bits.new_value(TVector(V128Bits))
  b_shift_bits.emit(instr_slot_read(vsb, psb))
  let rsb = b_shift_bits.new_value(TVector(V128Bits))
  b_shift_bits.emit(instr_vector_shift(VecShl, rsb, vsb, 1, V128Bits))
  b_shift_bits.set_return_type(TVector(V128Bits))
  b_shift_bits.emit(instr_return(rsb))
  assert_invalid(negative_module(b_shift_bits), "向量左移”不支持形状[v128]")

  let b_not_fp = new_func_builder("浮点位非正例", "sunlot_浮点位非正例", CInternal)
  let pnf = b_not_fp.add_param("甲", TVector(F64x2))
  let vnf = b_not_fp.new_value(TVector(F64x2))
  b_not_fp.emit(instr_slot_read(vnf, pnf))
  let rnf = b_not_fp.new_value(TVector(F64x2))
  b_not_fp.emit(instr_vector_unary(VecNot, rnf, vnf, F64x2))
  b_not_fp.set_return_type(TVector(F64x2))
  b_not_fp.emit(instr_return(rnf))
  let not_fp_result = validate_module(negative_module(b_not_fp))
  if !not_fp_result.通过 {
    fail(not_fp_result.诊断列表[0].message)
  }

  let b_red_ty = new_func_builder("规约结果类型负例", "sunlot_规约结果类型负例", CInternal)
  let prt = b_red_ty.add_param("甲", TVector(I8x16))
  let vrt = b_red_ty.new_value(TVector(I8x16))
  b_red_ty.emit(instr_slot_read(vrt, prt))
  let bad_bits = b_red_ty.new_value(TBool)
  b_red_ty.emit(instr_vector_reduce(VecBitmask, bad_bits, vrt, I8x16))
  b_red_ty.set_return_type(TBool)
  b_red_ty.emit(instr_return(bad_bits))
  assert_invalid(negative_module(b_red_ty), "结果类型必须为 整数32")
}

test "校验：向量通道提取与替换的形状、下标、类型与符号模式" {
  let cases : Array[(VecShape, Ty, Ty, Ty)] = [
    (I8x16, TInt(I8, Unsigned), TInt(I8, Signed), TInt(I8, Signed)),
    (I16x8, TInt(I16, Unsigned), TInt(I16, Signed), TInt(I16, Unsigned)),
    (I32x4, ty_u32(), ty_i32(), ty_i32()),
    (I64x2, ty_u64(), ty_i64(), ty_i64()),
    (F32x4, TFloat(F32), TFloat(F32), TFloat(F32)),
    (F64x2, TFloat(F64), TFloat(F64), TFloat(F64)),
  ]
  for entry in cases {
    let shape = entry.0
    let unsigned_ty = entry.1
    let signed_ty = entry.2
    let value_ty = entry.3
    let is_float = shape is F32x4 || shape is F64x2
    let b = new_func_builder("通道正例", "sunlot_通道正例", CInternal)
    let p = b.add_param("向量", TVector(shape))
    let v = b.new_value(TVector(shape))
    b.emit(instr_slot_read(v, p))
    let extracted = b.new_value(unsigned_ty)
    b.emit(instr_vector_extract_lane(extracted, v, shape, 0, false))
    let scalar = b.new_value(value_ty)
    if is_float {
      b.emit(instr_const_float(scalar, 1.5))
    } else {
      b.emit(instr_const_int(scalar, 7L))
    }
    let replaced = b.new_value(TVector(shape))
    b.emit(instr_vector_replace_lane(replaced, v, scalar, shape, 0))
    let signed_out = if is_float {
      extracted
    } else {
      let out = b.new_value(signed_ty)
      b.emit(instr_vector_extract_lane(out, replaced, shape, 1, true))
      out
    }
    let _ = signed_out
    b.set_return_type(TVector(shape))
    b.emit(instr_return(replaced))
    let result = validate_module(negative_module(b))
    if !result.通过 {
      fail(result.诊断列表[0].message)
    }
  }

  let b_bad_lane = new_func_builder("通道越界", "sunlot_通道越界", CInternal)
  let p = b_bad_lane.add_param("向量", TVector(I32x4))
  let v = b_bad_lane.new_value(TVector(I32x4))
  b_bad_lane.emit(instr_slot_read(v, p))
  let out = b_bad_lane.new_value(ty_i32())
  b_bad_lane.emit(instr_vector_extract_lane(out, v, I32x4, 4, false))
  b_bad_lane.set_return_type(ty_i32())
  b_bad_lane.emit(instr_return(out))
  assert_invalid(negative_module(b_bad_lane), "通道下标必须在 0 到 3 之间")

  let b_bad_replace = new_func_builder("替换越界", "sunlot_替换越界", CInternal)
  let p2 = b_bad_replace.add_param("向量", TVector(I16x8))
  let v2 = b_bad_replace.new_value(TVector(I16x8))
  b_bad_replace.emit(instr_slot_read(v2, p2))
  let scalar = b_bad_replace.new_value(TInt(I16, Signed))
  b_bad_replace.emit(instr_const_int(scalar, 1L))
  let r = b_bad_replace.new_value(TVector(I16x8))
  b_bad_replace.emit(instr_vector_replace_lane(r, v2, scalar, I16x8, -1))
  b_bad_replace.set_return_type(TVector(I16x8))
  b_bad_replace.emit(instr_return(r))
  assert_invalid(negative_module(b_bad_replace), "通道下标必须在 0 到 7 之间")

  let b_bad_result = new_func_builder("提取结果类型", "sunlot_提取结果类型", CInternal)
  let p3 = b_bad_result.add_param("向量", TVector(I8x16))
  let v3 = b_bad_result.new_value(TVector(I8x16))
  b_bad_result.emit(instr_slot_read(v3, p3))
  let wrong = b_bad_result.new_value(TInt(I8, Signed))
  b_bad_result.emit(instr_vector_extract_lane(wrong, v3, I8x16, 0, false))
  b_bad_result.set_return_type(TInt(I8, Signed))
  b_bad_result.emit(instr_return(wrong))
  assert_invalid(negative_module(b_bad_result), "提取结果类型必须为 无符号整数8")

  let b_bad_scalar = new_func_builder("替换标量类型", "sunlot_替换标量类型", CInternal)
  let p4 = b_bad_scalar.add_param("向量", TVector(F32x4))
  let v4 = b_bad_scalar.new_value(TVector(F32x4))
  b_bad_scalar.emit(instr_slot_read(v4, p4))
  let wrong_f = b_bad_scalar.new_value(TFloat(F64))
  b_bad_scalar.emit(instr_const_float(wrong_f, 1.0))
  let rf = b_bad_scalar.new_value(TVector(F32x4))
  b_bad_scalar.emit(instr_vector_replace_lane(rf, v4, wrong_f, F32x4, 0))
  b_bad_scalar.set_return_type(TVector(F32x4))
  b_bad_scalar.emit(instr_return(rf))
  assert_invalid(negative_module(b_bad_scalar), "通道替换标量必须为单精度浮点，实际为 双精度浮点数")

  let b_bits = new_func_builder("位型通道拒绝", "sunlot_位型通道拒绝", CInternal)
  let p5 = b_bits.add_param("向量", TVector(V128Bits))
  let v5 = b_bits.new_value(TVector(V128Bits))
  b_bits.emit(instr_slot_read(v5, p5))
  let out5 = b_bits.new_value(ty_i64())
  b_bits.emit(instr_vector_extract_lane(out5, v5, V128Bits, 0, false))
  b_bits.set_return_type(ty_i64())
  b_bits.emit(instr_return(out5))
  assert_invalid(negative_module(b_bits), "通道提取“零扩展”不支持形状[v128]")

  let b_signed_float = new_func_builder("浮点符号提取", "sunlot_浮点符号提取", CInternal)
  let p6 = b_signed_float.add_param("向量", TVector(F64x2))
  let v6 = b_signed_float.new_value(TVector(F64x2))
  b_signed_float.emit(instr_slot_read(v6, p6))
  let out6 = b_signed_float.new_value(TFloat(F64))
  b_signed_float.emit(instr_vector_extract_lane(out6, v6, F64x2, 0, true))
  b_signed_float.set_return_type(TFloat(F64))
  b_signed_float.emit(instr_return(out6))
  assert_invalid(negative_module(b_signed_float), "通道提取“有符号”不支持形状[f64x2]")
}

test "校验：向量内存装载与存储的形状、地址与结果类型" {
  let b = new_func_builder("向量内存正例", "sunlot_向量内存正例", CInternal)
  let addr_slot = b.add_param("地址", TRawPtr)
  let addr = b.new_value(TRawPtr)
  b.emit(instr_slot_read(addr, addr_slot))
  let v = b.new_value(TVector(I32x4))
  b.emit(instr_vector_load(v, addr, I32x4))
  b.emit(instr_vector_store(addr, v, I32x4))
  b.set_return_type(TVector(I32x4))
  b.emit(instr_return(v))
  let result = validate_module(negative_module(b))
  if !result.通过 {
    fail(result.诊断列表[0].message)
  }

  let b_int = new_func_builder("整数地址正例", "sunlot_整数地址正例", CInternal)
  let addr2_slot = b_int.add_param("地址", ty_i64())
  let addr2 = b_int.new_value(ty_i64())
  b_int.emit(instr_slot_read(addr2, addr2_slot))
  let v2 = b_int.new_value(TVector(F64x2))
  b_int.emit(instr_vector_load(v2, addr2, F64x2))
  b_int.emit(instr_vector_store(addr2, v2, F64x2))
  b_int.set_return_type(TVector(F64x2))
  b_int.emit(instr_return(v2))
  let int_result = validate_module(negative_module(b_int))
  if !int_result.通过 {
    fail(int_result.诊断列表[0].message)
  }

  let b_bad_addr = new_func_builder("坏地址", "sunlot_坏地址", CInternal)
  let bad_addr_slot = b_bad_addr.add_param("地址", TFloat(F64))
  let bad_addr = b_bad_addr.new_value(TFloat(F64))
  b_bad_addr.emit(instr_slot_read(bad_addr, bad_addr_slot))
  let v3 = b_bad_addr.new_value(TVector(I32x4))
  b_bad_addr.emit(instr_vector_load(v3, bad_addr, I32x4))
  b_bad_addr.set_return_type(TVector(I32x4))
  b_bad_addr.emit(instr_return(v3))
  assert_invalid(negative_module(b_bad_addr), "向量装载地址操作数必须为原始指针或整数")

  let b_bad_store_addr = new_func_builder("坏存储地址", "sunlot_坏存储地址", CInternal)
  let bad_dst_slot = b_bad_store_addr.add_param("地址", TBool)
  let bad_dst = b_bad_store_addr.new_value(TBool)
  b_bad_store_addr.emit(instr_slot_read(bad_dst, bad_dst_slot))
  let v4 = b_bad_store_addr.new_value(TVector(I32x4))
  b_bad_store_addr.emit(instr_vector_store(bad_dst, v4, I32x4))
  b_bad_store_addr.set_return_type(TUnit)
  b_bad_store_addr.emit(instr_return_unit())
  assert_invalid(negative_module(b_bad_store_addr), "向量存储地址操作数必须为原始指针或整数")

  let b_bad_result = new_func_builder("装载结果", "sunlot_装载结果", CInternal)
  let addr5_slot = b_bad_result.add_param("地址", TRawPtr)
  let addr5 = b_bad_result.new_value(TRawPtr)
  b_bad_result.emit(instr_slot_read(addr5, addr5_slot))
  let wrong = b_bad_result.new_value(ty_i32())
  b_bad_result.emit(instr_vector_load(wrong, addr5, I32x4))
  b_bad_result.set_return_type(TVector(F32x4))
  b_bad_result.emit(instr_return(wrong))
  assert_invalid(negative_module(b_bad_result), "向量装载结果类型必须为向量类型")

  let b_bad_value = new_func_builder("存储值", "sunlot_存储值", CInternal)
  let addr6_slot = b_bad_value.add_param("地址", TRawPtr)
  let addr6 = b_bad_value.new_value(TRawPtr)
  b_bad_value.emit(instr_slot_read(addr6, addr6_slot))
  let other = b_bad_value.new_value(TVector(I64x2))
  b_bad_value.emit(instr_vector_store(addr6, other, I32x4))
  b_bad_value.set_return_type(TUnit)
  b_bad_value.emit(instr_return_unit())
  assert_invalid(negative_module(b_bad_value), "存储值操作数类型必须为向量[i32x4]")
}
