/// 引用计数、根协议与死槽位优化测试。

fn ref_assert_verified(m : @ir.Module) -> Unit raise {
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

fn ref_module(func : @ir.Function) -> @ir.Module {
  let m = @ir.new_module("引用优化")
  ignore(m.add_function(func))
  m.with_entry(0)
}

fn count_ref_kind(func : @ir.Function, name : String) -> Int {
  let mut count = 0
  for block in func.blocks {
    for instr in block.instrs {
      let matched = match instr.kind {
        RefInc(..) => name == "RefInc"
        RefDec(..) => name == "RefDec"
        RootPush(..) => name == "RootPush"
        RootPop(..) => name == "RootPop"
        _ => false
      }
      if matched {
        count = count + 1
      }
    }
  }
  count
}

fn count_slot_writes(func : @ir.Function) -> Int {
  let mut count = 0
  for block in func.blocks {
    for instr in block.instrs {
      match instr.kind {
        SlotWrite(..) => count = count + 1
        _ => ()
      }
    }
  }
  count
}

test "引用优化：纯计算之间成对引用计数与根操作被删除" {
  let b = @ir.new_func_builder("引用对", "sunlot_引用对", @ir.CInternal)
  b.set_return_type(@ir.TText)
  let text_slot = b.add_param("文本", @ir.TText)
  let v = b.new_value(@ir.TText)
  b.emit(@ir.instr_slot_read(v, text_slot))
  b.emit(@ir.instr_ref_inc(v))
  let c1 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c1, 1L))
  b.emit(@ir.instr_ref_dec(v))
  b.emit(@ir.instr_root_push(v))
  let c2 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c2, 2L))
  b.emit(@ir.instr_root_pop(v))
  b.emit(@ir.instr_return(v))
  let func = b.finish()
  let m = ref_module(func)
  ref_assert_verified(m)
  assert_true(optimize_references_function(m.functions[0]))
  ref_assert_verified(m)
  assert_eq(count_ref_kind(m.functions[0], "RefInc"), 0)
  assert_eq(count_ref_kind(m.functions[0], "RefDec"), 0)
  assert_eq(count_ref_kind(m.functions[0], "RootPush"), 0)
  assert_eq(count_ref_kind(m.functions[0], "RootPop"), 0)
}

test "引用优化：安全点或不同值之间的引用根操作保留" {
  let b = @ir.new_func_builder("保留引用", "sunlot_保留引用", @ir.CInternal)
  b.set_return_type(@ir.TText)
  let slot1 = b.add_param("文本甲", @ir.TText)
  let slot2 = b.add_param("文本乙", @ir.TText)
  let v1 = b.new_value(@ir.TText)
  let v2 = b.new_value(@ir.TText)
  b.emit(@ir.instr_slot_read(v1, slot1))
  b.emit(@ir.instr_slot_read(v2, slot2))
  b.emit(@ir.instr_ref_inc(v1))
  b.emit(@ir.instr_safepoint(@ir.SafepointKind::Check, []))
  b.emit(@ir.instr_ref_dec(v1))
  b.emit(@ir.instr_root_push(v1))
  b.emit(@ir.instr_root_pop(v2))
  b.emit(@ir.instr_return(v1))
  let m = ref_module(b.finish())
  ref_assert_verified(m)
  assert_true(!optimize_references_function(m.functions[0]))
  ref_assert_verified(m)
  assert_eq(count_ref_kind(m.functions[0], "RefInc"), 1)
  assert_eq(count_ref_kind(m.functions[0], "RefDec"), 1)
  assert_eq(count_ref_kind(m.functions[0], "RootPush"), 1)
  assert_eq(count_ref_kind(m.functions[0], "RootPop"), 1)
}

test "引用优化：死存储消除删除被覆盖写入并重编号安全点" {
  let b = @ir.new_func_builder("覆盖槽位", "sunlot_覆盖槽位", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let slot = b.add_slot("局部", @ir.ty_i32(), true, false)
  let first = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(first, 1L))
  b.emit(@ir.instr_slot_write(slot, first))
  let second = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(second, 2L))
  b.emit(@ir.instr_slot_write(slot, second))
  let out = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(out, slot))
  b.emit(@ir.instr_safepoint(@ir.SafepointKind::Call, []))
  b.emit(@ir.instr_return(out))
  let func = b.finish()
  let func_with_sp = {
    ..func,
    safepoints: [{
      block: 0,
      instr_index: 5,
      kind: @ir.SafepointKind::Call,
      live_slots: [],
    }],
  }
  let m = ref_module(func_with_sp)
  ref_assert_verified(m)
  assert_true(eliminate_dead_stores_function(m.functions[0]))
  ref_assert_verified(m)
  assert_eq(count_slot_writes(m.functions[0]), 1)
  assert_eq(m.functions[0].safepoints.length(), 1)
  assert_eq(m.functions[0].safepoints[0].instr_index, 4)
}

test "引用优化：两次写入之间有读取时保留两次写入" {
  let b = @ir.new_func_builder("读取间隔", "sunlot_读取间隔", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let slot = b.add_slot("局部", @ir.ty_i32(), true, false)
  let first = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(first, 1L))
  b.emit(@ir.instr_slot_write(slot, first))
  let middle = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(middle, slot))
  let second = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(second, 2L))
  b.emit(@ir.instr_slot_write(slot, second))
  b.emit(@ir.instr_return(middle))
  let m = ref_module(b.finish())
  ref_assert_verified(m)
  assert_true(!optimize_references_function(m.functions[0]))
  ref_assert_verified(m)
  assert_eq(count_slot_writes(m.functions[0]), 2)
}
