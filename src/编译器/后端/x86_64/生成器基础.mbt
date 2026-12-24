/// x86_64 后端代码生成。
///
/// 采用固定栈帧与暂存寄存器策略：每个中间表示值与槽位分配 8 字节栈单元，
/// 指令通过 rax、rcx、rdx 等暂存寄存器完成计算。所有值按 64 位规范形式存放，
/// 窄整数在每次运算后按类型宽度符号扩展或零扩展。
///
/// 内部调用约定：整数、指针与引用参数依次使用 rdi、rsi、rdx、rcx、r8、r9，
/// 浮点参数依次使用 xmm0 至 xmm7，超出部分通过栈传递；返回值使用 rax 或 xmm0。
/// 系统调用使用 Linux x86_64 约定：rax 为编号，rdi、rsi、rdx、r10、r8、r9 为参数。

/// 编译整个模块，返回机器码与重定位记录。
pub fn compile_module(module : @ir.Module, target~ : String = "linux") -> @backend.CompiledCode {
  if !module.layout.is_supported_native() {
    abort("x86_64 后端：目标布局契约不受当前后端支持。")
  }
  for global_item in module.globals {
    if @ir.is_vector(global_item.ty) {
      abort("x86_64 后端：暂不支持向量全局变量机器码存储。")
    }
  }
  if module.entry_func < 0 {
    abort("x86_64 后端：模块未设置入口函数。")
  }
  let asm = new_assembler()
  let func_offsets : Array[Int] = Array::make(module.functions.length(), -1)
  let stack_maps : Array[@backend.StackMapEntry] = []
  let metas : Array[@backend.FunctionMeta] = []
  let imports : Array[@backend.ImportSymbol] = []
  let external_imports : Array[@backend.ImportSymbol] = []
  for decl in module.externals {
    let entry : @backend.ImportSymbol = { library: decl.library, symbol: decl.symbol }
    external_imports.push(entry)
    if !decl.is_syscall &&
      module.find_function(decl.symbol) < 0 && module.find_function(decl.name) < 0 {
      let mut exists = false
      for item in imports {
        if item.library == entry.library && item.symbol == entry.symbol {
          exists = true
        }
      }
      if !exists {
        imports.push(entry)
      }
    }
  }
  for i in 0..<module.functions.length() {
    let start = asm.pos()
    func_offsets[i] = start
    let (meta, maps) = compile_function(asm, module, i, module.functions[i], start, target)
    metas.push(meta)
    for entry in maps {
      stack_maps.push(entry)
    }
  }
  asm.resolve_labels()
  {
    code: asm.code,
    entry_func: module.entry_func.to_int(),
    func_offsets,
    fixups: asm.fixups,
    stack_maps,
    functions: metas,
    imports,
    external_imports,
  }
}

fn func_label(func_index : Int) -> String {
  "函数" + func_index.to_string()
}

fn block_label(func_index : Int, block : Int) -> String {
  "函数" + func_index.to_string() + "块" + block.to_string()
}

fn block_label_id(func_index : Int, block : @ir.BlockId) -> String {
  block_label(func_index, block.to_int())
}

fn value_offset(cell : Int) -> Int {
  -(cell + 1) * 8
}

fn int_arg_reg(index : Int) -> Reg {
  match index {
    0 => RDI
    1 => RSI
    2 => RDX
    3 => RCX
    4 => R8
    _ => R9
  }
}

fn canonicalize(asm : Assembler, width : @ir.IntWidth, signed : Bool) -> Unit {
  match width {
    @ir.I8 => if signed {
      asm.movsx_rax_al()
    } else {
      asm.movzx_rax_al()
    }
    @ir.I16 => if signed {
      asm.movsx_rax_ax()
    } else {
      asm.movzx_rax_ax()
    }
    @ir.I32 => if signed {
      asm.movsxd_rax_eax()
    } else {
      asm.movzx_rax_eax()
    }
    @ir.I64 => ()
  }
}

fn canonicalize_ty(asm : Assembler, ty : @ir.Ty) -> Unit {
  match ty {
    @ir.TInt(width, sign) => canonicalize(asm, width, @ir.is_signed(sign))
    _ => ()
  }
}

fn load_value(asm : Assembler, offsets : Array[Int], value : @ir.ValueId) -> Unit {
  asm.mov_reg_mem_rbp(RAX, offsets[value.to_int()])
}

fn store_value(asm : Assembler, offsets : Array[Int], value : @ir.ValueId, reg : Reg) -> Unit {
  asm.mov_mem_rbp_reg(offsets[value.to_int()], reg)
}

fn load_vector_half(
  asm : Assembler,
  offsets : Array[Int],
  value : @ir.ValueId,
  reg : Reg,
  high : Int,
) -> Unit {
  asm.mov_reg_mem_rbp(reg, offsets[value.to_int()] + high * 8)
}

fn store_vector_half(
  asm : Assembler,
  offsets : Array[Int],
  value : @ir.ValueId,
  reg : Reg,
  high : Int,
) -> Unit {
  asm.mov_mem_rbp_reg(offsets[value.to_int()] + high * 8, reg)
}

fn load_float(asm : Assembler, offsets : Array[Int], value : @ir.ValueId, xmm : Int) -> Unit {
  asm.movsd_xmm_mem_rbp(xmm, offsets[value.to_int()])
}

/// 装载单精度值：栈单元低 32 位存放位模式，转存到 xmm 低半部后由 ucomiss 读取。
fn load_float32(asm : Assembler, offsets : Array[Int], value : @ir.ValueId, xmm : Int) -> Unit {
  asm.mov_reg_mem_rbp(RAX, offsets[value.to_int()])
  asm.movq_xmm_reg(xmm, RAX)
}

/// 浮点比较谓词到 ucomisd/ucomiss 条件码的映射。
fn float_pred_cond(pred : @ir.Pred) -> Cond {
  match pred {
    @ir.PEqual => CEqual
    @ir.PNotEqual => CNotEqual
    @ir.PLess => CLessUnsigned
    @ir.PLessEqual => CLessEqualUnsigned
    @ir.PGreater => CGreaterUnsigned
    @ir.PGreaterEqual => CGreaterEqualUnsigned
  }
}

/// 把 ucomisd/ucomiss 的条件码合成布尔结果写入 rax。
///
/// ucomisd/ucomiss 在两侧均为有序值时置 ZF/CF 表示大小关系；任一侧为 NaN
/// 时置 ZF=PF=CF=1（无序），故：
/// - 等于、小于、小于等于必须先确认 PF=0（有序），再与 ZF/CF 结论取合取；
/// - 不等于在 IEEE-754 下对无序取真，故取 ZF=0 或 PF=1；
/// - 大于、大于等于用 CF=0 的条件码，无序时 CF=1 已自动为假，无需再查 PF。
fn emit_float_cmp_result(asm : Assembler, pred : @ir.Pred) -> Unit {
  match pred {
    @ir.PEqual => {
      asm.setcc_al(CEqual)
      asm.movzx_rax_al()
      asm.mov_reg_reg(RDX, RAX)
      asm.setcc_al(CNoParity)
      asm.movzx_rcx_al()
      asm.and_reg_reg(RDX, RCX)
      asm.mov_reg_reg(RAX, RDX)
    }
    @ir.PNotEqual => {
      asm.setcc_al(CNotEqual)
      asm.movzx_rax_al()
      asm.mov_reg_reg(RDX, RAX)
      asm.setcc_al(CParity)
      asm.movzx_rcx_al()
      asm.or_reg_reg(RDX, RCX)
      asm.mov_reg_reg(RAX, RDX)
    }
    @ir.PLess => {
      asm.setcc_al(CLessUnsigned)
      asm.movzx_rax_al()
      asm.mov_reg_reg(RDX, RAX)
      asm.setcc_al(CNoParity)
      asm.movzx_rcx_al()
      asm.and_reg_reg(RDX, RCX)
      asm.mov_reg_reg(RAX, RDX)
    }
    @ir.PLessEqual => {
      asm.setcc_al(CLessEqualUnsigned)
      asm.movzx_rax_al()
      asm.mov_reg_reg(RDX, RAX)
      asm.setcc_al(CNoParity)
      asm.movzx_rcx_al()
      asm.and_reg_reg(RDX, RCX)
      asm.mov_reg_reg(RAX, RDX)
    }
    @ir.PGreater => {
      asm.setcc_al(CGreaterUnsigned)
      asm.movzx_rax_al()
    }
    @ir.PGreaterEqual => {
      asm.setcc_al(CGreaterEqualUnsigned)
      asm.movzx_rax_al()
    }
  }
}

fn store_float(asm : Assembler, offsets : Array[Int], value : @ir.ValueId, xmm : Int) -> Unit {
  asm.movsd_mem_rbp_xmm(offsets[value.to_int()], xmm)
}

fn load_slot_half(
  asm : Assembler,
  offsets : Array[Int],
  slot : @ir.SlotId,
  reg : Reg,
  high : Int,
) -> Unit {
  asm.mov_reg_mem_rbp(reg, offsets[slot.to_int()] + high * 8)
}

fn store_slot_half(
  asm : Assembler,
  offsets : Array[Int],
  slot : @ir.SlotId,
  reg : Reg,
  high : Int,
) -> Unit {
  asm.mov_mem_rbp_reg(offsets[slot.to_int()] + high * 8, reg)
}

fn is_float_ty(ty : @ir.Ty) -> Bool {
  match ty {
    @ir.TFloat(_) => true
    _ => false
  }
}

fn pred_cond(pred : @ir.Pred, signed : Bool) -> Cond {
  match pred {
    @ir.PEqual => CEqual
    @ir.PNotEqual => CNotEqual
    @ir.PLess => if signed {
      CLessSigned
    } else {
      CLessUnsigned
    }
    @ir.PLessEqual => if signed {
      CLessEqualSigned
    } else {
      CLessEqualUnsigned
    }
    @ir.PGreater => if signed {
      CGreaterSigned
    } else {
      CGreaterUnsigned
    }
    @ir.PGreaterEqual => if signed {
      CGreaterEqualSigned
    } else {
      CGreaterEqualUnsigned
    }
  }
}

fn copy_block_args(
  asm : Assembler,
  value_offsets : Array[Int],
  args : Array[@ir.ValueId],
  target_params : Array[@ir.ValueId],
) -> Unit {
  for i in 0..<args.length() {
    load_value(asm, value_offsets, args[i])
    store_value(asm, value_offsets, target_params[i], RAX)
  }
}

fn emit_call_args(
  asm : Assembler,
  value_offsets : Array[Int],
  module : @ir.Module,
  callee : @ir.Function,
  args : Array[@ir.ValueId],
) -> Int {
  let mut int_index = 0
  let mut float_index = 0
  let stack_args : Array[@ir.ValueId] = []
  for i in 0..<args.length() {
    let ty = callee.params[i].ty
    if is_float_ty(ty) {
      if float_index < 8 {
        float_index = float_index + 1
      } else {
        stack_args.push(args[i])
      }
    } else {
      if int_index < 6 {
        int_index = int_index + 1
      } else {
        stack_args.push(args[i])
      }
    }
  }
  let stack_bytes = stack_args.length() * 8
  let pad = if stack_bytes % 16 != 0 { 8 } else { 0 }
  let total = stack_bytes + pad
  if total > 0 {
    asm.sub_rsp_imm(total)
    for i in 0..<stack_args.length() {
      load_value(asm, value_offsets, stack_args[i])
      asm.store_mem(RSP, i * 8, RAX, @ir.W64)
    }
  }
  let mut int_index2 = 0
  let mut float_index2 = 0
  for i in 0..<args.length() {
    let ty = callee.params[i].ty
    if is_float_ty(ty) {
      if float_index2 < 8 {
        load_float(asm, value_offsets, args[i], float_index2)
        float_index2 = float_index2 + 1
      }
    } else {
      if int_index2 < 6 {
        load_value(asm, value_offsets, args[i])
        asm.mov_reg_reg(int_arg_reg(int_index2), RAX)
        int_index2 = int_index2 + 1
      }
    }
  }
  total
}

fn emit_external_args(
  asm : Assembler,
  value_offsets : Array[Int],
  params : Array[@ir.Ty],
  args : Array[@ir.ValueId],
) -> Int {
  let mut int_index = 0
  let mut float_index = 0
  let stack_args : Array[@ir.ValueId] = []
  for i in 0..<args.length() {
    let ty = params[i]
    if is_float_ty(ty) {
      if float_index < 8 {
        float_index = float_index + 1
      } else {
        stack_args.push(args[i])
      }
    } else {
      if int_index < 6 {
        int_index = int_index + 1
      } else {
        stack_args.push(args[i])
      }
    }
  }
  let stack_bytes = stack_args.length() * 8
  let pad = if stack_bytes % 16 != 0 { 8 } else { 0 }
  let total = stack_bytes + pad
  if total > 0 {
    asm.sub_rsp_imm(total)
    for i in 0..<stack_args.length() {
      load_value(asm, value_offsets, stack_args[i])
      asm.store_mem(RSP, i * 8, RAX, @ir.W64)
    }
  }
  let mut int_index2 = 0
  let mut float_index2 = 0
  for i in 0..<args.length() {
    let ty = params[i]
    if is_float_ty(ty) {
      if float_index2 < 8 {
        load_float(asm, value_offsets, args[i], float_index2)
        float_index2 = float_index2 + 1
      }
    } else {
      if int_index2 < 6 {
        load_value(asm, value_offsets, args[i])
        asm.mov_reg_reg(int_arg_reg(int_index2), RAX)
        int_index2 = int_index2 + 1
      }
    }
  }
  total
}

fn emit_epilogue(asm : Assembler, epilogue_label : String) -> Unit {
  let offset = asm.jmp_rel32_placeholder()
  asm.add_label_fixup(offset, epilogue_label)
}

fn emit_call_runtime(asm : Assembler, module : @ir.Module, name : String) -> Unit {
  let index = module.find_function(name)
  if index < 0 {
    abort("x86_64 后端：缺少运行库函数“" + name + "”。")
  }
  let offset = asm.call_rel32_placeholder()
  asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(index.to_int()), 0)
}

fn emit_alloc_const(
  asm : Assembler,
  module : @ir.Module,
  kind : UInt64,
  payload : UInt64,
) -> Unit {
  asm.mov_reg_imm64(RDI, 0UL)
  asm.mov_reg_imm64(RSI, kind)
  asm.mov_reg_imm64(RDX, payload)
  emit_call_runtime(asm, module, "运行库_分配对象")
}

fn emit_syscall_sequence(
  asm : Assembler,
  value_offsets : Array[Int],
  number : @ir.ValueId,
  args : Array[@ir.ValueId],
) -> Unit {
  load_value(asm, value_offsets, number)
  asm.mov_reg_reg(R11, RAX)
  let arg_regs : Array[Reg] = [RDI, RSI, RDX, R10, R8, R9]
  for i in 0..<6 {
    if i < args.length() {
      load_value(asm, value_offsets, args[i])
      asm.mov_reg_reg(arg_regs[i], RAX)
    }
  }
  asm.mov_reg_reg(RAX, R11)
  asm.syscall()
}

fn emit_cleanup_actions(
  asm : Assembler,
  module : @ir.Module,
  value_offsets : Array[Int],
  func : @ir.Function,
  actions : Array[Int],
) -> Unit {
  for i in 0..<actions.length() {
    let action_index = actions[actions.length() - 1 - i]
    let action = func.cleanups[action_index]
    let callee = module.functions[action.func_index.to_int()]
    let total = emit_call_args(asm, value_offsets, module, callee, action.args)
    let offset = asm.call_rel32_placeholder()
    asm.add_fixup(offset, @backend.FRel32, @backend.FFunc(action.func_index.to_int()), 0)
    if total > 0 {
      asm.add_rsp_imm(total)
    }
  }
}
