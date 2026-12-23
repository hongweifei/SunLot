/// 模块索引与重复声明校验测试。

fn index_valid_module() -> Module {
  let b = new_func_builder("索引函数", "sunlot_索引函数", CInternal)
  b.set_return_type(ty_i32())
  let v = b.new_value(ty_i32())
  b.emit(instr_const_int(v, 1L))
  b.emit(instr_return(v))
  let m = new_module("索引校验")
  ignore(m.add_function(b.finish()))
  { ..m, entry_func: 0 }
}

test "校验：模块索引过期时拒绝" {
  let m = index_valid_module()
  let funcs = m.functions.copy()
  funcs.push({
    ..m.functions[0],
    name: "额外函数",
    symbol: "sunlot_额外函数",
  })
  let stale = { ..m, functions: funcs }
  let result = validate_module(stale)
  assert_true(!result.通过)
  assert_true(result.诊断列表.length() > 0)
  assert_true(result.诊断列表[0].message.contains("索引不一致"))

  let renamed_funcs = m.functions.copy()
  renamed_funcs[0] = { ..renamed_funcs[0], name: "改名函数" }
  let renamed = { ..m, functions: renamed_funcs }
  let renamed_result = validate_module(renamed)
  assert_true(!renamed_result.通过)
  assert_true(renamed_result.诊断列表[0].message.contains("索引不一致"))
}

test "校验：指令类型表引用越界被拒绝" {
  let b = new_func_builder("坏类型引用", "sunlot_坏类型引用", CInternal)
  b.set_return_type(TUnit)
  let bad_ty = TypeId::from_int(99)
  let value = b.new_value(TStruct(bad_ty))
  b.emit(instr_alloc(value, bad_ty))
  b.emit(instr_return_unit())
  let m = new_module("坏指令索引")
  ignore(m.add_function(b.finish()))
  let result = validate_module({ ..m, entry_func: 0 })
  assert_true(!result.通过)
  assert_true(result.诊断列表[0].message.contains("类型编号"))
}

test "校验：重复全局名、外部名与类型名被拒绝" {
  let m = new_module("重复声明")
  ignore(m.add_global({
    name: "全局",
    ty: ty_i32(),
    mutable: false,
    root: false,
    has_init: false,
    init_int: 0L,
    line: 0,
    col: 0,
  }))
  ignore(m.add_global({
    name: "全局",
    ty: ty_i32(),
    mutable: false,
    root: false,
    has_init: false,
    init_int: 0L,
    line: 0,
    col: 0,
  }))
  let result = validate_module(m)
  assert_true(!result.通过)
  assert_true(result.诊断列表[0].message.contains("重复"))

  let ext = new_module("外部重复")
  ignore(ext.add_external({
    name: "外部",
    symbol: "外部符号",
    params: [],
    ret_ty: TUnit,
    conv: CExternal,
    is_syscall: false,
  }))
  ignore(ext.add_external({
    name: "外部",
    symbol: "外部符号二",
    params: [],
    ret_ty: TUnit,
    conv: CExternal,
    is_syscall: false,
  }))
  let ext_result = validate_module(ext)
  assert_true(!ext_result.通过)
  assert_true(ext_result.诊断列表[0].message.contains("重复"))

  let types = new_module("类型重复")
  ignore(types.add_type(struct_type_desc(
    default_target_layout(), 1, "甲", [], "测试",
  )))
  ignore(types.add_type(struct_type_desc(
    default_target_layout(), 2, "甲", [], "测试",
  )))
  let type_result = validate_module(types)
  assert_true(!type_result.通过)
  assert_true(type_result.诊断列表[0].message.contains("重复"))
}
