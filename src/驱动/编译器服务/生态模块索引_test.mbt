/// 生态包前缀改写、入口包装与模块合并的符号索引回归测试。

/// 构造返回常量的测试函数。
fn eco_test_func(name : String, symbol : String) -> @ir.Function {
  let b = @ir.new_func_builder(name, symbol, @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let value = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(value, 7L))
  b.emit(@ir.instr_return(value))
  b.finish()
}

test "生态模块：前缀改写后重建索引并可合并与包装入口" {
  let base_builder = @ir.new_module("主包")
  let base_entry = base_builder.add_function(
    eco_test_func("程序入口", "sunlot_程序入口"),
  )
  let base = base_builder.with_entry(base_entry)

  let eco = @ir.new_module("生态样本")
  let make_id = eco.add_function(eco_test_func("make", "sunlot_make"))
  let init_entry = eco.add_function(
    eco_test_func("程序入口", "sunlot_程序入口"),
  )
  ignore(
    eco.add_global({
      name: "全局",
      ty: @ir.ty_i32(),
      mutable: true,
      root: false,
      has_init: true,
      init_int: 0L,
      line: 1,
      col: 1,
    }),
  )
  ignore(
    eco.add_external({
      name: "ext",
      library: "",
      symbol: "sunlot_ext",
      params: [],
      ret_ty: @ir.ty_i32(),
      conv: @ir.CExternal,
      is_syscall: false,
    }),
  )
  ignore(
    eco.add_type(
      @ir.struct_type_desc(
        @ir.default_target_layout(), 1, "盒子", [], "生态",
      ),
    ),
  )
  let export_item : @ir.Export = { name: "点", func: make_id }
  let eco_module = eco
    .with_exports([export_item])
    .with_entry(init_entry)
  let detached = detach_module_entry(
    eco_module, "__生态包入口_moonbitlang_core_cmp",
  )
  assert_true(detached.symbol_table_issues().length() == 0)
  assert_true(detached.entry_func < 0)
  assert_true(
    detached.find_function("__生态包入口_moonbitlang_core_cmp").is_valid(),
  )

  let path = "moonbitlang/core/cmp"
  let prefixed = prefix_ecosystem_module(detached, path, [])
  assert_true(prefixed.symbol_table_issues().length() == 0)
  let prefixed_make = prefixed.find_function(path + "::make")
  assert_true(prefixed_make.is_valid())
  assert_eq(
    prefixed.find_function_by_symbol("sunlot_" + path + "::make"),
    prefixed_make,
  )
  let init_name = path + "::__生态包入口_moonbitlang_core_cmp"
  assert_true(prefixed.find_function(init_name).is_valid())
  assert_true(prefixed.find_global(path + "::全局").is_valid())
  assert_true(prefixed.find_external(path + "::ext").is_valid())
  assert_true(prefixed.find_type_by_name(path + "::盒子").is_valid())
  assert_eq(prefixed.exports[0].name, path + "::点")
  assert_eq(prefixed.exports[0].func, prefixed_make)

  let merged = match @ir.合并模块(base, prefixed) {
    Ok(value) => value
    Err(message) => fail("生态模块合并失败：" + message)
  }
  assert_true(merged.symbol_table_issues().length() == 0)
  assert_eq(merged.function_at(merged.entry_func).name, "程序入口")

  let linked = match prepend_entry_initializers(merged, [init_name]) {
    Ok(value) => value
    Err(diagnostics) => fail("入口包装失败：" + diagnostics[0].message)
  }
  assert_true(linked.symbol_table_issues().length() == 0)
  let wrapper = linked.function_at(linked.entry_func)
  assert_eq(wrapper.name, "程序入口")
  let user_entry = linked.find_function("__用户入口")
  assert_true(user_entry.is_valid())
  assert_true(user_entry != linked.entry_func)
  assert_eq(linked.function_at(user_entry).name, "__用户入口")
  assert_true(linked.find_function(init_name).is_valid())
  assert_true(@verify.校验(linked).通过)
}
