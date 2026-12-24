/// 清理区与退出路径代码生成测试。

fn make_cleanup_module() -> (@ir.Module, @ir.FunctionId) {
  let m = @ir.new_module("清理测试")
  let cb = @ir.new_func_builder("清理动作", "sunlot_清理动作", @ir.CInternal)
  ignore(cb.add_param("参数", @ir.ty_i64()))
  cb.set_return_type(@ir.TUnit)
  cb.emit(@ir.instr_return_unit())
  let cleanup_index = m.add_function(cb.finish())
  // 返回路径。
  let b1 = @ir.new_func_builder("返回路径", "sunlot_返回路径", @ir.CInternal)
  b1.set_return_type(@ir.ty_i32())
  let c1 = b1.new_value(@ir.ty_i64())
  b1.emit(@ir.instr_const_int(c1, 1L))
  b1.func.cleanups.push({ func_index: cleanup_index, args: [c1], line: 1, col: 1 })
  b1.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  let r1 = b1.new_value(@ir.ty_i32())
  b1.emit(@ir.instr_const_int(r1, 0L))
  b1.emit(@ir.instr_return(r1))
  ignore(m.add_function(b1.finish()))
  // 正常弹出路径。
  let b2 = @ir.new_func_builder("弹出路径", "sunlot_弹出路径", @ir.CInternal)
  b2.set_return_type(@ir.ty_i32())
  let c2 = b2.new_value(@ir.ty_i64())
  b2.emit(@ir.instr_const_int(c2, 2L))
  b2.func.cleanups.push({ func_index: cleanup_index, args: [c2], line: 1, col: 1 })
  b2.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  b2.emit(@ir.instr_cleanup_pop())
  let r2 = b2.new_value(@ir.ty_i32())
  b2.emit(@ir.instr_const_int(r2, 0L))
  b2.emit(@ir.instr_return(r2))
  ignore(m.add_function(b2.finish()))
  // 跳出/继续路径：退至指定深度。
  let b3 = @ir.new_func_builder("跳出路径", "sunlot_跳出路径", @ir.CInternal)
  b3.set_return_type(@ir.ty_i32())
  let c3 = b3.new_value(@ir.ty_i64())
  b3.emit(@ir.instr_const_int(c3, 3L))
  b3.func.cleanups.push({ func_index: cleanup_index, args: [c3], line: 1, col: 1 })
  b3.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  b3.emit(@ir.instr_cleanup_exit_to(0))
  let r3 = b3.new_value(@ir.ty_i32())
  b3.emit(@ir.instr_const_int(r3, 0L))
  b3.emit(@ir.instr_return(r3))
  ignore(m.add_function(b3.finish()))
  // 报错路径。
  let b4 = @ir.new_func_builder("报错路径", "sunlot_报错路径", @ir.CInternal)
  b4.set_return_type(@ir.ty_i32())
  let c4 = b4.new_value(@ir.ty_i64())
  b4.emit(@ir.instr_const_int(c4, 4L))
  b4.func.cleanups.push({ func_index: cleanup_index, args: [c4], line: 1, col: 1 })
  b4.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  let ti = m.add_constant(@ir.CText("错"))
  let et = b4.new_value(@ir.TText)
  b4.emit(@ir.instr_const_text(et, ti))
  let ci = b4.new_value(@ir.ty_i32())
  b4.emit(@ir.instr_const_int(ci, 0L))
  let err = b4.new_value(@ir.TError(None))
  b4.emit(@ir.instr_error_new(err, @ir.TypeId::from_int(0), et, et, ci))
  b4.emit(@ir.instr_raise(err))
  ignore(m.add_function(b4.finish()))
  // 返回错误路径。
  let ret_err_ty = @ir.TErrorResult(@ir.ty_i32(), [])
  let b5 = @ir.new_func_builder("返回错误路径", "sunlot_返回错误路径", @ir.CInternal)
  b5.set_return_type(ret_err_ty)
  let c5 = b5.new_value(@ir.ty_i64())
  b5.emit(@ir.instr_const_int(c5, 5L))
  b5.func.cleanups.push({ func_index: cleanup_index, args: [c5], line: 1, col: 1 })
  b5.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  let ti5 = m.add_constant(@ir.CText("错"))
  let et5 = b5.new_value(@ir.TText)
  b5.emit(@ir.instr_const_text(et5, ti5))
  let ci5 = b5.new_value(@ir.ty_i32())
  b5.emit(@ir.instr_const_int(ci5, 0L))
  let err5 = b5.new_value(@ir.TError(None))
  b5.emit(@ir.instr_error_new(err5, @ir.TypeId::from_int(0), et5, et5, ci5))
  let res5 = b5.new_value(ret_err_ty)
  b5.emit(@ir.instr_new_error_result(res5, ci5, err5))
  b5.emit(@ir.instr_return_error(res5))
  ignore(m.add_function(b5.finish()))
  // 可能失败调用传播路径：分支错误错误边执行清理。
  let b6 = @ir.new_func_builder("分支错误路径", "sunlot_分支错误路径", @ir.CInternal)
  b6.set_return_type(@ir.ty_i32())
  let c6 = b6.new_value(@ir.ty_i64())
  b6.emit(@ir.instr_const_int(c6, 6L))
  b6.func.cleanups.push({ func_index: cleanup_index, args: [c6], line: 1, col: 1 })
  b6.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  let ci6 = b6.new_value(@ir.ty_i32())
  b6.emit(@ir.instr_const_int(ci6, 0L))
  let zi6 = b6.new_value(@ir.ty_i64())
  b6.emit(@ir.instr_const_int(zi6, 0L))
  let zp6 = b6.new_value(@ir.TRawPtr)
  b6.emit(@ir.instr_convert(@ir.IntToPtr, zp6, zi6))
  let ze6 = b6.new_value(@ir.TError(None))
  b6.emit(@ir.instr_convert(@ir.PtrToRef, ze6, zp6))
  let er = b6.new_value(@ir.TErrorResult(@ir.ty_i32(), []))
  b6.emit(@ir.instr_new_error_result(er, ci6, ze6))
  let ok = b6.add_block("正常")
  let bad = b6.add_block("错误")
  b6.emit(@ir.instr_branch_error(er, ok, bad))
  b6.set_block(ok)
  let okr = b6.new_value(@ir.ty_i32())
  b6.emit(@ir.instr_const_int(okr, 0L))
  b6.emit(@ir.instr_return(okr))
  b6.set_block(bad)
  let badr = b6.new_value(@ir.ty_i32())
  b6.emit(@ir.instr_const_int(badr, 0L))
  b6.emit(@ir.instr_return(badr))
  ignore(m.add_function(b6.finish()))
  add_stub(m, "运行库_错误新建")
  add_stub(m, "运行库_分配对象")
  (m, cleanup_index)
}

test "清理区：六类退出路径均生成清理调用" {
  let (m, cleanup_index) = make_cleanup_module()
  let module = m.with_entry(1)
  assert_true(@verify.validate_module(module).通过)
  let compiled = compile_module(module)
  assert_true(compiled.code.length() > 0)
  let mut cleanup_calls = 0
  for fixup in compiled.fixups {
    match fixup.target {
      @backend.FFunc(index) => if index == cleanup_index.to_int() {
        cleanup_calls = cleanup_calls + 1
      }
      _ => ()
    }
  }
  // 返回、弹出、退至、报错、返回错误、分支错误错误边各一次。
  assert_true(cleanup_calls >= 6)
}

test "根帧：序言压入r15并尾声恢复" {
  let m = @ir.new_module("根帧测试")
  let b = @ir.new_func_builder("根帧函数", "sunlot_根帧函数", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let c = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c, 0L))
  b.emit(@ir.instr_return(c))
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  assert_true(@verify.validate_module(module).通过)
  let compiled = compile_module(module)
  assert_true(compiled.functions[0].root_frame_offset < 0)
  let code = compiled.code
  let mut found_prologue = false
  let mut found_epilogue = false
  for i in 0..<(code.length() - 2) {
    if code[i].to_int() == 0x4C && code[i + 1].to_int() == 0x8D && code[i + 2].to_int() == 0xBD {
      found_prologue = true
    }
    if code[i].to_int() == 0x4C && code[i + 1].to_int() == 0x8B && code[i + 2].to_int() == 0xBD {
      found_epilogue = true
    }
  }
  assert_true(found_prologue)
  assert_true(found_epilogue)
}
