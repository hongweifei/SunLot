/// 常量折叠、复制传播、局部公共子表达式与死代码删除单元测试。

fn assert_verified_module(m : @ir.Module) -> Unit raise {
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

fn single_function_module(func : @ir.Function) -> @ir.Module {
  let m = @ir.new_module("优化遍")
  ignore(m.add_function(func))
  m.with_entry(0)
}

fn find_instr(func : @ir.Function, block_index : Int, instr_index : Int) -> @ir.Instr {
  func.blocks[block_index].instrs[instr_index]
}

test "常量折叠：整数溢出、无符号除法、有符号余数与越界移位" {
  let b = @ir.new_func_builder("整数常量", "sunlot_整数常量", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let max = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(max, 2147483647L))
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  let overflow = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, overflow, max, one))
  let u1 = b.new_value(@ir.ty_u32())
  b.emit(@ir.instr_const_int(u1, 4294967295L))
  let u2 = b.new_value(@ir.ty_u32())
  b.emit(@ir.instr_const_int(u2, 2L))
  let udiv = b.new_value(@ir.ty_u32())
  b.emit(@ir.instr_int_bin(@ir.IntDiv, udiv, u1, u2))
  let neg = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(neg, -5L))
  let two = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(two, 2L))
  let rem = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntRem, rem, neg, two))
  let sh_count = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(sh_count, 33L))
  let shifted = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntShl, shifted, one, sh_count))
  let cmp = b.new_value(@ir.TBool)
  b.emit(@ir.instr_int_cmp(@ir.PGreater, cmp, u1, u2))
  let zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(zero, 0L))
  let div_zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntDiv, div_zero, max, zero))
  let _ = div_zero
  b.emit(@ir.instr_return(overflow))
  let module = single_function_module(b.finish())
  assert_verified_module(module)
  let f = module.functions[0]
  let changed = fold_function(f)
  assert_true(changed)
  assert_verified_module(module)
  let instrs = f.blocks[0].instrs
  let overflow_value = f.blocks[0].instrs[2].result_id()
  let udiv_value = f.blocks[0].instrs[5].result_id()
  let rem_value = f.blocks[0].instrs[8].result_id()
  let shifted_value = f.blocks[0].instrs[10].result_id()
  let cmp_value = f.blocks[0].instrs[11].result_id()
  match find_instr(f, 0, 2).kind {
    @ir.ConstInt(value~, ..) => assert_eq(value, -2147483648L)
    _ => fail("有符号整数加法溢出应折叠为截断常量。")
  }
  let _ = overflow_value
  match find_instr(f, 0, 5).kind {
    @ir.ConstInt(value~, ..) => assert_eq(value, 2147483647L)
    _ => fail("无符号除法应折叠为常量。")
  }
  let _ = udiv_value
  match find_instr(f, 0, 8).kind {
    @ir.ConstInt(value~, ..) => assert_eq(value, -1L)
    _ => fail("有符号余数应折叠为常量。")
  }
  let _ = rem_value
  match find_instr(f, 0, 10).kind {
    @ir.IntBin(op~, ..) => assert_true(op is @ir.IntShl)
    _ => fail("超出位宽的移位不得折叠。")
  }
  let _ = shifted_value
  match find_instr(f, 0, 11).kind {
    @ir.ConstBool(value~, ..) => assert_true(value)
    _ => fail("无符号比较应折叠为真。")
  }
  let _ = cmp_value
  match find_instr(f, 0, 13).kind {
    @ir.IntBin(op~, ..) => assert_true(op is @ir.IntDiv)
    _ => fail("除零必须保留原指令。")
  }
  let _ = instrs
}

test "常量折叠：字符、布尔与浮点边界规则" {
  let b = @ir.new_func_builder("标量常量", "sunlot_标量常量", @ir.CInternal)
  b.set_return_type(@ir.ty_f64())
  let a = b.new_value(@ir.ty_f64())
  b.emit(@ir.instr_const_float(a, 1.5))
  let c = b.new_value(@ir.ty_f64())
  b.emit(@ir.instr_const_float(c, 2.0))
  let sum = b.new_value(@ir.ty_f64())
  b.emit(@ir.instr_float_bin(@ir.FloatAdd, sum, a, c))
  let nan = 0x7FF8000000000000UL.reinterpret_as_double()
  let nanv = b.new_value(@ir.ty_f64())
  b.emit(@ir.instr_const_float(nanv, nan))
  let div = b.new_value(@ir.ty_f64())
  b.emit(@ir.instr_float_bin(@ir.FloatDiv, div, a, nanv))
  let cmp = b.new_value(@ir.TBool)
  b.emit(@ir.instr_float_cmp(@ir.PEqual, cmp, a, nanv))
  let zero = b.new_value(@ir.ty_f64())
  b.emit(@ir.instr_const_float(zero, 0.0))
  let neg_zero = b.new_value(@ir.ty_f64())
  b.emit(@ir.instr_float_neg(neg_zero, zero))
  let flag = b.new_value(@ir.TBool)
  b.emit(@ir.instr_const_bool(flag, true))
  let not_flag = b.new_value(@ir.TBool)
  b.emit(@ir.instr_bool_not(not_flag, flag))
  let code = b.new_value(@ir.TChar)
  b.emit(@ir.instr_const_char(code, 65))
  let int_code = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_convert(@ir.IntCast, int_code, code))
  let doubled = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, doubled, int_code, int_code))
  b.emit(@ir.instr_return(sum))
  let module = single_function_module(b.finish())
  assert_verified_module(module)
  let f = module.functions[0]
  assert_true(fold_function(f))
  assert_verified_module(module)
  match find_instr(f, 0, 2).kind {
    @ir.ConstFloat(value~, ..) => assert_eq(value, 3.5)
    _ => fail("有限浮点加法应折叠。")
  }
  match find_instr(f, 0, 4).kind {
    @ir.FloatBin(..) => ()
    _ => fail("含 NaN 的浮点除法不得折叠。")
  }
  match find_instr(f, 0, 5).kind {
    @ir.FloatCmp(..) => ()
    _ => fail("含 NaN 的浮点比较不得折叠。")
  }
  match find_instr(f, 0, 7).kind {
    @ir.FloatNeg(..) => ()
    _ => fail("零值取负不得折叠为破坏符号零的常量。")
  }
  match find_instr(f, 0, 9).kind {
    @ir.ConstBool(value~, ..) => assert_true(!value)
    _ => fail("布尔非应折叠。")
  }
  let char_result_index = 12
  match find_instr(f, 0, char_result_index).kind {
    @ir.ConstInt(value~, ..) => assert_eq(value, 130L)
    _ => fail("字符转整数与整数加法应折叠。")
  }
}

test "常量传播：块参数与槽位并可物化入口常量" {
  let b = @ir.new_func_builder("块常量", "sunlot_块常量", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let v = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(v, 2L))
  let target = b.add_block("目标")
  let p = b.add_block_param(target, @ir.ty_i32())
  b.emit(@ir.instr_jump(target, [v]))
  b.set_block(target)
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, p, p))
  b.emit(@ir.instr_return(sum))
  let m1 = single_function_module(b.finish())
  assert_verified_module(m1)
  let f1 = m1.functions[0]
  assert_true(fold_function(f1))
  assert_verified_module(m1)
  let sum_index = f1.blocks[1].instrs.length() - 2
  match find_instr(f1, 1, sum_index).kind {
    @ir.ConstInt(value~, ..) => assert_eq(value, 4L)
    _ => fail("块参数常量传播后加法应折叠。")
  }

  let b2 = @ir.new_func_builder("块返回", "sunlot_块返回", @ir.CInternal)
  b2.set_return_type(@ir.ty_i32())
  let v2 = b2.new_value(@ir.ty_i32())
  b2.emit(@ir.instr_const_int(v2, 9L))
  let target2 = b2.add_block("目标")
  let p2 = b2.add_block_param(target2, @ir.ty_i32())
  b2.emit(@ir.instr_jump(target2, [v2]))
  b2.set_block(target2)
  b2.emit(@ir.instr_return(p2))
  let m2 = single_function_module(b2.finish())
  assert_verified_module(m2)
  let f2 = m2.functions[0]
  assert_true(fold_function(f2))
  assert_verified_module(m2)
  let last = f2.blocks[1].instrs[f2.blocks[1].instrs.length() - 1]
  match last.kind {
    @ir.Return(value~) => match value {
      Some(found) => match f2.blocks[0].instrs[0].kind {
        @ir.ConstInt(value~, ..) =>
          if found == v2 {
            assert_eq(value, 9L)
          } else {
            // 物化常量定义在入口块首，返回必须引用该常量值。
            let mut matched = false
            for instr in f2.blocks[0].instrs {
              if instr.result_id() == found {
                match instr.kind {
                  @ir.ConstInt(value~, ..) =>
                    if value == 9L {
                      matched = true
                    }
                  _ => ()
                }
              }
            }
            assert_true(matched)
          }
        _ => fail("入口常量应保留。")
      }
      None => fail("返回块参数常量传播后应携带实参。")
    }
    _ => fail("目标块应以返回结束。")
  }

  let b3 = @ir.new_func_builder("槽常量", "sunlot_槽常量", @ir.CInternal)
  b3.set_return_type(@ir.ty_i32())
  let slot = b3.add_slot("常量槽", @ir.ty_i32(), true, false)
  let v3 = b3.new_value(@ir.ty_i32())
  b3.emit(@ir.instr_const_int(v3, 7L))
  b3.emit(@ir.instr_slot_write(slot, v3))
  let r = b3.new_value(@ir.ty_i32())
  b3.emit(@ir.instr_slot_read(r, slot))
  let sum3 = b3.new_value(@ir.ty_i32())
  b3.emit(@ir.instr_int_bin(@ir.IntAdd, sum3, r, r))
  b3.emit(@ir.instr_return(sum3))
  let m3 = single_function_module(b3.finish())
  assert_verified_module(m3)
  let f3 = m3.functions[0]
  assert_true(fold_function(f3))
  assert_verified_module(m3)
  match find_instr(f3, 0, 2).kind {
    @ir.ConstInt(value~, ..) => assert_eq(value, 7L)
    _ => fail("只读同值槽位读取应传播为常量。")
  }
  match find_instr(f3, 0, 3).kind {
    @ir.ConstInt(value~, ..) => assert_eq(value, 14L)
    _ => fail("槽位常量传播后下游加法应折叠。")
  }

  let b4 = @ir.new_func_builder("取地址槽", "sunlot_取地址槽", @ir.CInternal)
  b4.set_return_type(@ir.ty_i32())
  let slot4 = b4.add_slot("地址槽", @ir.ty_i32(), true, false)
  let v4 = b4.new_value(@ir.ty_i32())
  b4.emit(@ir.instr_const_int(v4, 5L))
  b4.emit(@ir.instr_slot_write(slot4, v4))
  let addr = b4.new_value(@ir.TRawPtr)
  b4.emit(@ir.instr_slot_addr(addr, slot4))
  let r4 = b4.new_value(@ir.ty_i32())
  b4.emit(@ir.instr_slot_read(r4, slot4))
  let sum4 = b4.new_value(@ir.ty_i32())
  b4.emit(@ir.instr_int_bin(@ir.IntAdd, sum4, r4, r4))
  b4.emit(@ir.instr_return(sum4))
  let m4 = single_function_module(b4.finish())
  assert_verified_module(m4)
  let f4 = m4.functions[0]
  // 槽位可被间接改写，不得常量传播。
  let _ = fold_function(f4)
  assert_verified_module(m4)
  match find_instr(f4, 0, 4).kind {
    @ir.IntBin(..) => ()
    _ => fail("取地址槽位读取不得传播为常量。")
  }

  let b5 = @ir.new_func_builder("多写槽", "sunlot_多写槽", @ir.CInternal)
  b5.set_return_type(@ir.ty_i32())
  let slot5 = b5.add_slot("多写槽", @ir.ty_i32(), true, false)
  let va = b5.new_value(@ir.ty_i32())
  b5.emit(@ir.instr_const_int(va, 1L))
  let vb = b5.new_value(@ir.ty_i32())
  b5.emit(@ir.instr_const_int(vb, 2L))
  b5.emit(@ir.instr_slot_write(slot5, va))
  b5.emit(@ir.instr_slot_write(slot5, vb))
  let r5 = b5.new_value(@ir.ty_i32())
  b5.emit(@ir.instr_slot_read(r5, slot5))
  let sum5 = b5.new_value(@ir.ty_i32())
  b5.emit(@ir.instr_int_bin(@ir.IntAdd, sum5, r5, r5))
  b5.emit(@ir.instr_return(sum5))
  let m5 = single_function_module(b5.finish())
  assert_verified_module(m5)
  let f5 = m5.functions[0]
  let _ = fold_function(f5)
  assert_verified_module(m5)
  match find_instr(f5, 0, 5).kind {
    @ir.IntBin(..) => ()
    _ => fail("多值写入槽位读取不得传播为常量。")
  }
}

test "复制传播、代数恒等式与槽位/块参数副本" {
  let b = @ir.new_func_builder("恒等式", "sunlot_恒等式", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let param = b.add_param("值", @ir.ty_i32())
  let x = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(x, param))
  let zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(zero, 0L))
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  let add_zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, add_zero, x, zero))
  let mul_one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntMul, mul_one, x, one))
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, add_zero, mul_one))
  let slot = b.add_slot("复制槽", @ir.ty_i32(), true, false)
  b.emit(@ir.instr_slot_write(slot, sum))
  let read = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(read, slot))
  b.emit(@ir.instr_return(read))
  let module = single_function_module(b.finish())
  assert_verified_module(module)
  let f = module.functions[0]
  assert_true(simplify_values_function(f))
  assert_verified_module(module)
  match find_instr(f, 0, 5).kind {
    @ir.IntBin(lhs~, rhs~, ..) => {
      assert_eq(lhs, x)
      assert_eq(rhs, x)
    }
    _ => fail("恒等式传播后求和应直接使用源值。")
  }
  match find_instr(f, 0, 8).kind {
    @ir.Return(value~) => match value {
      Some(found) => assert_eq(found, sum)
      None => fail("返回应携带槽位副本源值。")
    }
    _ => fail("函数应以返回结束。")
  }

  let b2 = @ir.new_func_builder("块副本", "sunlot_块副本", @ir.CInternal)
  b2.set_return_type(@ir.ty_i32())
  let v = b2.new_value(@ir.ty_i32())
  b2.emit(@ir.instr_const_int(v, 5L))
  let target = b2.add_block("目标")
  let p = b2.add_block_param(target, @ir.ty_i32())
  b2.emit(@ir.instr_jump(target, [v]))
  b2.set_block(target)
  let sum2 = b2.new_value(@ir.ty_i32())
  b2.emit(@ir.instr_int_bin(@ir.IntAdd, sum2, p, p))
  b2.emit(@ir.instr_return(sum2))
  let m2 = single_function_module(b2.finish())
  assert_verified_module(m2)
  let f2 = m2.functions[0]
  assert_true(simplify_values_function(f2))
  assert_verified_module(m2)
  match find_instr(f2, 1, 0).kind {
    @ir.IntBin(lhs~, rhs~, ..) => {
      assert_eq(lhs, v)
      assert_eq(rhs, v)
    }
    _ => fail("块参数副本应传播到使用处。")
  }

  let b3 = @ir.new_func_builder("布尔副本", "sunlot_布尔副本", @ir.CInternal)
  b3.set_return_type(@ir.TBool)
  let cond = b3.add_param("条件", @ir.TBool)
  let cv = b3.new_value(@ir.TBool)
  b3.emit(@ir.instr_slot_read(cv, cond))
  let n1 = b3.new_value(@ir.TBool)
  b3.emit(@ir.instr_bool_not(n1, cv))
  let n2 = b3.new_value(@ir.TBool)
  b3.emit(@ir.instr_bool_not(n2, n1))
  b3.emit(@ir.instr_return(n2))
  let m3 = single_function_module(b3.finish())
  assert_verified_module(m3)
  let f3 = m3.functions[0]
  assert_true(simplify_values_function(f3))
  assert_verified_module(m3)
  match find_instr(f3, 0, 3).kind {
    @ir.Return(value~) => match value {
      Some(found) => assert_eq(found, cv)
      None => fail("双布尔非应传播为原值。")
    }
    _ => fail("函数应以返回结束。")
  }
}

test "局部公共子表达式：同块复用首定义且保留副作用" {
  let b = @ir.new_func_builder("公共式", "sunlot_公共式", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let p = b.add_param("甲", @ir.ty_i32())
  let q = b.add_param("乙", @ir.ty_i32())
  let x = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(x, p))
  let y = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(y, q))
  let first = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, first, x, y))
  let dup = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, dup, x, y))
  let sum = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, sum, first, dup))
  let addr = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_addr_of(addr, p))
  let load1 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_mem_load(load1, addr, @ir.W32, true))
  let load2 = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_mem_load(load2, addr, @ir.W32, true))
  let final = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, final, sum, load2))
  b.emit(@ir.instr_return(final))
  let module = single_function_module(b.finish())
  assert_verified_module(module)
  let f = module.functions[0]
  assert_true(eliminate_cse_module(module))
  assert_verified_module(module)
  match find_instr(f, 0, 4).kind {
    @ir.IntBin(lhs~, rhs~, ..) => {
      assert_eq(lhs, first)
      assert_eq(rhs, first)
    }
    _ => fail("重复整数加法应复用首定义。")
  }
  // 内存装载不得被公共子表达式合并。
  match find_instr(f, 0, 7).kind {
    @ir.MemLoad(..) => ()
    _ => fail("内存装载不得被公共子表达式消除。")
  }
}

test "死代码删除：纯计算、陷阱、内存与死分支" {
  let b = @ir.new_func_builder("死代码", "sunlot_死代码", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let p = b.add_param("地址", @ir.TRawPtr)
  let addr = b.new_value(@ir.TRawPtr)
  b.emit(@ir.instr_slot_read(addr, p))
  let one = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(one, 1L))
  let two = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(two, 2L))
  let dead = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntMul, dead, one, two))
  let load = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_mem_load(load, addr, @ir.W32, true))
  let zero = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(zero, 0L))
  let div = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntDiv, div, one, zero))
  let cond = b.new_value(@ir.TBool)
  b.emit(@ir.instr_const_bool(cond, true))
  let then_block = b.add_block("真")
  let else_block = b.add_block("假")
  b.emit(@ir.instr_cond_jump(cond, then_block, [], else_block, []))
  b.set_block(then_block)
  let keep = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(keep, 3L))
  b.emit(@ir.instr_return(keep))
  b.set_block(else_block)
  let dead_side = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(dead_side, 4L))
  b.emit(@ir.instr_return(dead_side))
  let module = single_function_module(b.finish())
  assert_verified_module(module)
  let f = module.functions[0]
  assert_true(eliminate_dead_function(f))
  assert_verified_module(module)
  let instrs = f.blocks[0].instrs
  let mut has_mul = false
  let mut has_load = false
  let mut has_div = false
  for instr in instrs {
    match instr.kind {
      @ir.IntBin(op~, ..) => {
        if op is @ir.IntMul {
          has_mul = true
        }
        if op is @ir.IntDiv {
          has_div = true
        }
      }
      @ir.MemLoad(..) => has_load = true
      _ => ()
    }
  }
  assert_true(!has_mul)
  assert_true(has_load)
  assert_true(has_div)
  assert_eq(f.blocks.length(), 2)
  match instrs[instrs.length() - 1].kind {
    @ir.Jump(..) => ()
    _ => fail("恒真分支应改为直接跳转。")
  }
}

test "死代码删除：安全点表随指令删除重编号" {
  let b = @ir.new_func_builder("安全点重排", "sunlot_安全点重排", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let dead = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(dead, 1L))
  let live = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(live, 2L))
  b.emit(@ir.instr_safepoint(@ir.SafepointKind::Call, []))
  let extra = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_int_bin(@ir.IntAdd, extra, live, live))
  b.emit(@ir.instr_return(extra))
  let mut func = b.finish()
  func = {
    ..func,
    safepoints: [{
      block: 0,
      instr_index: 2,
      kind: @ir.SafepointKind::Call,
      live_slots: [],
    }],
  }
  let module = single_function_module(func)
  assert_verified_module(module)
  assert_true(eliminate_dead_function(module.functions[0]))
  assert_verified_module(module)
  // 删除首个无用常量后，安全点从指令 2 移到指令 1。
  assert_eq(module.functions[0].safepoints.length(), 1)
  assert_eq(module.functions[0].safepoints[0].instr_index, 1)
}

test "死代码删除：未读取局部槽位写入被删除而根槽位保留" {
  let b = @ir.new_func_builder("槽写入", "sunlot_槽写入", @ir.CInternal)
  b.set_return_type(@ir.ty_i32())
  let dead_slot = b.add_slot("死槽", @ir.ty_i32(), true, false)
  let live_slot = b.add_slot("活槽", @ir.ty_i32(), true, false)
  let root_slot = b.add_slot("根槽", @ir.TText, true, false)
  let dead_v = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(dead_v, 1L))
  b.emit(@ir.instr_slot_write(dead_slot, dead_v))
  let live_v = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_const_int(live_v, 2L))
  b.emit(@ir.instr_slot_write(live_slot, live_v))
  let text = b.new_value(@ir.TText)
  b.emit(@ir.instr_const_text(text, 0))
  b.emit(@ir.instr_slot_write(root_slot, text))
  let read = b.new_value(@ir.ty_i32())
  b.emit(@ir.instr_slot_read(read, live_slot))
  b.emit(@ir.instr_return(read))
  let m = @ir.new_module("槽死写")
  let _ = m.add_constant(@ir.CText("保留"))
  ignore(m.add_function(b.finish()))
  let module = m.with_entry(0)
  assert_verified_module(module)
  assert_true(eliminate_dead_function(module.functions[0]))
  assert_verified_module(module)
  let mut has_dead = false
  let mut has_live = false
  let mut has_root = false
  for instr in module.functions[0].blocks[0].instrs {
    match instr.kind {
      @ir.SlotWrite(slot~, ..) => {
        if slot == dead_slot {
          has_dead = true
        }
        if slot == live_slot {
          has_live = true
        }
        if slot == root_slot {
          has_root = true
        }
      }
      _ => ()
    }
  }
  assert_true(!has_dead)
  assert_true(has_live)
  assert_true(has_root)
}
