/// 生成器指令全覆盖与栈映射测试。

fn add_stub(module : @ir.Module, name : String) -> Unit {
  let b = @ir.new_func_builder(name, name, @ir.CInternal)
  ignore(b.add_param("甲", @ir.ty_i64()))
  ignore(b.add_param("乙", @ir.ty_i64()))
  ignore(b.add_param("丙", @ir.ty_i64()))
  b.set_return_type(@ir.TRawPtr)
  let zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(zero, 0L))
  let ptr = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_convert(@ir.IntToPtr, ptr, zero))
  b.emit(@ir.instr_return(ptr))
  ignore(module.add_function(b.finish()))
}

fn make_runtime_stubs(module : @ir.Module) -> Unit {
  let names : Array[String] = [
    "运行库_分配对象", "运行库_数组新建", "运行库_数组扩容", "运行库_定长数组新建",
    "运行库_文本新建", "运行库_文本连接", "运行库_文本切片", "运行库_字节串新建",
    "运行库_表新建", "运行库_表取", "运行库_表包含", "运行库_映射新建",
    "运行库_映射取", "运行库_映射置", "运行库_映射删", "运行库_映射长度",
    "运行库_映射迭代", "运行库_错误新建",
  ]
  for name in names {
    add_stub(module, name)
  }
}

test "生成器：聚合、容器、字符串与内存指令全覆盖" {
  let m = @ir.new_module("测试")
  ignore(
    m.add_type(
      @ir.struct_type_desc(@ir.default_target_layout(), 0, "记录", [
        { name: "甲", ty: @ir.ty_i32(), mutable: true },
        { name: "乙", ty: @ir.ty_i32(), mutable: true },
      ], ""),
    ),
  )
  ignore(
    m.add_type(
      @ir.enum_type_desc(@ir.default_target_layout(), 1, "枚举", [
        { name: "无", tag: 0, payload: [] },
        { name: "有", tag: 1, payload: [@ir.ty_i32()] },
      ], ""),
    ),
  )
  let cfb = @ir.new_func_builder("可错被调", "sunlot_可错被调", @ir.CInternal)
  let result_ty = @ir.TErrorResult(@ir.ty_i32(), [])
  cfb.set_return_type(result_ty)
  let cv = cfb.new_value(@ir.ty_i32())
  cfb.emit(@ir.instr_const_int(cv, 0L))
  let zero_i = cfb.new_value(@ir.ty_i64())
  cfb.emit(@ir.instr_const_int(zero_i, 0L))
  let zero_p = cfb.new_value(@ir.TRawPtr)
  cfb.emit(@ir.instr_convert(@ir.IntToPtr, zero_p, zero_i))
  let zero_e = cfb.new_value(@ir.TError(None))
  cfb.emit(@ir.instr_convert(@ir.PtrToRef, zero_e, zero_p))
  let cfr = cfb.new_value(result_ty)
  cfb.emit(@ir.instr_new_error_result(cfr, cv, zero_e))
  cfb.emit(@ir.instr_return(cfr))
  let callee_idx = m.add_function(cfb.finish())
  let wb = @ir.new_func_builder("闭包目标", "sunlot_闭包目标", @ir.CInternal)
  ignore(wb.add_param("环境", @ir.TRawPtr))
  wb.set_return_type(@ir.ty_i32())
  let wv = wb.new_value(@ir.ty_i32())
  wb.emit(@ir.instr_const_int(wv, 0L))
  wb.emit(@ir.instr_return(wv))
  let closure_target = m.add_function(wb.finish())
  let b = @ir.new_func_builder("全覆盖", "sunlot_全覆盖", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let p_obj = b.add_param("对象", @ir.TRawPtr)
  let p_text = b.add_param("文本", @ir.TText)
  let p_bytes = b.add_param("字节串", @ir.TBytes)
  let p_arr = b.add_param("数组", @ir.TArray(@ir.ty_i32()))
  let p_fixed = b.add_param("定长", @ir.TFixedArray(@ir.ty_i32(), 4))
  let p_map = b.add_param("映射", @ir.TMap(@ir.ty_i32(), @ir.ty_i32()))
  let p_table = b.add_param("表", @ir.TTable(@ir.ty_i32(), @ir.ty_i32()))
  let obj = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_slot_read(obj, p_obj))
  let text = b.new_value(@ir.TText)
  b.emit(@ir.instr_slot_read(text, p_text))
  let bytes = b.new_value(@ir.TBytes)
  b.emit(@ir.instr_slot_read(bytes, p_bytes))
  let arr = b.new_value(@ir.TArray(@ir.ty_i32()))
  b.emit(@ir.instr_slot_read(arr, p_arr))
  let fixed = b.new_value(@ir.TFixedArray(@ir.ty_i32(), 4))
  b.emit(@ir.instr_slot_read(fixed, p_fixed))
  let map = b.new_value(@ir.TMap(@ir.ty_i32(), @ir.ty_i32()))
  b.emit(@ir.instr_slot_read(map, p_map))
  let table = b.new_value(@ir.TTable(@ir.ty_i32(), @ir.ty_i32()))
  b.emit(@ir.instr_slot_read(table, p_table))
  let c0 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c0, 0L))
  let c1 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c1, 1L))
  let c8 = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_const_int(c8, 8L))
  let zero_i64 = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_const_int(zero_i64, 0L))
  let zero_ptr = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_convert(@ir.IntToPtr, zero_ptr, zero_i64))
  let zero_error = b.new_value(@ir.TError(None))
  b.emit(@ir.instr_convert(@ir.PtrToRef, zero_error, zero_ptr))
  // 记录与元组。
  let st = b.new_value(@ir.TStruct(0))
  b.emit(@ir.instr_struct_new(st, 0, [c0, c1]))
  let sv = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_struct_get(sv, st, 0))
  b.emit(@ir.instr_struct_set(st, 1, c1))
  let tp = b.new_value(@ir.TTuple([@ir.ty_i32(), @ir.ty_i32()]))
  b.emit(@ir.instr_tuple_new(tp, [c0, c1]))
  let tv = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_tuple_get(tv, tp, 0))
  let tl = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_tuple_len(tl, tp))
  // 数组与定长数组。
  let na = b.new_value(@ir.TArray(@ir.ty_i32()))
  b.emit(@ir.instr_array_new(na, c8))
  let ag = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_array_get(ag, arr, c0))
  b.emit(@ir.instr_array_set(arr, c0, c1))
  let al = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_array_len(al, arr))
  b.emit(@ir.instr_array_grow(arr, c8))
  let nf = b.new_value(@ir.TFixedArray(@ir.ty_i32(), 4))
  b.emit(@ir.instr_fixed_array_new(nf, c8))
  let fg = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_fixed_array_get(fg, fixed, c0))
  b.emit(@ir.instr_fixed_array_set(fixed, c0, c1))
  let fl = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_fixed_array_len(fl, fixed))
  // 映射与表。
  let nm = b.new_value(@ir.TMap(@ir.ty_i32(), @ir.ty_i32()))
  b.emit(@ir.instr_map_new(nm, c8))
  let mg = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_map_get(mg, map, c0))
  b.emit(@ir.instr_map_set(map, c0, c1))
  b.emit(@ir.instr_map_remove(map, c0))
  let ml = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_map_len(ml, map))
  let it = b.new_value(@ir.TMap(@ir.ty_i32(), @ir.ty_i32()))
  b.emit(@ir.instr_map_iter(it, map))
  let nt = b.new_value(@ir.TTable(@ir.ty_i32(), @ir.ty_i32()))
  b.emit(@ir.instr_table_new(nt, c8))
  let tg = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_table_get(tg, table, c0))
  let tc = b.new_value(@ir.TBool)
  b.emit(@ir.instr_table_contains(tc, table, c0))
  // 枚举、错误与闭包。
  let en = b.new_value(@ir.TEnum(1))
  b.emit(@ir.instr_enum_new(en, 1, 1, [c0]))
  let et = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_enum_tag(et, en))
  let ep = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_enum_payload(ep, en, 0))
  let er = b.new_value(@ir.TError(None))
  b.emit(@ir.instr_error_new(er, @ir.TypeId::from_int(0), text, text, c0))
  let eid = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_error_type_id(eid, er))
  let emsg = b.new_value(@ir.TText)
  b.emit(@ir.instr_error_message(emsg, er))
  let epay = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_error_payload(epay, er))
  let cl = b.new_value(@ir.TFunc([], @ir.ty_i32(), []))
  b.emit(@ir.instr_closure_new(cl, closure_target, obj))
  let ce = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_closure_entry(ce, cl))
  let cenv = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_closure_env(cenv, cl))
  // 字符串与字节串。
  let ns = b.new_value(@ir.TText)
  b.emit(@ir.instr_string_new(ns, c8))
  let cc = b.new_value(@ir.TText)
  b.emit(@ir.instr_text_concat(cc, text, text))
  let sl = b.new_value(@ir.TText)
  b.emit(@ir.instr_text_slice(sl, text, c0, c1))
  let nb = b.new_value(@ir.TBytes)
  b.emit(@ir.instr_bytes_new(nb, c8))
  let bb = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_bytes_byte_at(bb, bytes, c0))
  // 内存、类型标识、分配与地址。
  let al2 = b.new_value(@ir.TStruct(0))
  b.emit(@ir.instr_alloc(al2, 0))
  let oid = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_object_type_id(oid, al2))
  let ad = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_addr_of(ad, p_obj))
  let dv = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_deref(dv, ad))
  // 错误结果与可错调用。
  let eres = b.new_value(result_ty)
  b.emit(@ir.instr_new_error_result(eres, c0, zero_error))
  let un = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_unwrap_normal(un, eres))
  let ge = b.new_value(@ir.TError(None))
  b.emit(@ir.instr_get_error(ge, eres))
  let cf = b.new_value(result_ty)
  b.emit(@ir.instr_call_fallible(callee_idx, [], cf))
  let ce2 = b.new_value(result_ty)
  b.emit(@ir.instr_call_external(0, [c0], ce2))
  b.emit(@ir.instr_return(c0))
  ignore(m.add_function(b.finish()))
  // 外部声明与静态外部函数链接项。
  ignore(
    m.add_external({
      name: "外部函数链接项",
      library: "",
      symbol: "运行库_分配对象",
      params: [@ir.ty_i32()],
      ret_ty: result_ty,
      conv: @ir.CExternal,
      is_syscall: false,
    }),
  )
  make_runtime_stubs(m)
  let module = m.with_entry(1)
  assert_true(@verify.validate_module(module).通过)
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
  assert_true(compiled.functions.length() == module.functions.length())
  assert_true(compiled.stack_maps.length() > 0)
}

test "生成器：错误分支、抛出、返回错误与不可达" {
  let m = @ir.new_module("测试")
  let b = @ir.new_func_builder("错误流", "sunlot_错误流", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let c0 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c0, 0L))
  let zero_i64 = b.new_value(@ir.ty_i64())
  b.emit(@ir.instr_const_int(zero_i64, 0L))
  let zero_ptr = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_convert(@ir.IntToPtr, zero_ptr, zero_i64))
  let zero_error = b.new_value(@ir.TError(None))
  b.emit(@ir.instr_convert(@ir.PtrToRef, zero_error, zero_ptr))
  let er = b.new_value(@ir.TErrorResult(@ir.ty_i32(), []))
  b.emit(@ir.instr_new_error_result(er, c0, zero_error))
  let ok_block = b.add_block("正常")
  let err_block = b.add_block("错误")
  b.emit(@ir.instr_branch_error(er, ok_block, err_block))
  b.set_block(ok_block)
  b.emit(@ir.instr_return(c0))
  b.set_block(err_block)
  let text_index = m.add_constant(@ir.CText("错"))
  let err_text = b.new_value(@ir.TText)
  b.emit(@ir.instr_const_text(err_text, text_index))
  let msg = b.new_value(@ir.TError(None))
  b.emit(@ir.instr_error_new(msg, @ir.TypeId::from_int(0), err_text, err_text, c0))
  b.emit(@ir.instr_raise(msg))
  ignore(m.add_function(b.finish()))
  let result_ty = @ir.TErrorResult(@ir.ty_i32(), [])
  let b2 = @ir.new_func_builder("返回错误", "sunlot_返回错误", @ir.CInternal)
  b2.set_return_type(result_ty)
  let text_index2 = m.add_constant(@ir.CText("错"))
  let err_text2 = b2.new_value(@ir.TText)
  b2.emit(@ir.instr_const_text(err_text2, text_index2))
  let msg2 = b2.new_value(@ir.TError(None))
  let c2 = b2.new_value(@ir.ty_i32())
  b2.emit(@ir.instr_const_int(c2, 0L))
  b2.emit(@ir.instr_error_new(msg2, @ir.TypeId::from_int(0), err_text2, err_text2, c2))
  let res2 = b2.new_value(result_ty)
  b2.emit(@ir.instr_new_error_result(res2, c2, msg2))
  b2.emit(@ir.instr_return_error(res2))
  ignore(m.add_function(b2.finish()))
  let b3 = @ir.new_func_builder("不可达", "sunlot_不可达", @ir.CInternal)
  b3.set_return_type(@ir.ty_i32())
  b3.emit(@ir.instr_unreachable())
  ignore(m.add_function(b3.finish()))
  make_runtime_stubs(m)
  let module = m.with_entry(0)
  assert_true(@verify.validate_module(module).通过)
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
}

test "生成器：栈映射覆盖调用点活跃受管理值" {
  let m = @ir.new_module("测试")
  let sb = @ir.new_func_builder("接收文本", "sunlot_接收文本", @ir.CInternal)
  ignore(sb.add_param("文本", @ir.TText))
  sb.set_return_type(@ir.ty_i32())
  let sc = sb.new_value(@ir.ty_i32())
  sb.emit(@ir.instr_const_int(sc, 0L))
  sb.emit(@ir.instr_return(sc))
  let callee = m.add_function(sb.finish())
  let b = @ir.new_func_builder("映射", "sunlot_映射", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let p = b.add_param("文本", @ir.TText)
  let t = b.new_value(@ir.TText)
  b.emit(@ir.instr_slot_read(t, p))
  let r = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_call(callee, [t], r))
  let c = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c, 0L))
  b.emit(@ir.instr_return(c))
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(1)
  assert_true(@verify.validate_module(module).通过)
  let compiled = compile_module(module)
  assert_true(compiled.stack_maps.length() > 0)
  let mut found = false
  for entry in compiled.stack_maps {
    if entry.function_index == 1 && entry.live_managed.length() > 0 {
      found = true
    }
  }
  assert_true(found)
  assert_true(compiled.functions[1].frame_size > 0)
}
