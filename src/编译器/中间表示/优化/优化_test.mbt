/// 优化管线单元测试。

test "优化：常量折叠与死代码删除" {
  let b = @ir.new_func_builder("合计", "sunlot_合计", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let a = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(a, 2L))
  let c = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c, 3L))
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, a, c))
  let unused = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntMul, unused, a, c))
  b.emit(@ir.instr_return(sum))
  let m = @ir.new_module("测试")
  ignore(m.add_function(b.finish()))
  let module = { ..m, entry_func: 0 }
  optimize_module(module)
  let instrs = module.functions[0].blocks[0].instrs
  assert_true(instrs.length() == 2)
  match instrs[0].kind {
    @ir.ConstInt(value~, ..) => assert_eq(value, 5L)
    _ => fail("优化后第 0 条指令应为整数常量。")
  }
  match instrs[1].kind {
    @ir.Return(..) => ()
    _ => fail("优化后第 1 条指令应为返回。")
  }
}
