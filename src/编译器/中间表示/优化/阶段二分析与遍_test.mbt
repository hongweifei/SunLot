/// 第二阶段全局分析、GVN、LICM、槽位提升与死存储优化测试。

fn phase2_assert_valid(m : @ir.Module) -> Unit raise {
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

fn phase2_module(func : @ir.Function) -> @ir.Module {
  let m = @ir.new_module("阶段二")
  ignore(m.add_function(func))
  m.with_entry(0)
}

fn phase2_count_kind(func : @ir.Function, kind_name : String) -> Int {
  let mut count = 0
  for block in func.blocks {
    for instr in block.instrs {
      if @ir.kind_name(instr.kind) == kind_name {
        count = count + 1
      }
    }
  }
  count
}

fn phase2_find_block(func : @ir.Function, label : String) -> Int {
  for i, block in func.blocks {
    if block.label == label {
      return i
    }
  }
  -1
}

test "循环分析：自然循环、前导、出口与嵌套深度" {
  let b = @ir.new_func_builder("循环图", "sunlot_循环图", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let flag_slot = b.add_param("标志", @ir.TBool)
  let zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(zero, 0L))
  let header = b.add_block("头")
  let body = b.add_block("体")
  let exit = b.add_block("出")
  b.emit(@ir.instr_jump(header, []))
  b.set_block(header)
  let flag = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag, flag_slot))
  b.emit(@ir.instr_cond_jump(flag, body, [], exit, []))
  b.set_block(body)
  b.emit(@ir.instr_jump(header, []))
  b.set_block(exit)
  b.emit(@ir.instr_return(zero))
  let f = b.finish()
  let m = phase2_module(f)
  phase2_assert_valid(m)
  let info = compute_loop_info(f)
  assert_true(!info.irreducible)
  assert_eq(info.loops.length(), 1)
  assert_eq(info.loops[0].header, header.to_int())
  assert_eq(info.loops[0].blocks, [header.to_int(), body.to_int()])
  assert_eq(info.loops[0].exits, [exit.to_int()])
  assert_eq(info.loops[0].preheader, 0)
  assert_eq(info.loops[0].depth, 1)
  assert_eq(info.loop_depth[header.to_int()], 1)
  assert_eq(info.loop_depth[body.to_int()], 1)
  assert_eq(info.loop_depth[exit.to_int()], 0)
}

test "循环分析：嵌套循环深度与不可约控制流保守标记" {
  let b = @ir.new_func_builder("嵌套循环", "sunlot_嵌套循环", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let flag_slot = b.add_param("标志", @ir.TBool)
  let zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(zero, 0L))
  let outer = b.add_block("外头")
  let inner = b.add_block("内头")
  let inner_body = b.add_block("内体")
  let outer_body = b.add_block("外体")
  let exit = b.add_block("出")
  b.emit(@ir.instr_jump(outer, []))
  b.set_block(outer)
  let flag1 = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag1, flag_slot))
  b.emit(@ir.instr_cond_jump(flag1, inner, [], exit, []))
  b.set_block(inner)
  let flag2 = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag2, flag_slot))
  b.emit(@ir.instr_cond_jump(flag2, inner_body, [], outer_body, []))
  b.set_block(inner_body)
  b.emit(@ir.instr_jump(inner, []))
  b.set_block(outer_body)
  b.emit(@ir.instr_jump(outer, []))
  b.set_block(exit)
  b.emit(@ir.instr_return(zero))
  let f = b.finish()
  let info = compute_loop_info(f)
  assert_true(!info.irreducible)
  assert_eq(info.loops.length(), 2)
  let mut outer_depth = 0
  let mut inner_depth = 0
  for item in info.loops {
    if item.header == outer.to_int() {
      outer_depth = item.depth
    } else if item.header == inner.to_int() {
      inner_depth = item.depth
    }
  }
  assert_eq(outer_depth, 1)
  assert_eq(inner_depth, 2)
  assert_eq(info.loop_depth[inner_body.to_int()], 2)

  let ib = @ir.new_func_builder("不可约", "sunlot_不可约", @ir.CInternal)
  ib.set_return_type(@ir.ty_i32())
  let cond_slot = ib.add_param("条件", @ir.TBool)
  let zero2 = ib.new_value(@ir.ty_i32())
  ib.emit(@ir.instr_const_int(zero2, 0L))
  let a = ib.add_block("甲")
  let c = ib.add_block("乙")
  let ex = ib.add_block("出")
  let cond0 = ib.new_value(@ir.TBool)
  ib.emit(@ir.instr_slot_read(cond0, cond_slot))
  ib.emit(@ir.instr_cond_jump(cond0, a, [], c, []))
  ib.set_block(a)
  ib.emit(@ir.instr_jump(c, []))
  ib.set_block(c)
  let cond1 = ib.new_value(@ir.TBool)
  ib.emit(@ir.instr_slot_read(cond1, cond_slot))
  ib.emit(@ir.instr_cond_jump(cond1, a, [], ex, []))
  ib.set_block(ex)
  ib.emit(@ir.instr_return(zero2))
  let inf = compute_loop_info(ib.finish())
  assert_true(inf.irreducible)
}

test "别名与效果：地址逃逸、分配逃逸与过程间单调摘要" {
  let b = @ir.new_func_builder("本地分配", "sunlot_本地分配", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let local = b.add_slot("槽", @ir.ty_i32(), true, false)
  let val = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(val, 1L))
  b.emit(@ir.instr_slot_write(local, val))
  let read = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(read, local))
  let addr = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_slot_addr(addr, local))
  b.emit(@ir.instr_return(read))
  let f = b.finish()
  let alias = compute_alias_escape(f)
  assert_true(alias.slot_address_taken[local.to_int()])
  assert_true(alias.slot_value_escapes[local.to_int()])
  assert_true(!alias.has_unknown_memory_access)

  let m = @ir.new_module("效果模块")
  let pure_b = @ir.new_func_builder("纯", "sunlot_纯", @ir.CInternal)
  pure_b.set_return_type(@ir.ty_i32())
  let pv = pure_b.new_value(@ir.ty_i32())
  pure_b.emit(@ir.instr_const_int(pv, 1L))
  pure_b.emit(@ir.instr_return(pv))
  let pure_index = m.add_function(pure_b.finish())

  let write_b = @ir.new_func_builder("写", "sunlot_写", @ir.CInternal)
  write_b.set_return_type(@ir.ty_i32())
  let addr_p = write_b.add_param("地址", @ir.TRawPtr)
  let a = write_b.new_value(@ir.TRawPtr)
  write_b.emit(@ir.instr_slot_read(a, addr_p))
  let wv = write_b.new_value(@ir.ty_i32())
  write_b.emit(@ir.instr_const_int(wv, 2L))
  write_b.emit(@ir.instr_mem_store(a, wv, @ir.W32))
  write_b.emit(@ir.instr_return(wv))
  let write_index = m.add_function(write_b.finish())

  let wrap_b = @ir.new_func_builder("包装", "sunlot_包装", @ir.CInternal)
  wrap_b.set_return_type(@ir.ty_i32())
  let wres = wrap_b.new_value(@ir.ty_i32())
  wrap_b.emit(@ir.instr_call(write_index, [], wres))
  wrap_b.emit(@ir.instr_return(wres))
  ignore(m.add_function(wrap_b.finish()))

  let ext_b = @ir.new_func_builder("外部调用", "sunlot_外部调用", @ir.CInternal)
  ext_b.set_return_type(@ir.TUnit)
  let ext_index = m.add_external({
    name: "外部",
    symbol: "外部符号",
    params: [],
    ret_ty: @ir.TUnit,
    conv: @ir.CExternal,
    is_syscall: false,
  })
  ext_b.emit(@ir.instr_call_external(ext_index, [], @ir.ValueId::from_int(-1)))
  ext_b.emit(@ir.instr_return_unit())
  ignore(m.add_function(ext_b.finish()))

  let effects = compute_module_effects(m)
  assert_true(effects.summaries[pure_index.to_int()].pure)
  assert_true(effects.summaries[write_index.to_int()].writes_memory)
  assert_true(effects.summaries[2].writes_memory)
  assert_true(effects.summaries[2].reads_memory)
  assert_true(effects.summaries[3].calls_external)
  assert_true(!effects.summaries[3].pure)
  assert_true(effects.has_unknown_call_targets)
}

test "全局值编号：支配块复用、交换律规范化与陷阱隔离" {
  let b = @ir.new_func_builder("全局式", "sunlot_全局式", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let px = b.add_param("甲", @ir.ty_i32())
  let py = b.add_param("乙", @ir.ty_i32())
  let x = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(x, px))
  let y = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(y, py))
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_const_bool(cond, true))
  let left = b.add_block("左")
  let right = b.add_block("右")
  let first = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, first, x, y))
  b.emit(@ir.instr_cond_jump(cond, left, [], right, []))
  b.set_block(left)
  let dup = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, dup, y, x))
  let div1 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntDiv, div1, x, y))
  let div2 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntDiv, div2, x, y))
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, dup, div1))
  let fin = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, fin, sum, div2))
  b.emit(@ir.instr_return(fin))
  b.set_block(right)
  let dup2 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, dup2, x, y))
  b.emit(@ir.instr_return(dup2))
  let m = phase2_module(b.finish())
  phase2_assert_valid(m)
  assert_true(eliminate_gvn_module(m))
  phase2_assert_valid(m)
  let f = m.functions[0]
  let mut uses_first = false
  for instr in f.blocks[left.to_int()].instrs {
    match instr.kind {
      @ir.IntBin(op=@ir.IntAdd, lhs~, rhs~, ..) =>
        if lhs == first && rhs == div1 {
          uses_first = true
        }
      @ir.Return(value~) => match value {
        Some(v) => if v == dup2 {
          ()
        }
        None => ()
      }
      _ => ()
    }
  }
  assert_true(uses_first)
  assert_eq(phase2_count_kind(f, "整数除"), 2)
  let mut right_uses_first = false
  for instr in f.blocks[right.to_int()].instrs {
    match instr.kind {
      @ir.Return(value~) => match value {
        Some(v) => if v == first {
          right_uses_first = true
        }
        None => ()
      }
      _ => ()
    }
  }
  assert_true(right_uses_first)
}

test "循环外提：纯计算移入已有前导且不越过根清理边界" {
  let b = @ir.new_func_builder("外提纯", "sunlot_外提纯", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let px = b.add_param("甲", @ir.ty_i32())
  let py = b.add_param("乙", @ir.ty_i32())
  let pf = b.add_param("标志", @ir.TBool)
  let x = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(x, px))
  let y = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(y, py))
  let header = b.add_block("头")
  let body = b.add_block("体")
  let exit = b.add_block("出")
  b.emit(@ir.instr_jump(header, []))
  b.set_block(header)
  let inv = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, inv, x, y))
  let flag = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag, pf))
  b.emit(@ir.instr_cond_jump(flag, body, [], exit, []))
  b.set_block(body)
  b.emit(@ir.instr_jump(header, []))
  b.set_block(exit)
  b.emit(@ir.instr_return(inv))
  let m = phase2_module(b.finish())
  phase2_assert_valid(m)
  let f = m.functions[0]
  assert_true(hoist_loop_invariants_function(f))
  phase2_assert_valid(m)
  assert_eq(phase2_count_kind(f, "整数加"), 1)
  let entry = f.blocks[0]
  let mut in_entry = false
  for instr in entry.instrs {
    if instr.result_id() == inv {
      in_entry = true
    }
  }
  assert_true(in_entry)
  let header_index = phase2_find_block(f, "头")
  let mut in_header = false
  for instr in f.blocks[header_index].instrs {
    if instr.result_id() == inv {
      in_header = true
    }
  }
  assert_true(!in_header)

  // 含根操作的循环保守不外提。
  let rb = @ir.new_func_builder("根边界", "sunlot_根边界", @ir.CInternal)
  rb.set_return_type(@ir.ty_i32())
  let rx = rb.add_param("甲", @ir.ty_i32())
  let ry = rb.add_param("乙", @ir.ty_i32())
  let rtext = rb.add_param("文本", @ir.TText)
  let rf = rb.add_param("标志", @ir.TBool)
  let vx = rb.new_value(@ir.ty_i32())
  rb.emit(@ir.instr_slot_read(vx, rx))
  let vy = rb.new_value(@ir.ty_i32())
  rb.emit(@ir.instr_slot_read(vy, ry))
  let rhead = rb.add_block("头")
  let rbody = rb.add_block("体")
  let rexit = rb.add_block("出")
  rb.emit(@ir.instr_jump(rhead, []))
  rb.set_block(rhead)
  let rinv = rb.new_value(@ir.ty_i32())
  rb.emit(@ir.instr_int_bin(@ir.IntAdd, rinv, vx, vy))
  let rflag = rb.new_value(@ir.TBool)
  rb.emit(@ir.instr_slot_read(rflag, rf))
  rb.emit(@ir.instr_cond_jump(rflag, rbody, [], rexit, []))
  rb.set_block(rbody)
  let tv = rb.new_value(@ir.TText)
  rb.emit(@ir.instr_slot_read(tv, rtext))
  rb.emit(@ir.instr_root_push(tv))
  rb.emit(@ir.instr_root_pop(tv))
  rb.emit(@ir.instr_jump(rhead, []))
  rb.set_block(rexit)
  rb.emit(@ir.instr_return(rinv))
  let rm = phase2_module(rb.finish())
  phase2_assert_valid(rm)
  assert_true(!hoist_loop_invariants_function(rm.functions[0]))
  phase2_assert_valid(rm)
}

test "循环外提：新建前导与别名写入阻止内存装载外提" {
  let b = @ir.new_func_builder("新前导", "sunlot_新前导", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let px = b.add_param("甲", @ir.ty_i32())
  let py = b.add_param("乙", @ir.ty_i32())
  let addr_param = b.add_param("地址", @ir.TRawPtr)
  let pf = b.add_param("标志", @ir.TBool)
  let x = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(x, px))
  let y = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(y, py))
  let addr = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_slot_read(addr, addr_param))
  let flag0 = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag0, pf))
  let header = b.add_block("头")
  let body = b.add_block("体")
  let exit = b.add_block("出")
  b.emit(@ir.instr_cond_jump(flag0, header, [], exit, []))
  b.set_block(header)
  let inv = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, inv, x, y))
  let flag1 = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag1, pf))
  b.emit(@ir.instr_cond_jump(flag1, body, [], exit, []))
  b.set_block(body)
  b.emit(@ir.instr_mem_store(addr, inv, @ir.W32))
  b.emit(@ir.instr_jump(header, []))
  b.set_block(exit)
  let zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(zero, 0L))
  b.emit(@ir.instr_return(zero))
  let m = phase2_module(b.finish())
  phase2_assert_valid(m)
  let f = m.functions[0]
  let before_blocks = f.blocks.length()
  assert_true(hoist_loop_invariants_function(f))
  phase2_assert_valid(m)
  assert_eq(f.blocks.length(), before_blocks + 1)
  let pre = phase2_find_block(f, "循环前导_" + header.to_int().to_string())
  assert_true(pre >= 0)
  let mut inv_in_pre = false
  for instr in f.blocks[pre].instrs {
    if instr.result_id() == inv {
      inv_in_pre = true
    }
  }
  assert_true(inv_in_pre)

  // 循环内存在内存写入时，不变装载不得外提。
  let lb = @ir.new_func_builder("装载阻挡", "sunlot_装载阻挡", @ir.CInternal)
  lb.set_return_type(@ir.ty_i32())
  let la = lb.add_param("地址", @ir.TRawPtr)
  let lf = lb.add_param("标志", @ir.TBool)
  let lp = lb.new_value(@ir.TRawPtr)
  lb.emit(@ir.instr_slot_read(lp, la))
  let lhead = lb.add_block("头")
  let lbody = lb.add_block("体")
  let lexit = lb.add_block("出")
  lb.emit(@ir.instr_jump(lhead, []))
  lb.set_block(lhead)
  let loaded = lb.new_value(@ir.ty_i32())
  lb.emit(@ir.instr_mem_load(loaded, lp, @ir.W32, true))
  let lflag = lb.new_value(@ir.TBool)
  lb.emit(@ir.instr_slot_read(lflag, lf))
  lb.emit(@ir.instr_cond_jump(lflag, lbody, [], lexit, []))
  lb.set_block(lbody)
  let seven = lb.new_value(@ir.ty_i32())
  lb.emit(@ir.instr_const_int(seven, 7L))
  lb.emit(@ir.instr_mem_store(lp, seven, @ir.W32))
  lb.emit(@ir.instr_jump(lhead, []))
  lb.set_block(lexit)
  lb.emit(@ir.instr_return(loaded))
  let lm = phase2_module(lb.finish())
  phase2_assert_valid(lm)
  let lf_func = lm.functions[0]
  ignore(hoist_loop_invariants_function(lf_func))
  phase2_assert_valid(lm)
  let lh = phase2_find_block(lf_func, "头")
  let mut load_in_header = false
  for instr in lf_func.blocks[lh].instrs {
    if instr.result_id() == loaded {
      load_in_header = true
    }
  }
  assert_true(load_in_header)
}

test "槽位提升：分支汇合插入块参数并排除不安全槽位" {
  let b = @ir.new_func_builder("提升分支", "sunlot_提升分支", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let flag_slot = b.add_param("标志", @ir.TBool)
  let slot = b.add_slot("局部", @ir.ty_i32(), true, false)
  let flag = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag, flag_slot))
  let left = b.add_block("左")
  let right = b.add_block("右")
  let merge = b.add_block("合")
  b.emit(@ir.instr_cond_jump(flag, left, [], right, []))
  b.set_block(left)
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  b.emit(@ir.instr_slot_write(slot, one))
  b.emit(@ir.instr_jump(merge, []))
  b.set_block(right)
  let two = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(two, 2L))
  b.emit(@ir.instr_slot_write(slot, two))
  b.emit(@ir.instr_jump(merge, []))
  b.set_block(merge)
  let out = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(out, slot))
  b.emit(@ir.instr_return(out))
  let m = phase2_module(b.finish())
  phase2_assert_valid(m)
  let f = m.functions[0]
  assert_true(promote_slots_function(f))
  phase2_assert_valid(m)
  // 仅参数槽读取保留；被提升局部槽位的读写全部消失。
  assert_eq(phase2_count_kind(f, "槽读取"), 1)
  assert_eq(phase2_count_kind(f, "槽写入"), 0)
  let merge_index = phase2_find_block(f, "合")
  assert_eq(f.blocks[merge_index].params.length(), 1)
  let phi = f.blocks[merge_index].params[0]
  let mut returns_phi = false
  for instr in f.blocks[merge_index].instrs {
    match instr.kind {
      @ir.Return(value~) => match value {
        Some(v) => if v == phi {
          returns_phi = true
        }
        None => ()
      }
      _ => ()
    }
  }
  assert_true(returns_phi)

  // 取地址槽位不得提升。
  let ab = @ir.new_func_builder("地址排除", "sunlot_地址排除", @ir.CInternal)
  ab.set_return_type(@ir.ty_i32())
  let aslot = ab.add_slot("槽", @ir.ty_i32(), true, false)
  let av = ab.new_value(@ir.ty_i32())
  ab.emit(@ir.instr_const_int(av, 3L))
  ab.emit(@ir.instr_slot_write(aslot, av))
  let ar = ab.new_value(@ir.ty_i32())
  ab.emit(@ir.instr_slot_read(ar, aslot))
  let aa = ab.new_value(@ir.TRawPtr)
  ab.emit(@ir.instr_slot_addr(aa, aslot))
  ab.emit(@ir.instr_return(ar))
  let am = phase2_module(ab.finish())
  phase2_assert_valid(am)
  assert_true(!promote_slots_function(am.functions[0]))
  assert_eq(phase2_count_kind(am.functions[0], "槽读取"), 1)

  // 根槽位不得提升。
  let gb = @ir.new_func_builder("根排除", "sunlot_根排除", @ir.CInternal)
  gb.set_return_type(@ir.TText)
  let gslot = gb.add_slot("文本", @ir.TText, true, false)
  let ptext = gb.add_param("入", @ir.TText)
  let gt = gb.new_value(@ir.TText)
  gb.emit(@ir.instr_slot_read(gt, ptext))
  gb.emit(@ir.instr_slot_write(gslot, gt))
  let gr = gb.new_value(@ir.TText)
  gb.emit(@ir.instr_slot_read(gr, gslot))
  gb.emit(@ir.instr_return(gr))
  let gm = phase2_module(gb.finish())
  phase2_assert_valid(gm)
  assert_true(!promote_slots_function(gm.functions[0]))
}

test "死存储消除：跨块死写删除、活跃读取保留与安全点保护" {
  let b = @ir.new_func_builder("跨块死写", "sunlot_跨块死写", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let slot = b.add_slot("槽", @ir.ty_i32(), true, false)
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  b.emit(@ir.instr_slot_write(slot, one))
  let mid = b.add_block("中")
  let exit = b.add_block("出")
  b.emit(@ir.instr_jump(mid, []))
  b.set_block(mid)
  let two = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(two, 2L))
  b.emit(@ir.instr_slot_write(slot, two))
  b.emit(@ir.instr_jump(exit, []))
  b.set_block(exit)
  let out = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(out, slot))
  b.emit(@ir.instr_return(out))
  let m = phase2_module(b.finish())
  phase2_assert_valid(m)
  let f = m.functions[0]
  assert_true(eliminate_dead_stores_function(f))
  phase2_assert_valid(m)
  assert_eq(phase2_count_kind(f, "槽写入"), 1)
  assert_eq(phase2_count_kind(f, "槽读取"), 1)

  let sb = @ir.new_func_builder("安全点保护", "sunlot_安全点保护", @ir.CInternal)
  sb.set_return_type(@ir.ty_i32())
  let sparam = sb.add_param("文本", @ir.TText)
  let sslot = sb.add_slot("文本槽", @ir.TText, true, false)
  let sv = sb.new_value(@ir.TText)
  sb.emit(@ir.instr_slot_read(sv, sparam))
  sb.emit(@ir.instr_slot_write(sslot, sv))
  sb.emit(@ir.instr_safepoint(@ir.SafepointKind::Call, [sslot]))
  let zero = sb.new_value(@ir.ty_i32())
  sb.emit(@ir.instr_const_int(zero, 0L))
  sb.emit(@ir.instr_return(zero))
  let sm = phase2_module(sb.finish())
  phase2_assert_valid(sm)
  assert_true(!eliminate_dead_stores_function(sm.functions[0]))
  assert_eq(phase2_count_kind(sm.functions[0], "槽写入"), 1)
}

test "分析缓存：循环、别名与效果命中及按效应失效" {
  let b = @ir.new_func_builder("缓存函数", "sunlot_缓存函数", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let flag_slot = b.add_param("标志", @ir.TBool)
  let slot = b.add_slot("局部", @ir.ty_i32(), true, false)
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  b.emit(@ir.instr_slot_write(slot, one))
  let head = b.add_block("头")
  let exit = b.add_block("出")
  b.emit(@ir.instr_jump(head, []))
  b.set_block(head)
  let flag = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag, flag_slot))
  b.emit(@ir.instr_cond_jump(flag, head, [], exit, []))
  b.set_block(exit)
  let out = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(out, slot))
  b.emit(@ir.instr_return(out))
  let m = phase2_module(b.finish())
  let cache = new_analysis_cache(m)
  let _ = cache.loops(m, 0)
  let _ = cache.loops(m, 0)
  let _ = cache.alias(m, 0)
  let _ = cache.alias(m, 0)
  let _ = cache.effects(m)
  let _ = cache.effects(m)
  let (hits1, misses1) = cache.stats()
  assert_eq(hits1, 3)
  assert_eq(misses1, 3)
  cache.invalidate(pass_effects(cfg=true))
  let _ = cache.loops(m, 0)
  let _ = cache.alias(m, 0)
  let _ = cache.effects(m)
  let (hits2, misses2) = cache.stats()
  assert_eq(hits2, 4)
  assert_eq(misses2, 5)
  cache.invalidate(pass_effects(instructions=true))
  let _ = cache.effects(m)
  let _ = cache.alias(m, 0)
  let (hits3, misses3) = cache.stats()
  assert_eq(hits3, 4)
  assert_eq(misses3, 7)
}

test "全局常量传播：块参数合并、不可达分支剪枝与陷阱浮点保守" {
  // 两个分支传入相同常量时，块参数可传播为常量并继续折叠。
  let b = @ir.new_func_builder("块参常量", "sunlot_块参常量", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_const_bool(cond, true))
  let left = b.add_block("左")
  let right = b.add_block("右")
  let merge = b.add_block("合")
  let phi = b.add_block_param(merge, @ir.ty_i32())
  b.emit(@ir.instr_cond_jump(cond, left, [], right, []))
  b.set_block(left)
  let c1 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c1, 5L))
  b.emit(@ir.instr_jump(merge, [c1]))
  b.set_block(right)
  let c2 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(c2, 5L))
  b.emit(@ir.instr_jump(merge, [c2]))
  b.set_block(merge)
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, phi, phi))
  b.emit(@ir.instr_return(sum))
  let m = phase2_module(b.finish())
  phase2_assert_valid(m)
  let f = m.functions[0]
  let _ = fold_function(f)
  phase2_assert_valid(m)
  let mut found_ten = false
  for block in f.blocks {
    for instr in block.instrs {
      match instr.kind {
        @ir.ConstInt(value~, ..) if instr.result_id() == sum =>
          if value == 10L {
            found_ten = true
          }
        _ => ()
      }
    }
  }
  assert_true(found_ten)

  // 除零不得折叠。
  let db = @ir.new_func_builder("除零", "sunlot_除零", @ir.CInternal)
  db.set_return_type(@ir.ty_i32())
  let da = db.new_value(@ir.ty_i32())
  db.emit(@ir.instr_const_int(da, 1L))
  let dz = db.new_value(@ir.ty_i32())
  db.emit(@ir.instr_const_int(dz, 0L))
  let dq = db.new_value(@ir.ty_i32())
  db.emit(@ir.instr_int_bin(@ir.IntDiv, dq, da, dz))
  db.emit(@ir.instr_return(dq))
  let dm = phase2_module(db.finish())
  phase2_assert_valid(dm)
  let _ = fold_function(dm.functions[0])
  phase2_assert_valid(dm)
  assert_eq(phase2_count_kind(dm.functions[0], "整数除"), 1)

  // 浮点负零与除零不得折叠。
  let fb = @ir.new_func_builder("浮点保守", "sunlot_浮点保守", @ir.CInternal)
  fb.set_return_type(@ir.ty_f64())
  let fz = fb.new_value(@ir.ty_f64())
  fb.emit(@ir.instr_const_float(fz, 0.0))
  let fneg = fb.new_value(@ir.ty_f64())
  fb.emit(@ir.instr_float_neg(fneg, fz))
  let fone = fb.new_value(@ir.ty_f64())
  fb.emit(@ir.instr_const_float(fone, 1.0))
  let fdiv = fb.new_value(@ir.ty_f64())
  fb.emit(@ir.instr_float_bin(@ir.FloatDiv, fdiv, fone, fz))
  let fsum = fb.new_value(@ir.ty_f64())
  fb.emit(@ir.instr_float_bin(@ir.FloatAdd, fsum, fneg, fdiv))
  fb.emit(@ir.instr_return(fsum))
  let fm = phase2_module(fb.finish())
  phase2_assert_valid(fm)
  let _ = fold_function(fm.functions[0])
  phase2_assert_valid(fm)
  assert_eq(phase2_count_kind(fm.functions[0], "浮点取负"), 1)
  assert_eq(phase2_count_kind(fm.functions[0], "浮点除"), 1)

  // NaN 与无穷参与运算不得折叠。
  let nb = @ir.new_func_builder("浮点特殊值", "sunlot_浮点特殊值", @ir.CInternal)
  nb.set_return_type(@ir.TBool)
  let nan = 0x7FF8000000000001L.reinterpret_as_double()
  let inf = 0x7FF0000000000000L.reinterpret_as_double()
  let nval = nb.new_value(@ir.ty_f64())
  nb.emit(@ir.instr_const_float(nval, nan))
  let ival = nb.new_value(@ir.ty_f64())
  nb.emit(@ir.instr_const_float(ival, inf))
  let onef = nb.new_value(@ir.ty_f64())
  nb.emit(@ir.instr_const_float(onef, 1.0))
  let nadd = nb.new_value(@ir.ty_f64())
  nb.emit(@ir.instr_float_bin(@ir.FloatAdd, nadd, nval, onef))
  let iadd = nb.new_value(@ir.ty_f64())
  nb.emit(@ir.instr_float_bin(@ir.FloatAdd, iadd, ival, onef))
  let ncmp = nb.new_value(@ir.TBool)
  nb.emit(@ir.instr_float_cmp(@ir.PEqual, ncmp, nval, nval))
  nb.emit(@ir.instr_return(ncmp))
  let nm = phase2_module(nb.finish())
  phase2_assert_valid(nm)
  let _ = fold_function(nm.functions[0])
  phase2_assert_valid(nm)
  assert_eq(phase2_count_kind(nm.functions[0], "浮点加"), 2)
  assert_eq(phase2_count_kind(nm.functions[0], "浮点比较"), 1)

  // 窄整数加法按位宽截断回绕。
  let ib = @ir.new_func_builder("窄整数", "sunlot_窄整数", @ir.CInternal)
  let i8ty = @ir.TInt(@ir.I8, @ir.Signed)
  ib.set_return_type(i8ty)
  let ia = ib.new_value(i8ty)
  ib.emit(@ir.instr_const_int(ia, 127L))
  let ic = ib.new_value(i8ty)
  ib.emit(@ir.instr_const_int(ic, 1L))
  let isum = ib.new_value(i8ty)
  ib.emit(@ir.instr_int_bin(@ir.IntAdd, isum, ia, ic))
  ib.emit(@ir.instr_return(isum))
  let im = phase2_module(ib.finish())
  phase2_assert_valid(im)
  let _ = fold_function(im.functions[0])
  phase2_assert_valid(im)
  let mut wrapped = false
  for block in im.functions[0].blocks {
    for instr in block.instrs {
      match instr.kind {
        @ir.ConstInt(value~, ..) if instr.result_id() == isum =>
          if value == -128L {
            wrapped = true
          }
        _ => ()
      }
    }
  }
  assert_true(wrapped)
}

test "优化管线：新遍收敛、校验清洁、幂等并降低指令数" {
  let b = @ir.new_func_builder("组合优化", "sunlot_组合优化", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let px = b.add_param("甲", @ir.ty_i32())
  let py = b.add_param("乙", @ir.ty_i32())
  let x = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(x, px))
  let y = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(y, py))
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_const_bool(cond, true))
  let left = b.add_block("左")
  let right = b.add_block("右")
  let first = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, first, x, y))
  b.emit(@ir.instr_cond_jump(cond, left, [], right, []))
  b.set_block(left)
  let dup = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, dup, y, x))
  let dead = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntMul, dead, x, x))
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, first, dup))
  b.emit(@ir.instr_return(sum))
  b.set_block(right)
  let rv = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(rv, 9L))
  b.emit(@ir.instr_return(rv))
  let m = phase2_module(b.finish())
  phase2_assert_valid(m)
  let count_before = phase2_count_kind(m.functions[0], "整数加") +
    phase2_count_kind(m.functions[0], "整数乘")
  assert_eq(count_before, 4)
  let config = optimization_config_for_level(2)
  let report = match run_optimization_pipeline(m, config) {
    Ok(value) => value
    Err(message) => fail("优化失败：" + message)
  }
  assert_true(report.changed)
  assert_true(report.verification_passed)
  assert_true(report.converged)
  phase2_assert_valid(m)
  let count_after = phase2_count_kind(m.functions[0], "整数加") +
    phase2_count_kind(m.functions[0], "整数乘")
  assert_eq(count_after, 2)
  assert_eq(phase2_find_block(m.functions[0], "右"), -1)
  let report2 = match run_optimization_pipeline(m, config) {
    Ok(value) => value
    Err(message) => fail("重复优化失败：" + message)
  }
  assert_true(!report2.changed)
  assert_true(report2.verification_passed)
  let level1 = pipeline_descriptors(optimization_config_for_level(1))
  let mut has_gvn = false
  for descriptor in level1 {
    if descriptor.kind == GlobalValueNumbering {
      has_gvn = true
    }
  }
  assert_true(!has_gvn)
  assert_eq(pipeline_descriptors(optimization_config_for_level(0)).length(), 0)
}


test "循环外提：嵌套循环不变计算最终移出最外层" {
  let b = @ir.new_func_builder("嵌套外提", "sunlot_嵌套外提", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let px = b.add_param("甲", @ir.ty_i32())
  let py = b.add_param("乙", @ir.ty_i32())
  let pf = b.add_param("标志", @ir.TBool)
  let x = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(x, px))
  let y = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(y, py))
  let zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(zero, 0L))
  let outer = b.add_block("外头")
  let inner = b.add_block("内头")
  let inner_body = b.add_block("内体")
  let outer_body = b.add_block("外体")
  let exit = b.add_block("出")
  b.emit(@ir.instr_jump(outer, []))
  b.set_block(outer)
  let flag1 = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag1, pf))
  b.emit(@ir.instr_cond_jump(flag1, inner, [], exit, []))
  b.set_block(inner)
  let inv = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, inv, x, y))
  let flag2 = b.new_value(@ir.TBool)
  b.emit(@ir.instr_slot_read(flag2, pf))
  b.emit(@ir.instr_cond_jump(flag2, inner_body, [], outer_body, []))
  b.set_block(inner_body)
  let inc = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(inc, 1L))
  let next = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, next, inv, inc))
  b.emit(@ir.instr_jump(inner, []))
  b.set_block(outer_body)
  b.emit(@ir.instr_jump(outer, []))
  b.set_block(exit)
  b.emit(@ir.instr_return(zero))
  let m = phase2_module(b.finish())
  phase2_assert_valid(m)
  let f = m.functions[0]
  assert_true(hoist_loop_invariants_function(f))
  phase2_assert_valid(m)
  let entry = f.blocks[0]
  let mut inv_in_entry = false
  for instr in entry.instrs {
    if instr.result_id() == inv {
      inv_in_entry = true
    }
  }
  assert_true(inv_in_entry)
}
