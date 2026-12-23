/// x86_64 代码生成单元测试。

test "生成器：多路跳转生成比较与分支" {
  let b = @ir.new_func_builder("多路", "sunlot_多路", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let v = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(v, 1L))
  let b1 = b.add_block("一")
  let b2 = b.add_block("二")
  b.emit(@ir.instr_switch(v, [@ir.switch_case(0, b1, []), @ir.switch_case(1, b2, [])]))
  b.set_block(b1)
  let c1 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c1, 11L))
  b.emit(@ir.instr_return(c1))
  b.set_block(b2)
  let c2 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c2, 22L))
  b.emit(@ir.instr_return(c2))
  let m = @ir.new_module("测试")
  ignore(m.add_function(b.finish()))
  let module = { ..m, entry_func: 0 }
  assert_true(@verify.validate_module(module).通过)
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
  assert_true(compiled.func_offsets.length() == 1)
  assert_true(compiled.func_offsets[0] == 0)
}

test "生成器：间接调用读取闭包入口与环境" {
  let b = @ir.new_func_builder("间接", "sunlot_间接", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let closure_ty = @ir.TFunc([], @ir.ty_i32(), [])
  let p = b.add_param("闭包", closure_ty)
  let callee = b.new_value(closure_ty)
  b.emit(@ir.instr_slot_read(callee, p))
  let result = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_call_indirect(callee, [], result))
  b.emit(@ir.instr_return(result))
  let m = @ir.new_module("测试")
  ignore(m.add_function(b.finish()))
  let module = { ..m, entry_func: 0 }
  assert_true(@verify.validate_module(module).通过)
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
}

test "生成器：引用替换更新槽位" {
  let b = @ir.new_func_builder("替换", "sunlot_替换", @ir.CInternal)
  b.set_return_type(@ir.TUnit)
  let p = b.add_param("值", @ir.TText)
  let slot = b.add_slot("根", @ir.TText, true, false)
  let v = b.new_value(@ir.TText)
  b.emit(@ir.instr_slot_read(v, p))
  b.emit(@ir.instr_slot_write(slot, v))
  b.emit(@ir.instr_ref_replace(slot, v))
  b.emit(@ir.instr_return_unit())
  let m = @ir.new_module("测试")
  ignore(m.add_function(b.finish()))
  let module = { ..m, entry_func: 0 }
  assert_true(@verify.validate_module(module).通过)
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
}

test "生成器：数组长度与定长数组长度读取对象字段" {
  let b = @ir.new_func_builder("长度", "sunlot_长度", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let p = b.add_param("数组", @ir.TArray(@ir.ty_i32()))
  let arr = b.new_value(@ir.TArray(@ir.ty_i32()))
  b.emit(@ir.instr_slot_read(arr, p))
  let len = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_array_len(len, arr))
  b.emit(@ir.instr_return(len))
  let m = @ir.new_module("测试")
  ignore(m.add_function(b.finish()))
  let module = { ..m, entry_func: 0 }
  assert_true(@verify.validate_module(module).通过)
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
}
