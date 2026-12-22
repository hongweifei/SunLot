/// 优化管线单元测试。

test "优化：常量折叠与死代码删除" {
  let b = @ir.new_func_builder("合计", "sunlot_合计", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let a = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(a, 2L))
  let c = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c, 3L))
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_bin(@ir.IntAdd, sum, a, c))
  let unused = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_bin(@ir.IntMul, unused, a, c))
  b.emit(@ir.instr_return(sum))
  let m = @ir.new_module("测试")
  ignore(m.add_function(b.finish()))
  let module = { ..m, entry_func: 0 }
  optimize_module(module)
  let instrs = module.functions[0].blocks[0].instrs
  assert_true(instrs.length() == 2)
  assert_true(instrs[0].op == @ir.ConstInt)
  assert_true(instrs[0].int_value == 5L)
  assert_true(instrs[1].op == @ir.Return)
}
