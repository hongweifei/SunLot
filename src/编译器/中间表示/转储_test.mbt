/// 中间表示文本转储测试：覆盖完整字段、筛选与确定性。

fn build_dump_module() -> Module {
  let m = new_module("转储测试")
  ignore(m.add_type(struct_type_desc(default_target_layout(), 1, "记录", [
    { name: "文本", ty: TText, mutable: true },
    { name: "计数", ty: ty_i32(), mutable: false },
  ], "测试模块")))
  ignore(m.add_type(enum_type_desc(default_target_layout(), 2, "选项", [
    { name: "无", tag: 0, payload: [] },
    { name: "有", tag: 1, payload: [ty_i32(), ty_f64()] },
  ], "测试模块")))
  ignore(m.add_type(error_type_desc(
    default_target_layout(), 3, "我的错误", [], "测试模块",
  )))
  ignore(m.add_global({
    name: "共享文本",
    ty: TText,
    mutable: false,
    root: true,
    has_init: false,
    init_int: 0L,
    line: 1,
    col: 2,
  }))
  ignore(m.add_global({
    name: "计数全局",
    ty: ty_i64(),
    mutable: true,
    root: false,
    has_init: true,
    init_int: 42L,
    line: 3,
    col: 4,
  }))
  ignore(m.add_global({
    name: "回调",
    ty: TFunc([ty_i32()], ty_i32(), [3]),
    mutable: false,
    root: true,
    has_init: false,
    init_int: 0L,
    line: 0,
    col: 0,
  }))
  ignore(m.add_global({
    name: "结果",
    ty: TErrorResult(ty_i32(), [2, 3]),
    mutable: false,
    root: true,
    has_init: false,
    init_int: 0L,
    line: 0,
    col: 0,
  }))
  let text_index = m.add_constant(CText("甲\"乙\n"))
  ignore(m.add_constant(CBytes(Bytes::from_array([
    b'\x01', b'\x00', b'\x7F', b'\xFF',
  ]))))
  ignore(m.add_constant(CTable([
    ("键\"一", "值\n一"),
    ("键二", "值二"),
  ])))
  ignore(m.add_external({
    name: "外部函数",
    library: "",
    symbol: "ext_sym",
    params: [ty_i32(), TText],
    ret_ty: ty_i64(),
    conv: CExternal,
    is_syscall: false,
  }))
  ignore(m.add_external({
    name: "系统调用",
    library: "",
    symbol: "__syscall",
    params: [ty_u64()],
    ret_ty: ty_u64(),
    conv: CSyscall,
    is_syscall: true,
  }))
  let b = new_func_builder("核心", "sunlot_核心", CInternal)
  let param_slot = b.add_param("输入", ty_i32())
  b.set_return_type(ty_i32())
  let local_slot = b.add_slot("局部", TText, true, false)
  b.func.slots[local_slot.to_int()] = { ..b.func.slots[local_slot.to_int()], line: 2, col: 3 }
  let then_block = b.add_block("真分支")
  let else_block = b.add_block("假分支")
  let bp = b.add_block_param(then_block, ty_i32())
  let v_int = b.new_value(ty_i32())
  let v_float = b.new_value(ty_f64())
  let v_bool = b.new_value(TBool)
  let v_char = b.new_value(TChar)
  let v_text = b.new_value(TText)
  let v_load = b.new_value(TInt(I16, Unsigned))
  let v_cmp = b.new_value(TBool)
  let v_global = b.new_value(TRawPtr)
  let v_func = b.new_value(TFunc([ty_i32()], ty_i32(), [3]))
  let v_external = b.new_value(ty_i64())
  let v_struct = b.new_value(TText)
  let v_alloc = b.new_value(TStruct(1))
  let v_prim = b.new_value(ty_i64())
  let v_slot = b.new_value(ty_i32())
  b.set_block(0)
  b.emit({ ..instr_const_int(v_int, 7L), pos: { line: 11, col: 12 } })
  b.emit(instr_const_float(v_float, 1.5))
  b.emit(instr_const_bool(v_bool, true))
  b.emit(instr_const_char(v_char, 20013))
  b.emit(instr_const_text(v_text, text_index))
  b.emit(instr_slot_read(v_slot, param_slot))
  b.emit(instr_slot_write(param_slot, v_int))
  b.emit(instr_mem_load(v_load, v_int, W16, false))
  b.emit(instr_int_cmp(PLess, v_cmp, v_int, v_slot))
  b.emit(instr_global_addr(v_global, 1))
  b.emit(instr_func_addr(v_func, 0))
  b.emit(instr_call_external(1, [v_int, v_text], v_external))
  b.emit(instr_struct_get(v_struct, v_text, 1))
  b.emit(instr_alloc(v_alloc, 1))
  b.emit(instr_platform_prim(v_prim, PlatformPrimitive::MonotonicNanoseconds, 0, [v_int]))
  b.emit(instr_safepoint(SafepointKind::Call, [0, 1]))
  b.emit(instr_cleanup_push(CleanupId::from_int(0)))
  b.emit(instr_cleanup_pop())
  b.emit(instr_cond_jump(v_cmp, then_block, [bp], else_block, [v_int]))
  b.set_block(then_block)
  b.emit(instr_jump(else_block, [v_int]))
  b.set_block(else_block)
  b.emit(instr_return(v_int))
  let mut func0 = b.finish()
  func0 = {
    ..func0,
    is_value: false,
    is_main: false,
    is_init: true,
    is_external: false,
    is_syscall_bridge: false,
    is_platform: true,
    is_runtime: false,
    inline_hint: true,
    root_frame: true,
    frame_size: 32,
    root_frame_offset: 8,
    error_types: [3],
    safepoints: [{ block: 0, instr_index: 15, kind: SafepointKind::Call, live_slots: [0, 1] }],
    cleanups: [{ func_index: 0, args: [v_int], line: 7, col: 8 }],
    file: "源.sun",
    line: 5,
    col: 6,
  }
  let b2 = new_func_builder("辅助", "sunlot_辅助", CExternal)
  b2.set_return_type(TUnit)
  b2.emit(instr_return_unit())
  let mut func1 = b2.finish()
  func1 = {
    ..func1,
    is_value: true,
    is_main: true,
    is_external: true,
    is_syscall_bridge: true,
    is_runtime: true,
  }
  ignore(m.add_function(func0))
  ignore(m.add_function(func1))
  let export_item : Export = { name: "对外", func: 0 }
  m
    .with_source_file("示例.sun")
    .with_entry(0)
    .with_exports([export_item])
    .with_initializers([1])
}

test "转储：模块表、函数结构与指令完整且确定" {
  let m = build_dump_module()
  let text = dump_module(m)
  assert_eq(dump_module(m), text)
  // 模块头、导出与初始化。
  assert_true(text.contains("模块 转储测试{\n"))
  assert_true(text.contains("  源文件=\"示例.sun\"\n"))
  assert_true(text.contains("  入口=函数0\n"))
  assert_true(text.contains("  导出[对外->函数0]\n"))
  assert_true(text.contains("  初始化函数[1]\n"))
  // 类型描述：结构体、枚举与错误。
  assert_true(text.contains(
    "  类型#1 记录 种类=结构体 大小=32 对齐=8 错误名=\"\" 模块来源=\"测试模块\"\n" +
    "    字段[文本:文本:可变,计数:整数32:不可变]\n" +
    "    构造子[]\n" +
    "    引用位图[真,假]\n",
  ))
  assert_true(text.contains(
    "  类型#2 选项 种类=枚举 大小=40 对齐=8 错误名=\"\" 模块来源=\"测试模块\"\n" +
    "    字段[]\n" +
    "    构造子[无#0(),有#1(整数32,双精度浮点数)]\n" +
    "    引用位图[假,假]\n",
  ))
  assert_true(text.contains(
    "  类型#3 我的错误 种类=错误 大小=48 对齐=8 错误名=\"我的错误\" 模块来源=\"测试模块\"\n" +
    "    字段[]\n" +
    "    构造子[]\n" +
    "    引用位图[假,真,真,假]\n",
  ))
  // 全局变量：可变性、根标志、初值与位置。
  assert_true(text.contains(
    "  全局#0 共享文本:文本 只读 根 有初值=假 初值=0 位置1:2\n",
  ))
  assert_true(text.contains(
    "  全局#1 计数全局:整数64 可变 非根 有初值=真 初值=42 位置3:4\n",
  ))
  assert_true(text.contains(
    "  全局#2 回调:函数[整数32]->整数32 错误[3] 只读 根 有初值=假 初值=0 位置0:0\n",
  ))
  assert_true(text.contains(
    "  全局#3 结果:错误结果[整数32 错误[2,3]] 只读 根 有初值=假 初值=0 位置0:0\n",
  ))
  // 常量池：文本转义、字节串十六进制与表行。
  assert_true(text.contains("  常量#0 文本 \"甲\\\"乙\\n\" 码元数=4\n"))
  assert_true(text.contains("  常量#1 字节串 长度=4 内容=[0x01,0x00,0x7F,0xFF]\n"))
  assert_true(text.contains(
    "  常量#2 表 行数=2 内容=[0:\"键\\\"一\"->\"值\\n一\",1:\"键二\"->\"值二\"]\n",
  ))
  // 外部声明：参数、返回、约定与系统调用标志。
  assert_true(text.contains(
    "  外部#0 外部函数 符号=ext_sym(整数32,文本)->整数64 约定=外部 系统调用=假\n",
  ))
  assert_true(text.contains(
    "  外部#1 系统调用 符号=__syscall(无符号整数64)->无符号整数64 约定=系统调用 系统调用=真\n",
  ))
  // 函数头与标志。
  assert_true(text.contains(
    "函数 核心(输入@槽0:整数32)->整数32 符号=sunlot_核心 模式=原始 约定=内部 " +
    "标志=初始化,平台,内联提示 帧大小=32 根帧=真 根帧偏移=8 错误类型=[3] " +
    "源=\"源.sun\":5:6{\n",
  ))
  assert_true(text.contains(
    "函数 辅助()->单元 符号=sunlot_辅助 模式=值 约定=外部 " +
    "标志=主函数,外部,系统调用桥,运行库 帧大小=0 根帧=假 根帧偏移=0 错误类型=[] " +
    "源=\"\":0:0{\n",
  ))
  // 槽位、值类型、安全点与清理动作。
  assert_true(text.contains("  槽#0 输入:整数32 不可变 非根 参数 位置0:0\n"))
  assert_true(text.contains("  槽#1 局部:文本 可变 根 局部 位置2:3\n"))
  assert_true(text.contains(
    "  值[%0:整数32,%1:整数32,%2:双精度浮点数,%3:布尔,%4:字符,%5:文本," +
    "%6:无符号整数16,%7:布尔,%8:原始指针,%9:函数[整数32]->整数32 错误[3]," +
    "%10:整数64,%11:文本,%12:结构体#1,%13:整数64,%14:整数32]\n",
  ))
  assert_true(text.contains("  安全点 块#0 指令#15 种类=调用 活跃槽[0,1]\n"))
  assert_true(text.contains("  清理#0 函数#0 参数[%1] 位置7:8\n"))
  // 基本块、块参数与指令立即数。
  assert_true(text.contains(
    "  块#0 入口:\n" +
    "    指令#0 常数.整数 %1= 立即7 位置11:12\n" +
    "    指令#1 常数.浮点 %2= 立即1.5\n" +
    "    指令#2 常数.布尔 %3= 立即真\n" +
    "    指令#3 常数.字符 %4= 码点20013\n" +
    "    指令#4 常数.文本 %5= 常量0\n" +
    "    指令#5 槽读取 %14= 槽0\n" +
    "    指令#6 槽写入[%1] 槽0\n" +
    "    指令#7 内存装载 %6=[%1] 宽度二字节 符号无符号\n" +
    "    指令#8 整数比较 %7=[%1,%14] 谓词小于\n" +
    "    指令#9 全局地址 %8= 全局1\n" +
    "    指令#10 函数地址 %9= 函数0\n" +
    "    指令#11 调用外部 %10=[%1,%5] 外部1\n" +
    "    指令#12 结构取字段 %11=[%5] 字段1\n" +
    "    指令#13 分配 %12= 类型1\n" +
    "    指令#14 平台原语 %13= 原语平台_单调纳秒 函数0 实参[%1]\n" +
    "    指令#15 安全点 活跃槽[0,1] 种类调用\n" +
    "    指令#16 清理压入 动作0\n" +
    "    指令#17 清理弹出\n" +
    "    指令#18 条件跳转[%7] 目标[块1[%0],块2[%1]]\n",
  ))
  assert_true(text.contains("  块#1 真分支:\n    块参数 %0:整数32\n    指令#0 跳转 目标[块2[%1]]\n"))
  assert_true(text.contains("  块#2 假分支:\n    指令#0 返回[%1]\n"))
  assert_true(text.contains("\n}\n"))
}

test "转储：按函数名或符号筛选并保留最小模块头" {
  let m = build_dump_module()
  let all = dump_module(m)
  assert_eq(dump_module_filtered(m, None), all)
  let filtered = dump_module_filtered(m, Some("辅助"))
  assert_true(filtered.contains("模块 转储测试{\n"))
  assert_true(filtered.contains("函数 辅助()->单元"))
  assert_true(!filtered.contains("函数 核心("))
  assert_true(!filtered.contains("  导出["))
  assert_true(!filtered.contains("  类型#"))
  assert_true(!filtered.contains("  全局#"))
  assert_true(!filtered.contains("  常量#"))
  assert_true(!filtered.contains("  外部#"))
  assert_eq(dump_module_filtered(m, Some("辅助")), filtered)
  let by_symbol = dump_module_filtered(m, Some("sunlot_核心"))
  assert_true(by_symbol.contains("函数 核心("))
  assert_true(!by_symbol.contains("函数 辅助("))
  let missing = dump_module_filtered(m, Some("不存在"))
  assert_eq(missing, "模块 转储测试{\n}\n")
}

test "转储：单条指令携带合法字段与源位置" {
  let switch_instr = {
    ..instr_switch(3, [
      switch_case(0, 2, [5]),
      switch_case(1, 4, []),
    ]),
    pos: { line: 21, col: 22 },
  }
  assert_eq(
    dump_instr(switch_instr),
    "多路跳转[%3] 分支[判别0->块2[%5],判别1->块4[]] 位置21:22",
  )
  let cmp_instr = {
    ..instr_int_cmp(PGreaterEqual, 4, 0, 1),
    pos: { line: 3, col: 4 },
  }
  assert_eq(
    dump_instr(cmp_instr),
    "整数比较 %4=[%0,%1] 谓词大于等于 位置3:4",
  )
  assert_eq(
    dump_instr(instr_mem_load(5, 0, W32, true)),
    "内存装载 %5=[%0] 宽度四字节 符号有符号",
  )
  assert_eq(dump_instr(instr_const_int(6, -9L)), "常数.整数 %6= 立即-9")
  assert_eq(dump_instr(instr_const_float(7, 2.5)), "常数.浮点 %7= 立即2.5")
  assert_eq(dump_instr(instr_const_bool(8, false)), "常数.布尔 %8= 立即假")
  assert_eq(dump_instr(instr_const_char(9, 65)), "常数.字符 %9= 码点65")
  assert_eq(
    dump_instr(instr_safepoint(SafepointKind::Boundary, [0, 3])),
    "安全点 活跃槽[0,3] 种类边界",
  )
  assert_eq(
    dump_instr(instr_platform_prim(10, PlatformPrimitive::MemoryBarrier, 0, [1])),
    "平台原语 %10= 原语平台_内存屏障 函数0 实参[%1]",
  )
  assert_eq(
    dump_instr(instr_call(2, [0, 1], -1)),
    "调用[%0,%1] 函数2",
  )
  assert_eq(
    dump_instr(instr_struct_new(3, 1, [0, 1])),
    "新建结构 %3=[%0,%1] 类型1",
  )
  assert_eq(
    dump_instr(instr_enum_new(4, 2, 1, [5])),
    "新建枚举 %4=[%5] 类型2 判别子1",
  )
  assert_eq(
    dump_instr(instr_branch_error(0, 1, 2)),
    "分支错误[%0] 目标[块1,块2]",
  )
}

test "转储：向量运算族指令名称与形状格式" {
  assert_eq(
    dump_instr(instr_vector_binary(VecAdd, 3, 1, 2, I16x8)),
    "向量加 %3=[%1,%2] 形状i16x8",
  )
  assert_eq(
    dump_instr(instr_vector_binary(VecAndNot, 4, 1, 2, V128Bits)),
    "向量与非 %4=[%1,%2] 形状v128",
  )
  assert_eq(
    dump_instr(instr_vector_unary(VecAbs, 5, 1, F32x4)),
    "向量绝对值 %5=[%1] 形状f32x4",
  )
  assert_eq(
    dump_instr(instr_vector_shift(VecShl, 6, 1, 4, I32x4)),
    "向量左移 %6=[%1] 立即4 形状i32x4",
  )
  assert_eq(
    dump_instr(instr_vector_shift(VecShrS, 7, 1, 7, I8x16)),
    "向量算术右移 %7=[%1] 立即7 形状i8x16",
  )
  assert_eq(
    dump_instr(instr_vector_compare(VecLtU, 8, 1, 2, I32x4)),
    "向量无符号小于 %8=[%1,%2] 形状i32x4",
  )
  assert_eq(
    dump_instr(instr_vector_reduce(VecBitmask, 9, 1, I64x2)),
    "向量位掩码 %9=[%1] 形状i64x2",
  )
  assert_eq(
    dump_instr(instr_vector_reduce(VecAllTrue, 10, 1, I8x16)),
    "向量全真 %10=[%1] 形状i8x16",
  )
  assert_eq(
    dump_instr(instr_vector_binary(VecMinF, 11, 1, 2, F32x4)),
    "向量浮点最小 %11=[%1,%2] 形状f32x4",
  )
  assert_eq(
    dump_instr(instr_vector_binary(VecMaxF, 12, 1, 2, F64x2)),
    "向量浮点最大 %12=[%1,%2] 形状f64x2",
  )
  assert_eq(
    dump_instr(instr_vector_binary(VecPMinF, 13, 1, 2, F32x4)),
    "向量浮点伪最小 %13=[%1,%2] 形状f32x4",
  )
  assert_eq(
    dump_instr(instr_vector_binary(VecPMaxF, 14, 1, 2, F64x2)),
    "向量浮点伪最大 %14=[%1,%2] 形状f64x2",
  )
  assert_eq(
    dump_instr(instr_vector_reduce(VecBitmask, 15, 1, V128Bits)),
    "向量位掩码 %15=[%1] 形状v128",
  )
  assert_eq(
    dump_instr(instr_vector_reduce(VecAllTrue, 16, 1, V128Bits)),
    "向量全真 %16=[%1] 形状v128",
  )
  assert_eq(
    dump_instr(instr_vector_extract_lane(17, 1, I8x16, 3, false)),
    "向量通道提取 %17=[%1] 形状i8x16 通道3 符号无符号",
  )
  assert_eq(
    dump_instr(instr_vector_extract_lane(18, 1, I16x8, 2, true)),
    "向量通道提取 %18=[%1] 形状i16x8 通道2 符号有符号",
  )
  assert_eq(
    dump_instr(instr_vector_replace_lane(19, 1, 2, I64x2, 1)),
    "向量通道替换 %19=[%1,%2] 形状i64x2 通道1",
  )
  assert_eq(
    dump_instr(instr_vector_load(20, 1, I32x4)),
    "向量装载 %20=[%1] 形状i32x4",
  )
  assert_eq(
    dump_instr(instr_vector_store(1, 2, F32x4)),
    "向量存储[%1,%2] 形状f32x4",
  )
}
