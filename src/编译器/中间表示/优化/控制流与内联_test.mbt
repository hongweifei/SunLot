/// 控制流化简、小函数内联与遍管理器单元测试。

fn assert_module_ok(m : @ir.Module) -> Unit raise {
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

fn module_of(func : @ir.Function) -> @ir.Module {
  let m = @ir.new_module("控制流遍")
  ignore(m.add_function(func))
  m.with_entry(0)
}

test "控制流化简：跳转穿透、块参数消除与规范顺序" {
  let b = @ir.new_func_builder("穿透", "sunlot_穿透", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let v = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(v, 5L))
  let fwd = b.add_block("转发")
  let target = b.add_block("目标")
  let p_fwd = b.add_block_param(fwd, @ir.ty_i32())
  let p_target = b.add_block_param(target, @ir.ty_i32())
  b.emit(@ir.instr_jump(fwd, [v]))
  b.set_block(fwd)
  b.emit(@ir.instr_jump(target, [p_fwd]))
  b.set_block(target)
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, p_target, p_target))
  b.emit(@ir.instr_return(sum))
  let m = module_of(b.finish())
  assert_module_ok(m)
  let f = m.functions[0]
  assert_true(simplify_cfg_function(f))
  assert_module_ok(m)
  assert_eq(f.blocks.length(), 2)
  assert_eq(f.blocks[1].params.length(), 0)
  match f.blocks[0].instrs[f.blocks[0].instrs.length() - 1].kind {
    @ir.Jump(target~) => {
      assert_eq(target.block, 1)
      assert_eq(target.args.length(), 0)
    }
    _ => fail("入口块应直接跳转到目标块。")
  }
  match f.blocks[1].instrs[0].kind {
    @ir.IntBin(lhs~, rhs~, ..) => {
      assert_eq(lhs, v)
      assert_eq(rhs, v)
    }
    _ => fail("相同块实参应传播到目标块。")
  }

  let b2 = @ir.new_func_builder("顺序", "sunlot_顺序", @ir.CInternal)
  b2.set_return_type(@ir.ty_i32())
  let b_one = b2.add_block("一")
  let b_two = b2.add_block("二")
  let b_dead = b2.add_block("死")
  b2.emit(@ir.instr_jump(b_two, []))
  b2.set_block(b_one)
  let c1 = b2.new_value(@ir.ty_i32())
  b2.emit(@ir.instr_const_int(c1, 1L))
  b2.emit(@ir.instr_return(c1))
  b2.set_block(b_two)
  b2.emit(@ir.instr_safepoint(@ir.SafepointKind::Call, []))
  b2.emit(@ir.instr_jump(b_one, []))
  b2.set_block(b_dead)
  let c2 = b2.new_value(@ir.ty_i32())
  b2.emit(@ir.instr_const_int(c2, 2L))
  b2.emit(@ir.instr_return(c2))
  let mut f2 = b2.finish()
  f2 = {
    ..f2,
    safepoints: [{
      block: 2,
      instr_index: 0,
      kind: @ir.SafepointKind::Call,
      live_slots: [],
    }],
  }
  let m2 = module_of(f2)
  assert_module_ok(m2)
  assert_true(simplify_cfg_function(m2.functions[0]))
  assert_module_ok(m2)
  let ff = m2.functions[0]
  assert_eq(ff.blocks.length(), 3)
  // 规范化顺序：入口、原二块、原一块；安全点块编号同步为 1。
  assert_eq(ff.blocks[0].id, 0)
  assert_eq(ff.blocks[1].label, "二")
  assert_eq(ff.blocks[2].label, "一")
  match ff.blocks[0].instrs[ff.blocks[0].instrs.length() - 1].kind {
    @ir.Jump(target~) => assert_eq(target.block, 1)
    _ => fail("入口应跳转到规范编号后的二块。")
  }
  assert_eq(ff.safepoints.length(), 1)
  assert_eq(ff.safepoints[0].block, 1)

  let b3 = @ir.new_func_builder("未用参数", "sunlot_未用参数", @ir.CInternal)
  b3.set_return_type(@ir.ty_i32())
  let v3 = b3.new_value(@ir.ty_i32())
  b3.emit(@ir.instr_const_int(v3, 3L))
  let t3 = b3.add_block("目标")
  let unused = b3.add_block_param(t3, @ir.ty_i32())
  let _ = unused
  b3.emit(@ir.instr_jump(t3, [v3]))
  b3.set_block(t3)
  let r3 = b3.new_value(@ir.ty_i32())
  b3.emit(@ir.instr_const_int(r3, 0L))
  b3.emit(@ir.instr_return(r3))
  let m3 = module_of(b3.finish())
  assert_module_ok(m3)
  let _ = simplify_cfg_function(m3.functions[0])
  assert_module_ok(m3)
  assert_eq(m3.functions[0].blocks[1].params.length(), 0)
  match m3.functions[0].blocks[0].instrs[m3.functions[0].blocks[0].instrs.length() - 1].kind {
    @ir.Jump(target~) => assert_eq(target.args.length(), 0)
    _ => fail("移除块参数后目标块实参应同步移除。")
  }
}

test "小函数内联：基本内联、源位置与结果继续块" {
  let callee_b = @ir.new_func_builder("增量", "sunlot_增量", @ir.CInternal)
  callee_b.set_return_type(@ir.ty_i32())
  let p = callee_b.add_param("值", @ir.ty_i32())
  let pv = callee_b.new_value(@ir.ty_i32())
  callee_b.emit(@ir.instr_slot_read(pv, p))
  let one = callee_b.new_value(@ir.ty_i32())
  callee_b.emit({
    ..@ir.instr_const_int(one, 1L),
    pos: { line: 3, col: 4 },
  })
  let sum = callee_b.new_value(@ir.ty_i32())
  callee_b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, pv, one))
  callee_b.emit(@ir.instr_return(sum))
  let m = @ir.new_module("内联基本")
  let callee_index = m.add_function(callee_b.finish())
  let caller_b = @ir.new_func_builder("调用者", "sunlot_调用者", @ir.CInternal)
  caller_b.set_return_type(@ir.ty_i32())
  let arg = caller_b.new_value(@ir.ty_i32())
  caller_b.emit(@ir.instr_const_int(arg, 5L))
  let result = caller_b.new_value(@ir.ty_i32())
  caller_b.emit({
    ..@ir.instr_call(callee_index, [arg], result),
    pos: { line: 9, col: 2 },
  })
  caller_b.emit(@ir.instr_return(result))
  let caller_index = m.add_function(caller_b.finish())
  let module = m.with_entry(caller_index)
  assert_module_ok(module)
  assert_true(inline_module(module))
  assert_module_ok(module)
  let caller = module.functions[caller_index.to_int()]
  assert_true(caller.blocks.length() == 3)
  match caller.blocks[0].instrs[caller.blocks[0].instrs.length() - 1].kind {
    @ir.Jump(target~) => {
      assert_eq(target.block, 1)
      assert_eq(target.args.length(), 0)
    }
    _ => fail("调用块前缀应以跳转进入内联入口块结束。")
  }
  assert_eq(caller.blocks[0].instrs[caller.blocks[0].instrs.length() - 1].pos.line, 9)
  let mut found_callee_pos = false
  for block in caller.blocks {
    for instr in block.instrs {
      if instr.pos.line == 3 && instr.pos.col == 4 {
        found_callee_pos = true
      }
      match instr.kind {
        @ir.Call(..) => fail("内联后调用指令应被移除。")
        _ => ()
      }
    }
  }
  assert_true(found_callee_pos)
  let cont = caller.blocks[caller.blocks.length() - 1]
  assert_eq(cont.params.length(), 1)
  assert_eq(cont.params[0], result)
}

fn count_call_instructions(func : @ir.Function) -> Int {
  let mut count = 0
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        @ir.Call(..) => count = count + 1
        _ => ()
      }
    }
  }
  count
}

test "小函数内联：内联提示、体积限制、递归与外部规则" {
  let m = @ir.new_module("内联规则")
  let small_b = @ir.new_func_builder("小函数", "sunlot_小函数", @ir.CInternal)
  small_b.set_return_type(@ir.ty_i32())
  let sv = small_b.new_value(@ir.ty_i32())
  small_b.emit(@ir.instr_const_int(sv, 7L))
  small_b.emit(@ir.instr_return(sv))
  let small_index = m.add_function(small_b.finish())

  let make_large = fn(name : String, symbol : String) -> @ir.Function {
    let b = @ir.new_func_builder(name, symbol, @ir.CInternal)
    b.set_return_type(@ir.ty_i32())
    for i in 0..<26 {
      let v = b.new_value(@ir.ty_i32())
      b.emit(@ir.instr_const_int(v, i.to_int64()))
    }
    let r = b.new_value(@ir.ty_i32())
    b.emit(@ir.instr_const_int(r, 1L))
    b.emit(@ir.instr_return(r))
    b.finish()
  }
  let large_index = m.add_function(make_large("大函数", "sunlot_大函数"))
  let mut hint_func = make_large("提示大函数", "sunlot_提示大函数")
  hint_func = { ..hint_func, inline_hint: true }
  let hint_index = m.add_function(hint_func)

  let recursive_index = m.functions.length()
  let rec_b = @ir.new_func_builder("递归", "sunlot_递归", @ir.CInternal)
  rec_b.set_return_type(@ir.TUnit)
  rec_b.emit(@ir.instr_call(recursive_index, [], -1))
  rec_b.emit(@ir.instr_return_unit())
  ignore(m.add_function(rec_b.finish()))

  let ext_b = @ir.new_func_builder("外部", "sunlot_外部", @ir.CInternal)
  ext_b.set_return_type(@ir.ty_i32())
  let ev = ext_b.new_value(@ir.ty_i32())
  ext_b.emit(@ir.instr_const_int(ev, 1L))
  ext_b.emit(@ir.instr_return(ev))
  let mut ext_func = ext_b.finish()
  ext_func = { ..ext_func, is_external: true }
  let ext_index = m.add_function(ext_func)

  let plat_b = @ir.new_func_builder("平台", "sunlot_平台", @ir.CInternal)
  plat_b.set_return_type(@ir.ty_i32())
  let pv = plat_b.new_value(@ir.ty_i32())
  plat_b.emit(@ir.instr_const_int(pv, 2L))
  plat_b.emit(@ir.instr_return(pv))
  let mut plat_func = plat_b.finish()
  plat_func = { ..plat_func, is_platform: true }
  let plat_index = m.add_function(plat_func)

  let addr_b = @ir.new_func_builder("取地址", "sunlot_取地址", @ir.CInternal)
  addr_b.set_return_type(@ir.TUnit)
  let slot = addr_b.add_slot("局部", @ir.ty_i32(), true, false)
  let iv = addr_b.new_value(@ir.ty_i32())
  addr_b.emit(@ir.instr_const_int(iv, 1L))
  addr_b.emit(@ir.instr_slot_write(slot, iv))
  let addr = addr_b.new_value(@ir.TRawPtr)
  addr_b.emit(@ir.instr_slot_addr(addr, slot))
  addr_b.emit(@ir.instr_return_unit())
  let addr_index = m.add_function(addr_b.finish())

  let caller_small_b = @ir.new_func_builder("调小", "sunlot_调小", @ir.CInternal)
  caller_small_b.set_return_type(@ir.ty_i32())
  let rs = caller_small_b.new_value(@ir.ty_i32())
  caller_small_b.emit(@ir.instr_call(small_index, [], rs))
  caller_small_b.emit(@ir.instr_return(rs))
  let caller_small = m.add_function(caller_small_b.finish())

  let caller_large_b = @ir.new_func_builder("调大", "sunlot_调大", @ir.CInternal)
  caller_large_b.set_return_type(@ir.ty_i32())
  let rl = caller_large_b.new_value(@ir.ty_i32())
  caller_large_b.emit(@ir.instr_call(large_index, [], rl))
  caller_large_b.emit(@ir.instr_return(rl))
  let caller_large = m.add_function(caller_large_b.finish())

  let caller_hint_b = @ir.new_func_builder("调提示", "sunlot_调提示", @ir.CInternal)
  caller_hint_b.set_return_type(@ir.ty_i32())
  let rh = caller_hint_b.new_value(@ir.ty_i32())
  caller_hint_b.emit(@ir.instr_call(hint_index, [], rh))
  caller_hint_b.emit(@ir.instr_return(rh))
  let caller_hint = m.add_function(caller_hint_b.finish())

  let caller_rec_b = @ir.new_func_builder("调递归", "sunlot_调递归", @ir.CInternal)
  caller_rec_b.set_return_type(@ir.TUnit)
  caller_rec_b.emit(@ir.instr_call(recursive_index, [], -1))
  caller_rec_b.emit(@ir.instr_return_unit())
  let caller_rec = m.add_function(caller_rec_b.finish())

  let caller_ext_b = @ir.new_func_builder("调外部", "sunlot_调外部", @ir.CInternal)
  caller_ext_b.set_return_type(@ir.ty_i32())
  let re = caller_ext_b.new_value(@ir.ty_i32())
  caller_ext_b.emit(@ir.instr_call(ext_index, [], re))
  caller_ext_b.emit(@ir.instr_return(re))
  let caller_ext = m.add_function(caller_ext_b.finish())

  let caller_plat_b = @ir.new_func_builder("调平台", "sunlot_调平台", @ir.CInternal)
  caller_plat_b.set_return_type(@ir.ty_i32())
  let rp = caller_plat_b.new_value(@ir.ty_i32())
  caller_plat_b.emit(@ir.instr_call(plat_index, [], rp))
  caller_plat_b.emit(@ir.instr_return(rp))
  let caller_plat = m.add_function(caller_plat_b.finish())

  let caller_addr_b = @ir.new_func_builder("调取地址", "sunlot_调取地址", @ir.CInternal)
  caller_addr_b.set_return_type(@ir.TUnit)
  caller_addr_b.emit(@ir.instr_call(addr_index, [], -1))
  caller_addr_b.emit(@ir.instr_return_unit())
  let caller_addr = m.add_function(caller_addr_b.finish())

  let module = m.with_entry(caller_small)
  assert_module_ok(module)
  assert_true(inline_module(module))
  assert_module_ok(module)
  assert_eq(count_call_instructions(module.functions[caller_small.to_int()]), 0)
  assert_eq(count_call_instructions(module.functions[caller_large.to_int()]), 1)
  assert_eq(count_call_instructions(module.functions[caller_hint.to_int()]), 0)
  assert_eq(count_call_instructions(module.functions[caller_rec.to_int()]), 1)
  assert_eq(count_call_instructions(module.functions[caller_ext.to_int()]), 1)
  assert_eq(count_call_instructions(module.functions[caller_plat.to_int()]), 1)
  assert_eq(count_call_instructions(module.functions[caller_addr.to_int()]), 0)
}

test "小函数内联：保留清理、根、引用计数与安全点" {
  let m = @ir.new_module("内联效应")
  let action_b = @ir.new_func_builder("清理动作", "sunlot_清理动作", @ir.CInternal)
  action_b.set_return_type(@ir.TUnit)
  action_b.emit(@ir.instr_return_unit())
  let action_index = m.add_function(action_b.finish())

  let callee_b = @ir.new_func_builder("保留效应", "sunlot_保留效应", @ir.CInternal)
  callee_b.set_return_type(@ir.TText)
  let pslot = callee_b.add_param("文本", @ir.TText)
  let tv = callee_b.new_value(@ir.TText)
  callee_b.emit(@ir.instr_slot_read(tv, pslot))
  callee_b.emit(@ir.instr_ref_inc(tv))
  callee_b.emit({
    ..@ir.instr_ref_dec(tv),
    pos: { line: 5, col: 6 },
  })
  callee_b.emit(@ir.instr_root_push(tv))
  callee_b.emit(@ir.instr_root_pop(tv))
  callee_b.emit(@ir.instr_safepoint(@ir.SafepointKind::Call, [pslot]))
  callee_b.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  callee_b.emit(@ir.instr_cleanup_pop())
  callee_b.emit(@ir.instr_return(tv))
  let mut callee = callee_b.finish()
  callee = {
    ..callee,
    cleanups: [{ func_index: action_index, args: [], line: 7, col: 8 }],
    safepoints: [{
      block: 0,
      instr_index: 5,
      kind: @ir.SafepointKind::Call,
      live_slots: [pslot],
    }],
  }
  let callee_index = m.add_function(callee)

  let caller_b = @ir.new_func_builder("效应调用者", "sunlot_效应调用者", @ir.CInternal)
  caller_b.set_return_type(@ir.TText)
  let cslot = caller_b.add_param("入参", @ir.TText)
  let cv = caller_b.new_value(@ir.TText)
  caller_b.emit(@ir.instr_slot_read(cv, cslot))
  let result = caller_b.new_value(@ir.TText)
  caller_b.emit(@ir.instr_call(callee_index, [cv], result))
  caller_b.emit(@ir.instr_return(result))
  let caller_index = m.add_function(caller_b.finish())
  let module = m.with_entry(caller_index)
  assert_module_ok(module)
  assert_true(inline_module(module))
  assert_module_ok(module)
  let caller = module.functions[caller_index.to_int()]
  assert_true(caller.cleanups.length() == 1)
  assert_eq(caller.cleanups[0].func_index, action_index)
  let mut has_ref_inc = false
  let mut has_ref_dec = false
  let mut has_root_push = false
  let mut has_root_pop = false
  let mut has_cleanup_push = false
  let mut has_cleanup_pop = false
  let mut has_safepoint = false
  let mut preserved_pos = false
  for block in caller.blocks {
    for instr in block.instrs {
      if instr.pos.line == 5 && instr.pos.col == 6 {
        preserved_pos = true
      }
      match instr.kind {
        @ir.RefInc(..) => has_ref_inc = true
        @ir.RefDec(..) => has_ref_dec = true
        @ir.RootPush(..) => has_root_push = true
        @ir.RootPop(..) => has_root_pop = true
        @ir.CleanupPush(..) => has_cleanup_push = true
        @ir.CleanupPop => has_cleanup_pop = true
        @ir.Safepoint(live_slots~, ..) => {
          has_safepoint = true
          for slot in live_slots {
            assert_true(slot >= 0 && slot < caller.slots.length())
            assert_true(caller.slots[slot.to_int()].root)
          }
        }
        @ir.Call(..) => fail("内联后调用应被移除。")
        _ => ()
      }
    }
  }
  assert_true(has_ref_inc && has_ref_dec)
  assert_true(has_root_push && has_root_pop)
  assert_true(has_cleanup_push && has_cleanup_pop)
  assert_true(has_safepoint)
  assert_true(preserved_pos)
  assert_eq(caller.safepoints.length(), 1)
  assert_eq(caller.safepoints[0].block, 1)
  assert_eq(caller.safepoints[0].instr_index, 6)
  assert_eq(caller.safepoints[0].live_slots.length(), 1)
  let mapped_slot = caller.safepoints[0].live_slots[0]
  assert_true(mapped_slot >= 0 && mapped_slot < caller.slots.length())
  assert_true(caller.slots[mapped_slot.to_int()].root)
}

test "小函数内联：清理退出深度按调用者清理栈调整" {
  let m = @ir.new_module("内联清理深度")
  let action_b = @ir.new_func_builder("动作", "sunlot_动作", @ir.CInternal)
  action_b.set_return_type(@ir.TUnit)
  action_b.emit(@ir.instr_return_unit())
  let action_index = m.add_function(action_b.finish())

  let callee_b = @ir.new_func_builder("清理被调", "sunlot_清理被调", @ir.CInternal)
  callee_b.set_return_type(@ir.TUnit)
  callee_b.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  callee_b.emit(@ir.instr_cleanup_exit_to(0))
  callee_b.emit(@ir.instr_return_unit())
  let mut callee = callee_b.finish()
  callee = {
    ..callee,
    cleanups: [{ func_index: action_index, args: [], line: 1, col: 1 }],
  }
  let callee_index = m.add_function(callee)

  let caller_b = @ir.new_func_builder("清理调用者", "sunlot_清理调用者", @ir.CInternal)
  caller_b.set_return_type(@ir.TUnit)
  caller_b.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  caller_b.emit(@ir.instr_call(callee_index, [], -1))
  caller_b.emit(@ir.instr_cleanup_pop())
  caller_b.emit(@ir.instr_return_unit())
  let mut caller = caller_b.finish()
  caller = {
    ..caller,
    cleanups: [{ func_index: action_index, args: [], line: 1, col: 1 }],
  }
  let caller_index = m.add_function(caller)
  let module = m.with_entry(caller_index)
  assert_module_ok(module)
  assert_true(inline_module(module))
  assert_module_ok(module)
  let caller_func = module.functions[caller_index.to_int()]
  let mut found_exit = false
  for block in caller_func.blocks {
    for instr in block.instrs {
      match instr.kind {
        @ir.CleanupExitTo(depth~) => {
          found_exit = true
          // 被调者自身深度 0 加上调用点调用者清理深度 1。
          assert_eq(depth, 1)
        }
        _ => ()
      }
    }
  }
  assert_true(found_exit)
}

test "遍管理：固定点收敛、迭代上界、追踪确定性与校验门禁" {
  let make_module = fn() -> @ir.Module {
    let m = @ir.new_module("固定点")
    let callee_b = @ir.new_func_builder("返回一", "sunlot_返回一", @ir.CInternal)
    callee_b.set_return_type(@ir.ty_i32())
    let cv = callee_b.new_value(@ir.ty_i32())
    callee_b.emit(@ir.instr_const_int(cv, 1L))
    callee_b.emit(@ir.instr_return(cv))
    let callee_index = m.add_function(callee_b.finish())
    let caller_b = @ir.new_func_builder("入口", "sunlot_入口", @ir.CInternal)
    caller_b.set_return_type(@ir.ty_i32())
    let r = caller_b.new_value(@ir.ty_i32())
    caller_b.emit(@ir.instr_call(callee_index, [], r))
    caller_b.emit(@ir.instr_return(r))
    let caller_index = m.add_function(caller_b.finish())
    m.with_entry(caller_index)
  }
  let mut bounded = optimization_config_for_level(2)
  bounded = { ..bounded, max_iterations: 1 }
  let m1 = make_module()
  let r1 = match run_optimization_pipeline(m1, bounded) {
    Ok(value) => value
    Err(message) => {
      fail(message)
      abort("不可达")
    }
  }
  assert_true(r1.changed)
  assert_true(!r1.converged)
  assert_eq(r1.rounds, 1)
  assert_module_ok(m1)

  let full = optimization_config_for_level(2)
  let m2 = make_module()
  let r2 = match run_optimization_pipeline(m2, full) {
    Ok(value) => value
    Err(message) => {
      fail(message)
      abort("不可达")
    }
  }
  assert_true(r2.changed)
  assert_true(r2.converged)
  assert_true(r2.rounds >= 2)
  assert_module_ok(m2)
  let trace2 = r2.trace.join("\n")
  let m3 = make_module()
  let r3 = match run_optimization_pipeline(m3, full) {
    Ok(value) => value
    Err(message) => {
      fail(message)
      abort("不可达")
    }
  }
  assert_eq(r3.trace.join("\n"), trace2)
  assert_eq(@ir.dump_module(m3), @ir.dump_module(m2))
  let dump_once = @ir.dump_module(m2)
  let r4 = match run_optimization_pipeline(m2, full) {
    Ok(value) => value
    Err(message) => {
      fail(message)
      abort("不可达")
    }
  }
  assert_true(!r4.changed)
  assert_eq(@ir.dump_module(m2), dump_once)

  let per_pass = { ..full, verify_each_pass: true }
  let m4 = make_module()
  match run_optimization_pipeline(m4, per_pass) {
    Ok(report) => assert_true(report.verification_passed)
    Err(message) => fail(message)
  }
  assert_module_ok(m4)

  let level0 = optimization_config_for_level(0)
  let m5 = make_module()
  let r5 = match run_optimization_pipeline(m5, level0) {
    Ok(value) => value
    Err(message) => {
      fail(message)
      abort("不可达")
    }
  }
  assert_eq(r5.rounds, 0)
  assert_true(!r5.changed)
  assert_eq(r5.passes.length(), 0)

  let bad_b = @ir.new_func_builder("坏模块", "sunlot_坏模块", @ir.CInternal)
  bad_b.set_return_type(@ir.ty_i32())
  let bad = module_of(bad_b.finish())
  match run_optimization_pipeline(bad, full) {
    Ok(_) => fail("缺少终止指令的模块应被校验门禁拒绝。")
    Err(message) => assert_true(message.contains("基本块"))
  }
}
