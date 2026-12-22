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
