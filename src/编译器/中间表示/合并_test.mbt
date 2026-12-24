/// 模块符号索引与索引化合并测试。

fn merge_const_func(name : String, symbol : String) -> Function {
  let b = new_func_builder(name, symbol, CInternal)
  b.set_return_type(ty_i32())
  let v = b.new_value(ty_i32())
  b.emit(instr_const_int(v, 1L))
  b.emit(instr_return(v))
  b.finish()
}

fn merge_test_global(name : String) -> Global {
  {
    name,
    ty: ty_i32(),
    mutable: true,
    root: false,
    has_init: true,
    init_int: 0L,
    line: 1,
    col: 1,
  }
}

test "模块索引：名称、符号与常量内容查找且直接改写后可重建" {
  let m = new_module("索引模块")
  let f0 = m.add_function(merge_const_func("甲", "sunlot_甲"))
  let f1 = m.add_function(merge_const_func("乙", "sunlot_乙"))
  assert_eq(m.find_function("乙"), f1)
  assert_eq(m.find_function_by_symbol("sunlot_甲"), f0)
  assert_eq(m.find_function("不存在"), -1)
  let g0 = m.add_global(merge_test_global("全局甲"))
  assert_eq(m.find_global("全局甲"), g0)
  let t0 = m.add_type(struct_type_desc(
    default_target_layout(), 7, "记录甲", [
      { name: "字段", ty: ty_i32(), mutable: false },
    ], "测试",
  ))
  assert_true(m.find_type_by_name("记录甲") == t0)
  assert_true(m.find_type(t0) is Some(_))
  let c0 = m.add_constant(CText("同样"))
  assert_eq(m.add_constant(CText("同样")), c0)
  assert_eq(m.find_constant(CText("同样")), c0)
  let c1 = m.add_constant(CBytes(Bytes::from_array([b'\x01', b'\x02'])))
  assert_eq(m.add_constant(CBytes(Bytes::from_array([b'\x01', b'\x02']))), c1)
  assert_eq(m.find_constant(CBytes(Bytes::from_array([b'\x01', b'\x02']))), c1)
  assert_eq(m.find_constant(CText("不同")), -1)
  assert_true(m.symbol_table_issues().length() == 0)

  let extra = merge_const_func("丙", "sunlot_丙")
  m.functions.push(extra)
  assert_true(m.symbol_table_issues().length() > 0)
  m.rebuild_symbols()
  assert_true(m.symbol_table_issues().length() == 0)
  assert_eq(m.find_function("丙"), 2)
}

test "模块合并：重复声明与符号冲突返回诊断" {
  let base = new_module("基础")
  ignore(base.add_function(merge_const_func("甲", "sunlot_甲")))

  let duplicate = new_module("重名")
  ignore(duplicate.add_function(merge_const_func("甲", "sunlot_甲一")))
  ignore(duplicate.add_function(merge_const_func("甲", "sunlot_甲二")))
  match 合并模块(base, duplicate) {
    Err(message) => assert_true(message.contains("重复"))
    Ok(_) => fail("同模块重复函数名应被拒绝")
  }

  let symbol_mismatch = new_module("符号不一致")
  ignore(symbol_mismatch.add_function(merge_const_func("甲", "sunlot_另一种")))
  match 合并模块(base, symbol_mismatch) {
    Err(message) => assert_true(message.contains("符号冲突"))
    Ok(_) => fail("同名函数符号不一致应被拒绝")
  }

  let symbol_collision = new_module("符号占用")
  ignore(symbol_collision.add_function(merge_const_func("乙", "sunlot_甲")))
  match 合并模块(base, symbol_collision) {
    Err(message) => assert_true(message.contains("符号冲突"))
    Ok(_) => fail("跨函数符号占用应被拒绝")
  }

  let duplicate_global = new_module("全局重名")
  ignore(duplicate_global.add_global(merge_test_global("全局")))
  ignore(duplicate_global.add_global(merge_test_global("全局")))
  match 合并模块(base, duplicate_global) {
    Err(message) => assert_true(message.contains("重复"))
    Ok(_) => fail("同模块重复全局名应被拒绝")
  }
}

test "模块合并：前向递归类型、表和指令重映射与确定性" {
  let base = new_module("基础")
  let base_const = base.add_constant(CText("基础常量"))
  let _ = base_const
  let base_global = base.add_global(merge_test_global("基础全局"))
  let _ = base_global
  ignore(base.add_function(merge_const_func("基础函数", "sunlot_基础函数")))

  let extra = new_module("附加")
  ignore(extra.add_type(struct_type_desc(
    default_target_layout(), 10, "甲", [
      { name: "乙字段", ty: TStruct(20), mutable: false },
    ], "附加",
  )))
  ignore(extra.add_type(struct_type_desc(
    default_target_layout(), 20, "乙", [
      { name: "甲字段", ty: TStruct(10), mutable: false },
    ], "附加",
  )))
  let const_index = extra.add_constant(CText("附加文本"))
  let global_index = extra.add_global(merge_test_global("附加全局"))
  let cleanup_b = new_func_builder("清理动作", "sunlot_清理动作", CInternal)
  cleanup_b.set_return_type(ty_i32())
  let cleanup_val = cleanup_b.new_value(ty_i32())
  cleanup_b.emit(instr_const_int(cleanup_val, 3L))
  cleanup_b.emit(instr_return(cleanup_val))
  let cleanup_index = extra.add_function(cleanup_b.finish())

  let callee_b = new_func_builder("被调", "sunlot_被调", CInternal)
  callee_b.set_return_type(ty_i32())
  let callee_val = callee_b.new_value(ty_i32())
  callee_b.emit(instr_const_int(callee_val, 4L))
  callee_b.emit(instr_return(callee_val))
  let callee_index = extra.add_function(callee_b.finish())

  let caller_b = new_func_builder("调用者", "sunlot_调用者", CInternal)
  caller_b.set_return_type(ty_i32())
  let text_value = caller_b.new_value(TText)
  caller_b.emit(instr_const_text(text_value, const_index))
  let global_value = caller_b.new_value(ty_i32())
  caller_b.emit(instr_get_global(global_value, global_index))
  let call_value = caller_b.new_value(ty_i32())
  caller_b.emit(instr_call(callee_index, [], call_value))
  caller_b.emit(instr_cleanup_push(CleanupId::from_int(0)))
  caller_b.emit(instr_cleanup_pop())
  caller_b.emit(instr_return(call_value))
  let caller_func = {
    ..caller_b.finish(),
    cleanups: [{ func_index: cleanup_index, args: [], line: 0, col: 0 }],
    slots: [
      { id: 0, name: "结构槽", ty: TStruct(10), mutable: true, root: true, is_param: false, line: 0, col: 0 },
    ],
  }
  ignore(extra.add_function(caller_func))

  let first = match 合并模块(base, extra) {
    Ok(value) => value
    Err(message) => fail("合并失败：" + message)
  }
  let second = match 合并模块(base, extra) {
    Ok(value) => value
    Err(message) => fail("重复合并失败：" + message)
  }
  assert_eq(dump_module(first), dump_module(second))
  assert_eq(first.types.length(), 2)
  let mapped_a = first.find_type_by_name("甲")
  let mapped_b = first.find_type_by_name("乙")
  assert_true(mapped_a.is_valid())
  assert_true(mapped_b.is_valid())
  let desc_a = match first.find_type(mapped_a) {
    Some(desc) => desc
    None => abort("缺少类型甲")
  }
  let desc_b = match first.find_type(mapped_b) {
    Some(desc) => desc
    None => abort("缺少类型乙")
  }
  assert_true(desc_a.fields[0].ty is TStruct(id) && id == mapped_b)
  assert_true(desc_b.fields[0].ty is TStruct(id) && id == mapped_a)
  let caller = first.functions[3]
  let mut found_const = false
  let mut found_global = false
  let mut found_call = false
  for instr in caller.blocks[0].instrs {
    match instr.kind {
      ConstText(index~, ..) =>
        if index == 1 {
          found_const = true
        }
      GetGlobal(global~, ..) =>
        if global == 1 {
          found_global = true
        }
      Call(func~, ..) =>
        if func == 2 {
          found_call = true
        }
      _ => ()
    }
  }
  assert_true(found_const)
  assert_true(found_global)
  assert_true(found_call)
  assert_eq(caller.cleanups[0].func_index, 1)
  assert_true(caller.slots[0].ty is TStruct(id) && id == mapped_a)
  assert_true(first.symbol_table_issues().length() == 0)
}

test "模块合并：规模化合成模块保持索引确定与可查找" {
  let base = new_module("规模基础")
  let extra = new_module("规模附加")
  let function_count = 256
  let constant_count = 256
  let global_count = 64
  for i in 0..<constant_count {
    ignore(extra.add_constant(CText("常量" + i.to_string())))
  }
  for i in 0..<global_count {
    ignore(extra.add_global(merge_test_global("全局" + i.to_string())))
  }
  for i in 0..<64 {
    ignore(extra.add_type(struct_type_desc(
      default_target_layout(), TypeId::from_int(i),
      "类型" + i.to_string(), [], "规模",
    )))
  }
  for i in 0..<function_count {
    ignore(extra.add_function(merge_const_func(
      "函数" + i.to_string(), "sunlot_规模_" + i.to_string(),
    )))
  }
  let merged = match 合并模块(base, extra) {
    Ok(value) => value
    Err(message) => fail("规模化合并失败：" + message)
  }
  assert_eq(merged.functions.length(), function_count)
  assert_eq(merged.constants.length(), constant_count)
  assert_eq(merged.globals.length(), global_count)
  assert_eq(merged.types.length(), 64)
  assert_eq(merged.find_function("函数255").to_int(), 255)
  assert_eq(merged.find_function_by_symbol("sunlot_规模_128").to_int(), 128)
  assert_eq(merged.find_global("全局63").to_int(), 63)
  assert_true(merged.find_type_by_name("类型63").to_int() == 63)
  assert_true(merged.symbol_table_issues().length() == 0)
  let second = match 合并模块(base, extra) {
    Ok(value) => value
    Err(message) => fail("规模化重复合并失败：" + message)
  }
  assert_eq(dump_module(merged), dump_module(second))
}

test "模块合并：类型重复与输入索引过期被拒绝" {
  let extra = new_module("类型重名")
  ignore(extra.add_type(struct_type_desc(
    default_target_layout(), 1, "甲", [], "测试",
  )))
  ignore(extra.add_type(struct_type_desc(
    default_target_layout(), 2, "甲", [], "测试",
  )))
  match 合并模块(new_module("基础"), extra) {
    Err(message) => assert_true(message.contains("重复"))
    Ok(_) => fail("重复类型名应被拒绝")
  }

  let stale = new_module("过期索引")
  ignore(stale.add_function(merge_const_func("甲", "sunlot_甲")))
  stale.functions[0] = {
    ..stale.functions[0],
    name: "改名",
  }
  match 合并模块(stale, new_module("附加")) {
    Err(message) => assert_true(message.contains("索引不一致"))
    Ok(_) => fail("过期模块索引应被拒绝")
  }
}

test "模块合并：入口、初始化与导出按强类型函数编号重映射" {
  let base = new_module("基础")
  ignore(base.add_function(merge_const_func("基础函数", "sunlot_基础函数")))
  let extra = new_module("附加")
  let init_id = extra.add_function(merge_const_func("初始化", "sunlot_初始化"))
  let export_id = extra.add_function(merge_const_func("导出", "sunlot_导出"))
  let entry_id = extra.add_function(merge_const_func("程序入口", "sunlot_程序入口"))
  let export_item : Export = { name: "导出", func: export_id }
  let extra_module = extra
    .with_initializers([init_id])
    .with_exports([export_item])
    .with_entry(entry_id)
  let merged = match 合并模块(base, extra_module) {
    Ok(value) => value
    Err(message) => fail("合并失败：" + message)
  }
  assert_eq(merged.functions.length(), 4)
  assert_eq(merged.entry_func.to_int(), 3)
  assert_eq(merged.initializers[0].to_int(), 1)
  assert_eq(merged.exports[0].func.to_int(), 2)
  assert_eq(merged.function_at(merged.entry_func).name, "程序入口")
  assert_eq(merged.function_at(merged.initializers[0]).name, "初始化")
  assert_eq(merged.function_at(merged.exports[0].func).name, "导出")
  assert_true(merged.symbol_table_issues().length() == 0)
}


test "模块索引：重命名与替换函数同步更新索引且可登记入口表项" {
  let m = new_module("变更接口")
  let f0 = m.add_function(merge_const_func("甲", "sunlot_甲"))
  let f1 = m.add_function(merge_const_func("乙", "sunlot_乙"))
  m.rename_function(f1, "乙改", "sunlot_乙改")
  assert_true(!m.find_function("乙").is_valid())
  assert_eq(m.find_function("乙改"), f1)
  assert_eq(m.find_function_by_symbol("sunlot_乙改"), f1)
  assert_true(m.symbol_table_issues().length() == 0)

  m.replace_function(f1, { ..m.function_at(f1), name: "丙", symbol: "sunlot_丙" })
  assert_true(!m.find_function("乙改").is_valid())
  assert_eq(m.find_function("丙"), f1)
  assert_eq(m.find_function_by_symbol("sunlot_丙"), f1)
  assert_true(m.symbol_table_issues().length() == 0)

  m.add_initializer(f0)
  m.add_export({ name: "对外", func: f1 })
  m.set_entry_function(f0)
  assert_eq(m.initializers[0], f0)
  assert_eq(m.exports[0].func, f1)
  assert_eq(m.entry_func, f0)
}


test "模块索引：替换类型描述同步类型名与编号索引" {
  let m = new_module("类型替换")
  let id = m.add_type(struct_type_desc(
    default_target_layout(), 7, "旧记录", [
      { name: "旧字段", ty: ty_i32(), mutable: false },
    ], "测试",
  ))
  let desc = struct_type_desc(
    default_target_layout(), 7, "新记录", [
      { name: "新字段", ty: ty_i64(), mutable: true },
    ], "测试",
  )
  m.replace_type(id, desc)
  assert_true(m.symbol_table_issues().length() == 0)
  assert_eq(m.find_type_by_name("新记录"), id)
  assert_true(!m.find_type_by_name("旧记录").is_valid())
  match m.find_type(id) {
    Some(found) => {
      assert_eq(found.name, "新记录")
      assert_eq(found.fields[0].name, "新字段")
    }
    None => fail("替换后的类型应可按编号找到。")
  }
}
