/// 循环优化测试：有界完全展开、条件极性与端点溢出、归纳变量强度削减。

fn c_build_count_loop(
  name : String,
  initial : Int64,
  bound : Int64,
  step : Int64,
  pred : @ir.Pred,
  width : @ir.IntWidth,
) -> @ir.Module {
  let b = @ir.new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let ty = @ir.TInt(width, @ir.Signed)
  let init = b.new_value(ty)
  b.emit(@ir.instr_const_int(init, initial))
  let limit = b.new_value(ty)
  b.emit(@ir.instr_const_int(limit, bound))
  let header = b.add_block("头")
  let body = b.add_block("体")
  let latch = b.add_block("锁存")
  let exit = b.add_block("出")
  let iv = b.add_block_param(header, ty)
  b.emit(@ir.instr_jump(header, [init]))
  b.set_block(header)
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_int_cmp(pred, cond, iv, limit))
  b.emit(@ir.instr_cond_jump(cond, body, [], exit, []))
  b.set_block(body)
  b.emit(@ir.instr_jump(latch, []))
  b.set_block(latch)
  let step_val = b.new_value(ty)
  b.emit(@ir.instr_const_int(step_val, step))
  let next = b.new_value(ty)
  if step < 0L {
    b.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, step_val))
  } else {
    b.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, step_val))
  }
  b.emit(@ir.instr_jump(header, [next]))
  b.set_block(exit)
  let result = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(result, 0L))
  b.emit(@ir.instr_return(result))
  @opt_test.优化测试单函数模块(b.finish())
}

test "循环展开：精确常量次数、零次迭代与负步长" {
  let m = c_build_count_loop("展开四", 0L, 4L, 1L, @ir.PLess, @ir.I32)
  @opt_test.优化测试校验通过(m)
  let f = m.function_at(@ir.FunctionId::from_int(0))
  assert_eq(compute_loop_info(f).loops.length(), 1)
  assert_true(unroll_loops_module(m))
  @opt_test.优化测试校验通过(m)
  let uf = m.function_at(@ir.FunctionId::from_int(0))
  assert_eq(compute_loop_info(uf).loops.length(), 0)
  assert_eq(@opt_test.优化测试计数(uf, "整数加"), 4)
  assert_true(!unroll_loops_module(m))
  // 零次迭代直接删除循环。
  let zm = c_build_count_loop("展开零", 4L, 4L, 1L, @ir.PLess, @ir.I32)
  @opt_test.优化测试校验通过(zm)
  assert_true(unroll_loops_module(zm))
  @opt_test.优化测试校验通过(zm)
  let zf = zm.function_at(@ir.FunctionId::from_int(0))
  assert_eq(compute_loop_info(zf).loops.length(), 0)
  assert_eq(@opt_test.优化测试计数(zf, "整数加"), 0)
  // 负步长精确次数。
  let nm = c_build_count_loop("展开负", 3L, 0L, -1L, @ir.PGreater, @ir.I32)
  @opt_test.优化测试校验通过(nm)
  assert_true(unroll_loops_module(nm))
  @opt_test.优化测试校验通过(nm)
  let nf = nm.function_at(@ir.FunctionId::from_int(0))
  assert_eq(compute_loop_info(nf).loops.length(), 0)
  assert_eq(@opt_test.优化测试计数(nf, "整数加"), 3)
}

test "循环展开：溢出、动态界与超预算保守跳过" {
  let om = c_build_count_loop(
    "展开溢出", 2147483646L, 2147483647L, 2L, @ir.PLess, @ir.I32,
  )
  @opt_test.优化测试校验通过(om)
  assert_true(!unroll_loops_module(om))
  @opt_test.优化测试校验通过(om)
  assert_eq(
    compute_loop_info(om.function_at(@ir.FunctionId::from_int(0))).loops.length(),
    1,
  )
  // 动态界。
  let db = @ir.new_func_builder("动态界", "sunlot_动态界", @ir.CInternal)
  db.set_return_type(@ir.ty_i32())
  let limit_slot = db.add_param("界", @ir.ty_i32())
  let limit = db.new_value(@ir.ty_i32())
  db.emit(@ir.instr_slot_read(limit, limit_slot))
  let init = db.new_value(@ir.ty_i32())
  db.emit(@ir.instr_const_int(init, 0L))
  let header = db.add_block("头")
  let body = db.add_block("体")
  let latch = db.add_block("锁存")
  let exit = db.add_block("出")
  let iv = db.add_block_param(header, @ir.ty_i32())
  db.emit(@ir.instr_jump(header, [init]))
  db.set_block(header)
  let cond = db.new_value(@ir.TBool)
  db.emit(@ir.instr_int_cmp(@ir.PLess, cond, iv, limit))
  db.emit(@ir.instr_cond_jump(cond, body, [], exit, []))
  db.set_block(body)
  db.emit(@ir.instr_jump(latch, []))
  db.set_block(latch)
  let one = db.new_value(@ir.ty_i32())
  db.emit(@ir.instr_const_int(one, 1L))
  let next = db.new_value(@ir.ty_i32())
  db.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, one))
  db.emit(@ir.instr_jump(header, [next]))
  db.set_block(exit)
  let result = db.new_value(@ir.ty_i32())
  db.emit(@ir.instr_const_int(result, 0L))
  db.emit(@ir.instr_return(result))
  let dm = @opt_test.优化测试单函数模块(db.finish())
  @opt_test.优化测试校验通过(dm)
  assert_true(!unroll_loops_module(dm))
  @opt_test.优化测试校验通过(dm)
  assert_eq(
    compute_loop_info(dm.function_at(@ir.FunctionId::from_int(0))).loops.length(),
    1,
  )
  // 超预算：9 次迭代超过最大 8。
  let bm = c_build_count_loop("展开超界", 0L, 9L, 1L, @ir.PLess, @ir.I32)
  @opt_test.优化测试校验通过(bm)
  assert_true(!unroll_loops_module(bm))
  @opt_test.优化测试校验通过(bm)
  assert_eq(
    compute_loop_info(bm.function_at(@ir.FunctionId::from_int(0))).loops.length(),
    1,
  )
}

test "归纳强度削减：常量因子乘法改为派生归纳变量并保持回边更新" {
  let b = @ir.new_func_builder("强度削减", "sunlot_强度削减", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let init = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(init, 0L))
  let limit = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(limit, 10L))
  let factor = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(factor, 3L))
  let acc0 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(acc0, 0L))
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  let header = b.add_block("头")
  let body = b.add_block("体")
  let latch = b.add_block("锁存")
  let exit = b.add_block("出")
  let iv = b.add_block_param(header, @ir.ty_i32())
  let acc = b.add_block_param(header, @ir.ty_i32())
  b.emit(@ir.instr_jump(header, [init, acc0]))
  b.set_block(header)
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_int_cmp(@ir.PLess, cond, iv, limit))
  b.emit(@ir.instr_cond_jump(cond, body, [], exit, []))
  b.set_block(body)
  let prod = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntMul, prod, iv, factor))
  let newacc = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, newacc, acc, prod))
  b.emit(@ir.instr_jump(latch, []))
  b.set_block(latch)
  let next = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, one))
  b.emit(@ir.instr_jump(header, [next, newacc]))
  b.set_block(exit)
  b.emit(@ir.instr_return(acc))
  let m = @opt_test.优化测试单函数模块(b.finish())
  @opt_test.优化测试校验通过(m)
  let f = m.function_at(@ir.FunctionId::from_int(0))
  assert_true(strength_reduce_loops_module(m))
  @opt_test.优化测试校验通过(m)
  let uf = m.function_at(@ir.FunctionId::from_int(0))
  let h_idx = @opt_test.优化测试查找块(uf, "头")
  assert_eq(uf.blocks[h_idx].params.length(), 3)
  let mut mul_in_loop = 0
  for block in uf.blocks {
    if block.label != "入口" && block.label != "出" {
      for instr in block.instrs {
        match instr.kind {
          @ir.IntBin(op~, ..) if op == @ir.IntMul =>
            mul_in_loop = mul_in_loop + 1
          _ => ()
        }
      }
    }
  }
  assert_eq(mul_in_loop, 0)
  assert_true(!strength_reduce_loops_module(m))
  // 负步长使用减法更新派生变量。
  let nb = @ir.new_func_builder("强度削减负步", "sunlot_强度削减负步", @ir.CInternal)
  nb.set_return_type(@ir.ty_i32())
  let ninit = nb.new_value(@ir.ty_i32())
  nb.emit(@ir.instr_const_int(ninit, 10L))
  let nlimit = nb.new_value(@ir.ty_i32())
  nb.emit(@ir.instr_const_int(nlimit, 0L))
  let nfactor = nb.new_value(@ir.ty_i32())
  nb.emit(@ir.instr_const_int(nfactor, 2L))
  let nacc0 = nb.new_value(@ir.ty_i32())
  nb.emit(@ir.instr_const_int(nacc0, 0L))
  let none = nb.new_value(@ir.ty_i32())
  nb.emit(@ir.instr_const_int(none, 1L))
  let nh = nb.add_block("头")
  let nbody = nb.add_block("体")
  let nlatch = nb.add_block("锁存")
  let nexit = nb.add_block("出")
  let niv = nb.add_block_param(nh, @ir.ty_i32())
  let nacc = nb.add_block_param(nh, @ir.ty_i32())
  nb.emit(@ir.instr_jump(nh, [ninit, nacc0]))
  nb.set_block(nh)
  let ncond = nb.new_value(@ir.TBool)
  nb.emit(@ir.instr_int_cmp(@ir.PGreater, ncond, niv, nlimit))
  nb.emit(@ir.instr_cond_jump(ncond, nbody, [], nexit, []))
  nb.set_block(nbody)
  let nprod = nb.new_value(@ir.ty_i32())
  nb.emit(@ir.instr_int_bin(@ir.IntMul, nprod, niv, nfactor))
  let nnewacc = nb.new_value(@ir.ty_i32())
  nb.emit(@ir.instr_int_bin(@ir.IntAdd, nnewacc, nacc, nprod))
  nb.emit(@ir.instr_jump(nlatch, []))
  nb.set_block(nlatch)
  let nnext = nb.new_value(@ir.ty_i32())
  nb.emit(@ir.instr_int_bin(@ir.IntSub, nnext, niv, none))
  nb.emit(@ir.instr_jump(nh, [nnext, nnewacc]))
  nb.set_block(nexit)
  nb.emit(@ir.instr_return(nacc))
  let nm = @opt_test.优化测试单函数模块(nb.finish())
  @opt_test.优化测试校验通过(nm)
  assert_true(strength_reduce_loops_module(nm))
  @opt_test.优化测试校验通过(nm)
  let nuf = nm.function_at(@ir.FunctionId::from_int(0))
  let mut mul_neg_loop = 0
  for block in nuf.blocks {
    if block.label != "入口" && block.label != "出" {
      for instr in block.instrs {
        match instr.kind {
          @ir.IntBin(op~, ..) if op == @ir.IntMul =>
            mul_neg_loop = mul_neg_loop + 1
          _ => ()
        }
      }
    }
  }
  assert_eq(mul_neg_loop, 0)
}

test "归纳强度削减：循环内定义因子保守跳过" {
  let b = @ir.new_func_builder("非不变因子", "sunlot_非不变因子", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let p = b.add_param("因子基", @ir.ty_i32())
  let base = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(base, p))
  let init = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(init, 0L))
  let limit = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(limit, 10L))
  let acc0 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(acc0, 0L))
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  let h = b.add_block("头")
  let body = b.add_block("体")
  let latch = b.add_block("锁存")
  let exit = b.add_block("出")
  let iv = b.add_block_param(h, @ir.ty_i32())
  let acc = b.add_block_param(h, @ir.ty_i32())
  b.emit(@ir.instr_jump(h, [init, acc0]))
  b.set_block(h)
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_int_cmp(@ir.PLess, cond, iv, limit))
  b.emit(@ir.instr_cond_jump(cond, body, [], exit, []))
  b.set_block(body)
  let factor = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, factor, base, one))
  let prod = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntMul, prod, iv, factor))
  let newacc = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, newacc, acc, prod))
  b.emit(@ir.instr_jump(latch, []))
  b.set_block(latch)
  let next = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, one))
  b.emit(@ir.instr_jump(h, [next, newacc]))
  b.set_block(exit)
  b.emit(@ir.instr_return(acc))
  let m = @opt_test.优化测试单函数模块(b.finish())
  @opt_test.优化测试校验通过(m)
  assert_true(!strength_reduce_loops_module(m))
  @opt_test.优化测试校验通过(m)
  assert_eq(@opt_test.优化测试计数(m.function_at(@ir.FunctionId::from_int(0)), "整数乘"), 1)
}

test "归纳强度削减：循环不变参数因子同样转为派生变量" {
  let b = @ir.new_func_builder("不变因子", "sunlot_不变因子", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let fp = b.add_param("因子", @ir.ty_i32())
  let factor = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(factor, fp))
  let init = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(init, 0L))
  let limit = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(limit, 8L))
  let acc0 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(acc0, 0L))
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  let h = b.add_block("头")
  let body = b.add_block("体")
  let latch = b.add_block("锁存")
  let exit = b.add_block("出")
  let iv = b.add_block_param(h, @ir.ty_i32())
  let acc = b.add_block_param(h, @ir.ty_i32())
  b.emit(@ir.instr_jump(h, [init, acc0]))
  b.set_block(h)
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_int_cmp(@ir.PLess, cond, iv, limit))
  b.emit(@ir.instr_cond_jump(cond, body, [], exit, []))
  b.set_block(body)
  let prod = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntMul, prod, iv, factor))
  let newacc = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, newacc, acc, prod))
  b.emit(@ir.instr_jump(latch, []))
  b.set_block(latch)
  let next = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, one))
  b.emit(@ir.instr_jump(h, [next, newacc]))
  b.set_block(exit)
  b.emit(@ir.instr_return(acc))
  let m = @opt_test.优化测试单函数模块(b.finish())
  @opt_test.优化测试校验通过(m)
  assert_true(strength_reduce_loops_module(m))
  @opt_test.优化测试校验通过(m)
  let uf = m.function_at(@ir.FunctionId::from_int(0))
  let h_idx = @opt_test.优化测试查找块(uf, "头")
  assert_eq(uf.blocks[h_idx].params.length(), 3)
  let mut mul_in_loop = 0
  for block in uf.blocks {
    if block.label != "入口" && block.label != "出" {
      for instr in block.instrs {
        match instr.kind {
          @ir.IntBin(op~, ..) if op == @ir.IntMul =>
            mul_in_loop = mul_in_loop + 1
          _ => ()
        }
      }
    }
  }
  assert_eq(mul_in_loop, 0)
}

test "循环展开：克隆安全点/根操作并跳过清理边界" {
  let b = @ir.new_func_builder("展开安全点", "sunlot_展开安全点", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let tp = b.add_param("文本", @ir.TText)
  let text = b.new_value(@ir.TText)
  b.emit(@ir.instr_slot_read(text, tp))
  let init = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(init, 0L))
  let limit = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(limit, 2L))
  let h = b.add_block("头")
  let body = b.add_block("体")
  let latch = b.add_block("锁存")
  let exit = b.add_block("出")
  let iv = b.add_block_param(h, @ir.ty_i32())
  b.emit(@ir.instr_jump(h, [init]))
  b.set_block(h)
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_int_cmp(@ir.PLess, cond, iv, limit))
  b.emit(@ir.instr_cond_jump(cond, body, [], exit, []))
  b.set_block(body)
  b.emit(@ir.instr_root_push(text))
  b.emit(@ir.instr_safepoint(@ir.Check, []))
  b.emit(@ir.instr_root_pop(text))
  b.emit(@ir.instr_jump(latch, []))
  b.set_block(latch)
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  let next = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, one))
  b.emit(@ir.instr_jump(h, [next]))
  b.set_block(exit)
  let result = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(result, 0L))
  b.emit(@ir.instr_return(result))
  let mut sp_fn = b.finish()
  sp_fn = {
    ..sp_fn,
    safepoints: [{
      block: body,
      instr_index: 1,
      kind: @ir.Check,
      live_slots: [],
    }],
  }
  let m = @opt_test.优化测试单函数模块(sp_fn)
  @opt_test.优化测试校验通过(m)
  assert_true(unroll_loops_module(m))
  @opt_test.优化测试校验通过(m)
  let uf = m.function_at(@ir.FunctionId::from_int(0))
  assert_eq(@opt_test.优化测试计数(uf, "根临时压入"), 2)
  assert_eq(@opt_test.优化测试计数(uf, "根临时弹出"), 2)
  assert_eq(@opt_test.优化测试计数(uf, "安全点"), 2)
  assert_eq(uf.safepoints.length(), 2)
  // 含清理边界的循环保守跳过。
  let cm = @ir.new_module("展开清理边界")
  let cleanup = cm.add_function(@opt_test.优化测试空函数("清理", "sunlot_清理"))
  let cb = @ir.new_func_builder("清理循环", "sunlot_清理循环", @ir.CInternal)
  cb.set_return_type(@ir.ty_i32())
  let cinit = cb.new_value(@ir.ty_i32())
  cb.emit(@ir.instr_const_int(cinit, 0L))
  let climit = cb.new_value(@ir.ty_i32())
  cb.emit(@ir.instr_const_int(climit, 1L))
  let ch = cb.add_block("头")
  let cbody = cb.add_block("体")
  let clutch = cb.add_block("锁存")
  let cexit = cb.add_block("出")
  let civ = cb.add_block_param(ch, @ir.ty_i32())
  cb.emit(@ir.instr_jump(ch, [cinit]))
  cb.set_block(ch)
  let ccond = cb.new_value(@ir.TBool)
  cb.emit(@ir.instr_int_cmp(@ir.PLess, ccond, civ, climit))
  cb.emit(@ir.instr_cond_jump(ccond, cbody, [], cexit, []))
  cb.set_block(cbody)
  cb.emit(@ir.instr_cleanup_push(@ir.CleanupId::from_int(0)))
  cb.emit(@ir.instr_cleanup_pop())
  cb.emit(@ir.instr_jump(clutch, []))
  cb.set_block(clutch)
  let cone = cb.new_value(@ir.ty_i32())
  cb.emit(@ir.instr_const_int(cone, 1L))
  let cnext = cb.new_value(@ir.ty_i32())
  cb.emit(@ir.instr_int_bin(@ir.IntAdd, cnext, civ, cone))
  cb.emit(@ir.instr_jump(ch, [cnext]))
  cb.set_block(cexit)
  let cresult = cb.new_value(@ir.ty_i32())
  cb.emit(@ir.instr_const_int(cresult, 0L))
  cb.emit(@ir.instr_return(cresult))
  let mut cfn = cb.finish()
  cfn = { ..cfn, cleanups: [{ func_index: cleanup, args: [], line: 1, col: 1 }] }
  let cidx = cm.add_function(cfn)
  let cmod = cm.with_entry(cidx)
  @opt_test.优化测试校验通过(cmod)
  assert_true(!unroll_loops_module(cmod))
  @opt_test.优化测试校验通过(cmod)
  assert_eq(
    compute_loop_info(cmod.function_at(cidx)).loops.length(),
    1,
  )
}

fn c_negate_pred(pred : @ir.Pred) -> @ir.Pred {
  match pred {
    @ir.PLess => @ir.PGreaterEqual
    @ir.PLessEqual => @ir.PGreater
    @ir.PGreater => @ir.PLessEqual
    @ir.PGreaterEqual => @ir.PLess
    _ => pred
  }
}

fn c_build_polarity_loop(
  name : String,
  initial : Int64,
  bound : Int64,
  step : Int64,
  loop_pred : @ir.Pred,
  body_in_then : Bool,
  width : @ir.IntWidth,
) -> @ir.Module {
  let b = @ir.new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let ty = @ir.TInt(width, @ir.Signed)
  let init = b.new_value(ty)
  b.emit(@ir.instr_const_int(init, initial))
  let limit = b.new_value(ty)
  b.emit(@ir.instr_const_int(limit, bound))
  let h = b.add_block("头")
  let body = b.add_block("体")
  let latch = b.add_block("锁存")
  let exit = b.add_block("出")
  let iv = b.add_block_param(h, ty)
  b.emit(@ir.instr_jump(h, [init]))
  b.set_block(h)
  let cond = b.new_value(@ir.TBool)
  let cond_pred = if body_in_then {
    loop_pred
  } else {
    c_negate_pred(loop_pred)
  }
  b.emit(@ir.instr_int_cmp(cond_pred, cond, iv, limit))
  if body_in_then {
    b.emit(@ir.instr_cond_jump(cond, body, [], exit, []))
  } else {
    b.emit(@ir.instr_cond_jump(cond, exit, [], body, []))
  }
  b.set_block(body)
  b.emit(@ir.instr_jump(latch, []))
  b.set_block(latch)
  let step_val = b.new_value(ty)
  b.emit(@ir.instr_const_int(step_val, step))
  let next = b.new_value(ty)
  b.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, step_val))
  b.emit(@ir.instr_jump(h, [next]))
  b.set_block(exit)
  let r = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(r, 0L))
  b.emit(@ir.instr_return(r))
  @opt_test.优化测试单函数模块(b.finish())
}

test "循环展开修复：body 位于 else 时反转条件并保持严格/包含语义" {
  // 正步长、body 在 else：条件 iv>=bound 取反为 iv<bound，迭代 3 次。
  let m = c_build_polarity_loop("else正", 0L, 3L, 1L, @ir.PLess, false, @ir.I32)
  @opt_test.优化测试校验通过(m)
  assert_true(unroll_loops_module(m))
  @opt_test.优化测试校验通过(m)
  let f = m.function_at(@ir.FunctionId::from_int(0))
  assert_eq(compute_loop_info(f).loops.length(), 0)
  assert_eq(@opt_test.优化测试计数(f, "整数加"), 3)
  // 负步长、body 在 else：条件 iv<=bound 取反为 iv>bound，迭代 3 次。
  let nm = c_build_polarity_loop("else负", 3L, 0L, -1L, @ir.PGreater, false, @ir.I32)
  @opt_test.优化测试校验通过(nm)
  assert_true(unroll_loops_module(nm))
  @opt_test.优化测试校验通过(nm)
  let nf = nm.function_at(@ir.FunctionId::from_int(0))
  assert_eq(compute_loop_info(nf).loops.length(), 0)
  assert_eq(@opt_test.优化测试计数(nf, "整数加"), 3)
  // body 在 else 且初始不进入循环（零次迭代）。
  let zm = c_build_polarity_loop("else零", 3L, 3L, 1L, @ir.PLess, false, @ir.I32)
  @opt_test.优化测试校验通过(zm)
  assert_true(unroll_loops_module(zm))
  @opt_test.优化测试校验通过(zm)
  let zf = zm.function_at(@ir.FunctionId::from_int(0))
  assert_eq(compute_loop_info(zf).loops.length(), 0)
  assert_eq(@opt_test.优化测试计数(zf, "整数加"), 0)
  // body 在 then 且初始进入循环的正例。
  let tm = c_build_polarity_loop("then正", 0L, 3L, 1L, @ir.PLess, true, @ir.I32)
  @opt_test.优化测试校验通过(tm)
  assert_true(unroll_loops_module(tm))
  @opt_test.优化测试校验通过(tm)
  assert_eq(@opt_test.优化测试计数(tm.function_at(@ir.FunctionId::from_int(0)), "整数加"), 3)
}

test "循环展开修复：I64 包含端点溢出保守拒绝" {
  let imin = -0x7FFFFFFFFFFFFFFFL - 1L
  let imax = 0x7FFFFFFFFFFFFFFFL
  let cases = [
    ("包含正端点", imin, imax, 1L, @ir.PLessEqual),
    ("严格正端点", imin, imax, 1L, @ir.PLess),
    ("包含负端点", imax, imin, -1L, @ir.PGreaterEqual),
    ("严格负端点", imax, imin, -1L, @ir.PGreater),
  ]
  for item in cases {
    let (name, initial, bound, step, pred) = item
    let m = c_build_count_loop(name, initial, bound, step, pred, @ir.I64)
    @opt_test.优化测试校验通过(m)
    assert_true(!unroll_loops_module(m))
    @opt_test.优化测试校验通过(m)
    assert_eq(
      compute_loop_info(m.function_at(@ir.FunctionId::from_int(0))).loops.length(),
      1,
    )
  }
}

fn c_build_strength_type_loop(
  name : String,
  ty : @ir.Ty,
  initial : Int64,
  bound : Int64,
  step : Int64,
  factor : Int64,
) -> @ir.Module {
  let b = @ir.new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  b.set_return_type(ty)
  let init = b.new_value(ty)
  b.emit(@ir.instr_const_int(init, initial))
  let limit = b.new_value(ty)
  b.emit(@ir.instr_const_int(limit, bound))
  let fval = b.new_value(ty)
  b.emit(@ir.instr_const_int(fval, factor))
  let acc0 = b.new_value(ty)
  b.emit(@ir.instr_const_int(acc0, 0L))
  let sval = b.new_value(ty)
  b.emit(@ir.instr_const_int(sval, step))
  let h = b.add_block("头")
  let body = b.add_block("体")
  let latch = b.add_block("锁存")
  let exit = b.add_block("出")
  let iv = b.add_block_param(h, ty)
  let acc = b.add_block_param(h, ty)
  b.emit(@ir.instr_jump(h, [init, acc0]))
  b.set_block(h)
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_int_cmp(@ir.PLess, cond, iv, limit))
  b.emit(@ir.instr_cond_jump(cond, body, [], exit, []))
  b.set_block(body)
  let prod = b.new_value(ty)
  b.emit(@ir.instr_int_bin(@ir.IntMul, prod, iv, fval))
  let newacc = b.new_value(ty)
  b.emit(@ir.instr_int_bin(@ir.IntAdd, newacc, acc, prod))
  b.emit(@ir.instr_jump(latch, []))
  b.set_block(latch)
  let next = b.new_value(ty)
  b.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, sval))
  b.emit(@ir.instr_jump(h, [next, newacc]))
  b.set_block(exit)
  b.emit(@ir.instr_return(acc))
  @opt_test.优化测试单函数模块(b.finish())
}

test "强度削减扩展：I8/I16/I64、无符号模回绕与多因子" {
  let types : Array[(@ir.Ty, Int64, Int64)] = [
    (@ir.TInt(@ir.I8, @ir.Signed), 100L, 3L),
    (@ir.TInt(@ir.I16, @ir.Signed), 1000L, 5L),
    (@ir.TInt(@ir.I64, @ir.Signed), 1000L, 7L),
    (@ir.TInt(@ir.I8, @ir.Unsigned), 200L, 17L),
  ]
  for item in types {
    let (ty, bound, factor) = item
    let m = c_build_strength_type_loop("类型强度", ty, 0L, bound, 1L, factor)
    @opt_test.优化测试校验通过(m)
    assert_true(strength_reduce_loops_module(m))
    @opt_test.优化测试校验通过(m)
    let uf = m.function_at(@ir.FunctionId::from_int(0))
    let h_idx = @opt_test.优化测试查找块(uf, "头")
    assert_eq(uf.blocks[h_idx].params.length(), 3)
    assert_true(@ir.ty_equal(uf.value_ty_at(uf.blocks[h_idx].params[2]), ty))
    let mut mul_in_loop = 0
    for block in uf.blocks {
      if block.label != "入口" && block.label != "出" {
        for instr in block.instrs {
          match instr.kind {
            @ir.IntBin(op~, ..) if op == @ir.IntMul =>
              mul_in_loop = mul_in_loop + 1
            _ => ()
          }
        }
      }
    }
    assert_eq(mul_in_loop, 0)
  }
  // 两个不同不变因子的乘法在同一函数内逐次强度削减。
  let b = @ir.new_func_builder("多因子", "sunlot_多因子", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let init = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(init, 0L))
  let limit = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(limit, 10L))
  let f1 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(f1, 3L))
  let f2 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(f2, 5L))
  let acc0 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(acc0, 0L))
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  let h = b.add_block("头")
  let body = b.add_block("体")
  let latch = b.add_block("锁存")
  let exit = b.add_block("出")
  let iv = b.add_block_param(h, @ir.ty_i32())
  let acc = b.add_block_param(h, @ir.ty_i32())
  b.emit(@ir.instr_jump(h, [init, acc0]))
  b.set_block(h)
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_int_cmp(@ir.PLess, cond, iv, limit))
  b.emit(@ir.instr_cond_jump(cond, body, [], exit, []))
  b.set_block(body)
  let p1 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntMul, p1, iv, f1))
  let p2 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntMul, p2, iv, f2))
  let a1 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, a1, acc, p1))
  let newacc = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, newacc, a1, p2))
  b.emit(@ir.instr_jump(latch, []))
  b.set_block(latch)
  let next = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, next, iv, one))
  b.emit(@ir.instr_jump(h, [next, newacc]))
  b.set_block(exit)
  b.emit(@ir.instr_return(acc))
  let mm = @opt_test.优化测试单函数模块(b.finish())
  @opt_test.优化测试校验通过(mm)
  assert_true(strength_reduce_loops_module(mm))
  @opt_test.优化测试校验通过(mm)
  let mf = mm.function_at(@ir.FunctionId::from_int(0))
  let mh = @opt_test.优化测试查找块(mf, "头")
  assert_eq(mf.blocks[mh].params.length(), 4)
  let mut muls = 0
  for block in mf.blocks {
    if block.label != "入口" && block.label != "出" {
      for instr in block.instrs {
        match instr.kind {
          @ir.IntBin(op~, ..) if op == @ir.IntMul => muls = muls + 1
          _ => ()
        }
      }
    }
  }
  assert_eq(muls, 0)
}
