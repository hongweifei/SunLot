/// 优化边界情形测试：循环常量收敛、多路跳转、多返回内联与可错调用规则。

fn ensure_valid(m : @ir.Module) -> Unit raise {
  let result = @verify.校验(m)
  if !result.通过 {
    let message = if result.诊断列表.length() > 0 {
      result.诊断列表[0].message
    } else {
      "校验失败"
    }
    fail(message)
  }
}

fn module_from(func : @ir.Function) -> @ir.Module {
  let m = @ir.new_module("边界")
  ignore(m.add_function(func))
  m.with_entry(0)
}

test "常量传播：循环块参数收敛为非恒定值" {
  let b = @ir.new_func_builder("循环常量", "sunlot_循环常量", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(zero, 0L))
  let loop_block = b.add_block("循环")
  let p = b.add_block_param(loop_block, @ir.ty_i32())
  b.emit(@ir.instr_jump(loop_block, [zero]))
  b.set_block(loop_block)
  let c = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c, 1L))
  let next = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, next, p, c))
  b.emit(@ir.instr_jump(loop_block, [next]))
  let m = module_from(b.finish())
  ensure_valid(m)
  let f = m.functions[0]
  let _ = fold_function(f)
  ensure_valid(m)
  let mut found_add = false
  let mut folded_next = false
  for instr in f.blocks[1].instrs {
    match instr.kind {
      @ir.IntBin(..) => {
        let r = instr.result_id()
        if r == next {
          found_add = true
        }
      }
      @ir.ConstInt(..) =>
        if instr.result_id() == next {
          folded_next = true
        }
      _ => ()
    }
  }
  assert_true(found_add)
  assert_true(!folded_next)
}

test "多路跳转：常量判别值、重复目标与不可达块清理" {
  let mk = fn(name : String, symbol : String, value : Int64) -> @ir.Function {
    let b = @ir.new_func_builder(name, symbol, @ir.CInternal)
    b.set_return_type(@ir.ty_i32())
    let s = b.new_value(@ir.ty_i32())
    b.emit(@ir.instr_const_int(s, value))
    let c0 = b.add_block("零")
    let c1 = b.add_block("一")
    let c2 = b.add_block("二")
    b.emit(@ir.instr_switch(s, [
      @ir.switch_case(0, c0, []),
      @ir.switch_case(1, c1, []),
      @ir.switch_case(2, c2, []),
    ]))
    b.set_block(c0)
    let v0 = b.new_value(@ir.ty_i32())
    b.emit(@ir.instr_const_int(v0, 10L))
    b.emit(@ir.instr_return(v0))
    b.set_block(c1)
    let v1 = b.new_value(@ir.ty_i32())
    b.emit(@ir.instr_const_int(v1, 11L))
    b.emit(@ir.instr_return(v1))
    b.set_block(c2)
    let v2 = b.new_value(@ir.ty_i32())
    b.emit(@ir.instr_const_int(v2, 12L))
    b.emit(@ir.instr_return(v2))
    b.finish()
  }
  let m = module_from(mk("多路二", "sunlot_多路二", 1L))
  ensure_valid(m)
  assert_true(eliminate_dead_function(m.functions[0]))
  ensure_valid(m)
  let f = m.functions[0]
  assert_eq(f.blocks.length(), 2)
  match f.blocks[0].instrs[f.blocks[0].instrs.length() - 1].kind {
    @ir.Jump(..) => ()
    _ => fail("常量多路跳转应降为直接跳转。")
  }
  match return_value_of(f, 1) {
    Some(v) => match f.blocks[1].instrs[0].kind {
      @ir.ConstInt(value~, ..) => {
        assert_eq(v, f.blocks[1].instrs[0].result_id())
        assert_eq(value, 11L)
      }
      _ => ()
    }
    None => fail("目标块应保留返回。")
  }

  let b2 = @ir.new_func_builder("重复目标", "sunlot_重复目标", @ir.CInternal)
  b2.set_return_type(@ir.ty_i32())
  let s2 = b2.new_value(@ir.ty_i32())
  b2.emit(@ir.instr_const_int(s2, 0L))
  let t = b2.add_block("目标")
  b2.emit(@ir.instr_switch(s2, [
    @ir.switch_case(0, t, []),
    @ir.switch_case(1, t, []),
  ]))
  b2.set_block(t)
  let r2 = b2.new_value(@ir.ty_i32())
  b2.emit(@ir.instr_const_int(r2, 3L))
  b2.emit(@ir.instr_return(r2))
  let m2 = module_from(b2.finish())
  ensure_valid(m2)
  assert_true(eliminate_dead_function(m2.functions[0]))
  ensure_valid(m2)
  match m2.functions[0].blocks[0].instrs[
    m2.functions[0].blocks[0].instrs.length() - 1
  ].kind {
    @ir.Jump(..) => ()
    _ => fail("全部相同的多路跳转目标应直接跳转。")
  }
}

fn return_value_of(func : @ir.Function, block_index : Int) -> @ir.ValueId? {
  let instrs = func.blocks[block_index].instrs
  if instrs.length() == 0 {
    return None
  }
  match instrs[instrs.length() - 1].kind {
    @ir.Return(value~) => value
    _ => None
  }
}

test "小函数内联：多返回与块参数重映射" {
  let callee_b = @ir.new_func_builder("分支被调", "sunlot_分支被调", @ir.CInternal)
  callee_b.set_return_type(@ir.ty_i32())
  let p = callee_b.add_param("值", @ir.ty_i32())
  let pv = callee_b.new_value(@ir.ty_i32())
  callee_b.emit(@ir.instr_slot_read(pv, p))
  let cond = callee_b.new_value(@ir.TBool)
  callee_b.emit(@ir.instr_const_bool(cond, true))
  let left = callee_b.add_block("左")
  let right = callee_b.add_block("右")
  let merge = callee_b.add_block("合")
  let mp = callee_b.add_block_param(merge, @ir.ty_i32())
  callee_b.emit(@ir.instr_cond_jump(cond, left, [], right, []))
  callee_b.set_block(left)
  callee_b.emit(@ir.instr_jump(merge, [pv]))
  callee_b.set_block(right)
  let rv = callee_b.new_value(@ir.ty_i32())
  callee_b.emit(@ir.instr_const_int(rv, 4L))
  callee_b.emit(@ir.instr_jump(merge, [rv]))
  callee_b.set_block(merge)
  callee_b.emit(@ir.instr_return(mp))
  let m = @ir.new_module("内联分支")
  let callee_index = m.add_function(callee_b.finish())
  let caller_b = @ir.new_func_builder("分支调用", "sunlot_分支调用", @ir.CInternal)
  caller_b.set_return_type(@ir.ty_i32())
  let arg = caller_b.new_value(@ir.ty_i32())
  caller_b.emit(@ir.instr_const_int(arg, 8L))
  let result = caller_b.new_value(@ir.ty_i32())
  caller_b.emit(@ir.instr_call(callee_index, [arg], result))
  caller_b.emit(@ir.instr_return(result))
  let caller_index = m.add_function(caller_b.finish())
  let module = m.with_entry(caller_index)
  ensure_valid(module)
  assert_true(inline_module(module))
  ensure_valid(module)
  let caller = module.functions[caller_index.to_int()]
  let mut jump_count = 0
  for block in caller.blocks {
    for instr in block.instrs {
      match instr.kind {
        @ir.Call(..) => fail("内联后不得保留直接调用。")
        @ir.Jump(..) => jump_count = jump_count + 1
        _ => ()
      }
    }
  }
  assert_true(jump_count >= 3)
  let cont = caller.blocks[caller.blocks.length() - 1]
  assert_eq(cont.params.length(), 1)
  assert_eq(cont.params[0], result)
}

test "小函数内联：可错调用跳过而体内可错调用保留" {
  let m = @ir.new_module("可错内联")
  ignore(m.add_constant(@ir.CText("错误")))
  let target_b = @ir.new_func_builder("可错目标", "sunlot_可错目标", @ir.CInternal)
  target_b.set_return_type(@ir.TErrorResult(@ir.ty_i32(), []))
  let msg = target_b.new_value(@ir.TText)
  target_b.emit(@ir.instr_const_text(msg, 0))
  let payload = target_b.new_value(@ir.ty_i64())
  target_b.emit(@ir.instr_const_int(payload, 0L))
  let error = target_b.new_value(@ir.TError(None))
  target_b.emit(@ir.instr_error_new(error, @ir.TypeId::from_int(1), msg, msg, payload))
  let ok = target_b.new_value(@ir.ty_i32())
  target_b.emit(@ir.instr_const_int(ok, 0L))
  let er = target_b.new_value(@ir.TErrorResult(@ir.ty_i32(), []))
  target_b.emit(@ir.instr_new_error_result(er, ok, error))
  target_b.emit(@ir.instr_return(er))
  let target_index = m.add_function(target_b.finish())

  let direct_b = @ir.new_func_builder("直接可错", "sunlot_直接可错", @ir.CInternal)
  direct_b.set_return_type(@ir.TUnit)
  let direct_res = direct_b.new_value(@ir.TErrorResult(@ir.ty_i32(), []))
  direct_b.emit(@ir.instr_call_fallible(target_index, [], direct_res))
  direct_b.emit(@ir.instr_return_unit())
  let direct_index = m.add_function(direct_b.finish())

  let wrapper_b = @ir.new_func_builder("包装", "sunlot_包装", @ir.CInternal)
  wrapper_b.set_return_type(@ir.TUnit)
  let wrap_res = wrapper_b.new_value(@ir.TErrorResult(@ir.ty_i32(), []))
  wrapper_b.emit(@ir.instr_call_fallible(target_index, [], wrap_res))
  wrapper_b.emit(@ir.instr_return_unit())
  let wrapper_index = m.add_function(wrapper_b.finish())

  let caller_b = @ir.new_func_builder("可错调用者", "sunlot_可错调用者", @ir.CInternal)
  caller_b.set_return_type(@ir.TUnit)
  caller_b.emit(@ir.instr_call(wrapper_index, [], -1))
  caller_b.emit(@ir.instr_return_unit())
  let caller_index = m.add_function(caller_b.finish())
  let module = m.with_entry(caller_index)
  ensure_valid(module)
  assert_true(inline_module(module))
  ensure_valid(module)
  let count_fallible = fn(func : @ir.Function) -> Int {
    let mut count = 0
    for block in func.blocks {
      for instr in block.instrs {
        match instr.kind {
          @ir.CallFallible(..) => count = count + 1
          _ => ()
        }
      }
    }
    count
  }
  assert_eq(count_fallible(module.functions[direct_index.to_int()]), 1)
  assert_eq(count_fallible(module.functions[caller_index.to_int()]), 1)
  assert_eq(count_call_instructions(module.functions[caller_index.to_int()]), 0)
}

test "小函数内联：尾调用与不完整清理路径被跳过" {
  let m = @ir.new_module("跳过规则")
  let tail_target_b = @ir.new_func_builder("尾目标", "sunlot_尾目标", @ir.CInternal)
  tail_target_b.set_return_type(@ir.TUnit)
  tail_target_b.emit(@ir.instr_return_unit())
  let tail_target = m.add_function(tail_target_b.finish())
  let tail_callee_b = @ir.new_func_builder("尾被调", "sunlot_尾被调", @ir.CInternal)
  tail_callee_b.set_return_type(@ir.TUnit)
  tail_callee_b.emit(@ir.instr_tail_call(tail_target, []))
  tail_callee_b.emit(@ir.instr_unreachable())
  let tail_callee = m.add_function(tail_callee_b.finish())
  let tail_caller_b = @ir.new_func_builder("尾调用者", "sunlot_尾调用者", @ir.CInternal)
  tail_caller_b.set_return_type(@ir.TUnit)
  tail_caller_b.emit(@ir.instr_call(tail_callee, [], -1))
  tail_caller_b.emit(@ir.instr_return_unit())
  let tail_caller = m.add_function(tail_caller_b.finish())

  let action_b = @ir.new_func_builder("动作二", "sunlot_动作二", @ir.CInternal)
  action_b.set_return_type(@ir.TUnit)
  action_b.emit(@ir.instr_return_unit())
  let action = m.add_function(action_b.finish())
  let bad_cleanup_b = @ir.new_func_builder("残留清理", "sunlot_残留清理", @ir.CInternal)
  bad_cleanup_b.set_return_type(@ir.TUnit)
  bad_cleanup_b.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  bad_cleanup_b.emit(@ir.instr_return_unit())
  let mut bad_cleanup = bad_cleanup_b.finish()
  bad_cleanup = {
    ..bad_cleanup,
    cleanups: [{ func_index: action, args: [], line: 1, col: 1 }],
  }
  let bad_cleanup_index = m.add_function(bad_cleanup)
  let bad_caller_b = @ir.new_func_builder("残留调用者", "sunlot_残留调用者", @ir.CInternal)
  bad_caller_b.set_return_type(@ir.TUnit)
  bad_caller_b.emit(@ir.instr_call(bad_cleanup_index, [], -1))
  bad_caller_b.emit(@ir.instr_return_unit())
  let bad_caller = m.add_function(bad_caller_b.finish())
  let module = m.with_entry(tail_caller)
  ensure_valid(module)
  assert_true(!inline_module(module))
  ensure_valid(module)
  assert_eq(count_call_instructions(module.functions[tail_caller.to_int()]), 1)
  assert_eq(count_call_instructions(module.functions[bad_caller.to_int()]), 1)
}

test "遍管理：运行库函数不参与模块遍与内联" {
  let m = @ir.new_module("运行库策略")
  let runtime_b = @ir.new_func_builder("运行库函数", "sunlot_运行库函数", @ir.CInternal)
  runtime_b.set_return_type(@ir.ty_i32())
  let rv = runtime_b.new_value(@ir.ty_i32())
  runtime_b.emit(@ir.instr_const_int(rv, 7L))
  let dead = runtime_b.new_value(@ir.ty_i32())
  runtime_b.emit(@ir.instr_int_bin(@ir.IntMul, dead, rv, rv))
  runtime_b.emit(@ir.instr_return(rv))
  let mut runtime_func = runtime_b.finish()
  runtime_func = { ..runtime_func, is_runtime: true }
  let runtime_index = m.add_function(runtime_func)
  let user_b = @ir.new_func_builder("用户函数", "sunlot_用户函数", @ir.CInternal)
  user_b.set_return_type(@ir.ty_i32())
  let uv = user_b.new_value(@ir.ty_i32())
  user_b.emit(@ir.instr_const_int(uv, 8L))
  let user_dead = user_b.new_value(@ir.ty_i32())
  user_b.emit(@ir.instr_int_bin(@ir.IntMul, user_dead, uv, uv))
  user_b.emit(@ir.instr_return(uv))
  let user_index = m.add_function(user_b.finish())
  let module = m.with_entry(user_index)
  ensure_valid(module)
  let config = optimization_config_for_level(2)
  match run_optimization_pipeline(module, config) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  ensure_valid(module)
  let mut runtime_dead_present = false
  for instr in module.functions[runtime_index.to_int()].blocks[0].instrs {
    match instr.kind {
      @ir.IntBin(..) => runtime_dead_present = true
      _ => ()
    }
  }
  assert_true(runtime_dead_present)
  for instr in module.functions[user_index.to_int()].blocks[0].instrs {
    match instr.kind {
      @ir.IntBin(..) => fail("用户函数的死运算应被消除。")
      _ => ()
    }
  }

  let m2 = @ir.new_module("运行库内联")
  let rt_b = @ir.new_func_builder("运行库被调", "sunlot_运行库被调", @ir.CInternal)
  rt_b.set_return_type(@ir.ty_i32())
  let rv2 = rt_b.new_value(@ir.ty_i32())
  rt_b.emit(@ir.instr_const_int(rv2, 1L))
  rt_b.emit(@ir.instr_return(rv2))
  let mut rt_func = rt_b.finish()
  rt_func = { ..rt_func, is_runtime: true }
  let rt_index = m2.add_function(rt_func)
  let caller_b = @ir.new_func_builder("运行库调用者", "sunlot_运行库调用者", @ir.CInternal)
  caller_b.set_return_type(@ir.ty_i32())
  let cr = caller_b.new_value(@ir.ty_i32())
  caller_b.emit(@ir.instr_call(rt_index, [], cr))
  caller_b.emit(@ir.instr_return(cr))
  let caller_index = m2.add_function(caller_b.finish())
  let module2 = m2.with_entry(caller_index)
  ensure_valid(module2)
  assert_true(!inline_module(module2))
  ensure_valid(module2)
  assert_eq(count_call_instructions(module2.functions[caller_index.to_int()]), 1)
}

test "遍管理：内联遍使用缓存的调用图并在效应后失效" {
  let m = @ir.new_module("缓存内联")
  let callee_b = @ir.new_func_builder("缓存被调", "sunlot_缓存被调", @ir.CInternal)
  callee_b.set_return_type(@ir.ty_i32())
  let cv = callee_b.new_value(@ir.ty_i32())
  callee_b.emit(@ir.instr_const_int(cv, 1L))
  callee_b.emit(@ir.instr_return(cv))
  let callee = m.add_function(callee_b.finish())
  let caller_b = @ir.new_func_builder("缓存调用", "sunlot_缓存调用", @ir.CInternal)
  caller_b.set_return_type(@ir.ty_i32())
  let r = caller_b.new_value(@ir.ty_i32())
  caller_b.emit(@ir.instr_call(callee, [], r))
  caller_b.emit(@ir.instr_return(r))
  let caller = m.add_function(caller_b.finish())
  let module = m.with_entry(caller)
  ensure_valid(module)
  let cache = new_analysis_cache(module)
  let _ = cache.call_graph(module)
  let _ = cache.call_graph(module)
  let (hits_before, misses_before) = cache.stats()
  assert_eq(hits_before, 1)
  assert_true(execute_optimization_pass(module, Inlining, cache))
  let (hits_after, misses_after) = cache.stats()
  assert_eq(hits_after, 2)
  assert_eq(misses_after, misses_before)
  cache.invalidate(pass_effects_for(Inlining))
  let _ = cache.call_graph(module)
  let (_, misses_after_invalidate) = cache.stats()
  assert_eq(misses_after_invalidate, misses_before + 1)
  ensure_valid(module)
}
