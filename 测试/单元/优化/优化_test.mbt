///|
/// 优化不变量对照测试：常量折叠、死代码删除、最终校验与重复优化幂等。
/// 端到端运行结果对照由 `测试/集成/优化流程/套件.py` 在优化关闭/开启下执行同一程序比较。

fn opt_const_module() -> @ir.Module {
  let builder = @ir.new_func_builder("合计", "sunlot_合计", @ir.CInternal)
  builder.set_return_type(@ir.ty_i32())
  let a = builder.new_value(@ir.ty_i32())
  builder.emit(@ir.instr_const_int(a, 2L))
  let b = builder.new_value(@ir.ty_i32())
  builder.emit(@ir.instr_const_int(b, 3L))
  let sum = builder.new_value(@ir.ty_i32())
  builder.emit(@ir.instr_int_bin(@ir.IntAdd, sum, a, b))
  let dead = builder.new_value(@ir.ty_i32())
  builder.emit(@ir.instr_int_bin(@ir.IntMul, dead, a, b))
  builder.emit(@ir.instr_return(sum))
  let module = @ir.new_module("优化测试")
  ignore(module.add_function(builder.finish()))
  { ..module, entry_func: 0 }
}

test "优化：常量折叠、死代码删除与校验通过" {
  let module = opt_const_module()
  assert_true(@verify.校验(module).通过)
  @opt.optimize_module(module)
  assert_true(@verify.校验(module).通过)
  let instrs = module.functions[0].blocks[0].instrs
  assert_eq(instrs.length(), 2)
  match instrs[0].kind {
    @ir.ConstInt(value~, ..) => assert_eq(value, 5L)
    _ => fail("优化后第 0 条指令应为整数常量。")
  }
  match instrs[1].kind {
    @ir.Return(..) => ()
    _ => fail("优化后第 1 条指令应为返回。")
  }
}

test "优化：重复优化幂等且规范化转储一致" {
  let first = opt_const_module()
  @opt.optimize_module(first)
  let dump_once = @ir.dump_module(first)
  @opt.optimize_module(first)
  let dump_twice = @ir.dump_module(first)
  assert_eq(dump_once, dump_twice)
  let second = opt_const_module()
  @opt.optimize_module(second)
  @opt.optimize_module(second)
  assert_eq(@ir.dump_module(second), dump_twice)
  assert_true(@verify.校验(first).通过)
}

test "优化：真实前端程序降级后开启优化保持校验与幂等" {
  let source =
    "#语言 中文\n" +
    "合计（整数）为0。序号（整数）为一。\n" +
    "当序号小于等于三时：\n" +
    "    合计增加序号，\n" +
    "    序号增加一。\n"
  let parsed = @entry.parse_package(
    "优化示例",
    [@entry.SourceFileInput::{ file: "循环.sun", source }],
    @entry.default_parse_config(),
  )
  assert_true(parsed.success)
  let semantic = match @check.analyze_package_parts(
    parsed.package,
    "示例",
    "优化示例",
    [],
    @builtin.builtin_type_rules(),
  ) {
    Ok(value) => value
    Err(diags) => {
      fail("语义分析失败：" + diags[0].code + ":" + diags[0].message)
      return
    }
  }
  let module = match @lower.降级(
    @sem.lowering_input(semantic),
    @lower.default_target_params(),
    @lower.default_lower_options(),
  ) {
    Ok(value) => value
    Err(diags) => {
      fail("降级失败：" + diags[0].code + ":" + diags[0].message)
      return
    }
  }
  assert_true(@verify.校验(module).通过)
  @opt.optimize_module(module)
  assert_true(@verify.校验(module).通过)
  let once = @ir.dump_module(module)
  @opt.optimize_module(module)
  assert_eq(@ir.dump_module(module), once)
  assert_true(@verify.校验(module).通过)
}
