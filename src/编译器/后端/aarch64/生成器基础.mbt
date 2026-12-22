/// AArch64 后端代码生成。
///
/// 固定栈帧与暂存寄存器策略：每个中间表示值与槽位分配 8 字节栈单元，
/// 帧指针为 x29，链接寄存器为 x30，根帧指针为 x19，暂存寄存器使用 x9 至 x17。
/// 内部调用约定：整数与指针参数使用 x0 至 x7，浮点参数使用 d0 至 d7，返回值使用 x0 或 d0。
/// 系统调用约定：x8 为编号，x0 至 x5 为参数，svc #0。

pub fn compile_module(module : @ir.Module, target~ : String = "linux") -> @backend.CompiledCode {
  if module.entry_func < 0 {
    abort("AArch64 后端：模块未设置入口函数。")
  }
  let asm = new_assembler()
  let func_offsets : Array[Int] = Array::make(module.functions.length(), -1)
  let stack_maps : Array[@backend.StackMapEntry] = []
  let metas : Array[@backend.FunctionMeta] = []
  let imports : Array[String] = []
  let external_symbols : Array[String] = []
  for decl in module.externals {
    external_symbols.push(decl.symbol)
    if (target == "windows" || target == "macos") && !decl.is_syscall &&
      module.find_function(decl.symbol) < 0 && module.find_function(decl.name) < 0 {
      let mut exists = false
      for item in imports {
        if item == decl.symbol {
          exists = true
        }
      }
      if !exists {
        imports.push(decl.symbol)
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
    entry_func: module.entry_func,
    func_offsets,
    fixups: asm.fixups,
    stack_maps,
    functions: metas,
    imports,
    external_symbols,
  }
}

fn func_label(func_index : Int) -> String {
  "函数" + func_index.to_string()
}

fn block_label(func_index : Int, block : Int) -> String {
  "函数" + func_index.to_string() + "块" + block.to_string()
}

fn value_offset(cell : Int) -> Int {
  -(cell + 1) * 8
}

fn is_float_ty(ty : @ir.Ty) -> Bool {
  match ty {
    @ir.TFloat(_) => true
    _ => false
  }
}

fn is_f32_ty(ty : @ir.Ty) -> Bool {
  match ty {
    @ir.TFloat(@ir.F32) => true
    _ => false
  }
}

fn int_is_signed(ty : @ir.Ty) -> Bool {
  match ty {
    @ir.TInt(_, sign) => @ir.is_signed(sign)
    _ => true
  }
}

fn int_width(ty : @ir.Ty) -> @ir.IntWidth {
  match ty {
    @ir.TInt(width, _) => width
    _ => @ir.I64
  }
}

fn emit_addr_x29(asm : Assembler, offset : Int) -> Unit {
  if offset >= 0 {
    if offset <= 4095 {
      asm.add_imm(16, 29, offset)
    } else {
      asm.add_imm(16, 29, 4095)
      let mut remaining = offset - 4095
      while remaining > 0 {
        let chunk = if remaining > 4095 { 4095 } else { remaining }
        asm.add_imm(16, 16, chunk)
        remaining = remaining - chunk
      }
    }
  } else {
    let mag = -offset
    if mag <= 4095 {
      asm.sub_imm(16, 29, mag)
    } else {
      asm.sub_imm(16, 29, 4095)
      let mut remaining = mag - 4095
      while remaining > 0 {
        let chunk = if remaining > 4095 { 4095 } else { remaining }
        asm.sub_imm(16, 16, chunk)
        remaining = remaining - chunk
      }
    }
  }
}

fn load_value(asm : Assembler, offsets : Array[Int], value : Int, reg : Reg) -> Unit {
  emit_addr_x29(asm, offsets[value])
  asm.ldr_u64(reg, 16)
}

fn store_value(asm : Assembler, offsets : Array[Int], value : Int, reg : Reg) -> Unit {
  emit_addr_x29(asm, offsets[value])
  asm.str_u64(reg, 16)
}

fn load_float(asm : Assembler, offsets : Array[Int], value : Int, dreg : Reg) -> Unit {
  emit_addr_x29(asm, offsets[value])
  asm.ldr_fp(dreg, 16)
}

fn store_float(asm : Assembler, offsets : Array[Int], value : Int, dreg : Reg) -> Unit {
  emit_addr_x29(asm, offsets[value])
  asm.str_fp(dreg, 16)
}

fn canonicalize(asm : Assembler, ty : @ir.Ty, reg : Reg) -> Unit {
  match ty {
    @ir.TInt(width, sign) => match width {
      @ir.I8 => if @ir.is_signed(sign) {
        asm.sxtb(reg, reg)
      } else {
        asm.uxtb(reg, reg)
      }
      @ir.I16 => if @ir.is_signed(sign) {
        asm.sxth(reg, reg)
      } else {
        asm.uxth(reg, reg)
      }
      @ir.I32 => if @ir.is_signed(sign) {
        asm.sxtw(reg, reg)
      } else {
        asm.mov_reg32(reg, reg)
      }
      @ir.I64 => ()
    }
    _ => ()
  }
}

fn pred_cond(pred : @ir.Pred, signed : Bool) -> Cond {
  match pred {
    @ir.PEqual => CEq
    @ir.PNotEqual => CNe
    @ir.PLess => if signed {
      CLt
    } else {
      CCc
    }
    @ir.PLessEqual => if signed {
      CLe
    } else {
      CLs
    }
    @ir.PGreater => if signed {
      CGt
    } else {
      CHi
    }
    @ir.PGreaterEqual => if signed {
      CGe
    } else {
      CCs
    }
  }
}

fn emit_call_runtime(asm : Assembler, module : @ir.Module, name : String) -> Unit {
  let index = module.find_function(name)
  if index < 0 {
    abort("AArch64 后端：缺少运行库函数“" + name + "”。")
  }
  ignore(asm.mov_abs_placeholder(16, @backend.FAbs64, @backend.FFunc(index), 0))
  asm.blr_reg(16)
}

fn emit_runtime_values(
  asm : Assembler,
  module : @ir.Module,
  value_offsets : Array[Int],
  name : String,
  args : Array[Int],
) -> Unit {
  if args.length() > 8 {
    abort("AArch64 后端：运行库调用“" + name + "”实参超过八个。")
  }
  for i in 0..<args.length() {
    load_value(asm, value_offsets, args[i], i)
  }
  emit_call_runtime(asm, module, name)
}

fn emit_alloc_const(asm : Assembler, module : @ir.Module, kind : UInt64, payload : UInt64) -> Unit {
  asm.mov_imm64(0, 0UL)
  asm.mov_imm64(1, kind)
  asm.mov_imm64(2, payload)
  emit_call_runtime(asm, module, "运行库_分配对象")
}

fn emit_call_args(
  asm : Assembler,
  value_offsets : Array[Int],
  callee : @ir.Function,
  args : Array[Int],
) -> Int {
  let mut int_index = 0
  let mut float_index = 0
  let stack_args : Array[Int] = []
  for i in 0..<args.length() {
    let ty = callee.params[i].ty
    if is_float_ty(ty) {
      if float_index < 8 {
        float_index = float_index + 1
      } else {
        stack_args.push(args[i])
      }
    } else {
      if int_index < 8 {
        int_index = int_index + 1
      } else {
        stack_args.push(args[i])
      }
    }
  }
  let stack_bytes = stack_args.length() * 8
  let total = @ir.align_up(stack_bytes, 16)
  if total > 0 {
    asm.sub_sp(total)
    for i in 0..<stack_args.length() {
      load_value(asm, value_offsets, stack_args[i], 9)
      if i * 8 <= 4095 {
        asm.add_imm(16, 31, i * 8)
      } else {
        asm.add_imm(16, 31, 4095)
        asm.add_imm(16, 16, i * 8 - 4095)
      }
      asm.str_u64(9, 16)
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
      if int_index2 < 8 {
        load_value(asm, value_offsets, args[i], int_index2)
        int_index2 = int_index2 + 1
      }
    }
  }
  total
}

fn emit_epilogue(asm : Assembler, epilogue_label : String) -> Unit {
  ignore(asm.b_placeholder(epilogue_label))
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
    let callee = module.functions[action.func_index]
    let total = emit_call_args(asm, value_offsets, callee, action.args)
    ignore(asm.mov_abs_placeholder(16, @backend.FAbs64, @backend.FFunc(action.func_index), 0))
    asm.blr_reg(16)
    if total > 0 {
      asm.add_sp(total)
    }
  }
}

fn emit_syscall_sequence(
  asm : Assembler,
  value_offsets : Array[Int],
  operands : Array[Int],
  target : String,
) -> Unit {
  for i in 0..<6 {
    if i + 1 < operands.length() {
      load_value(asm, value_offsets, operands[i + 1], i)
    }
  }
  if target == "macos" {
    load_value(asm, value_offsets, operands[0], 16)
    asm.svc_imm(0x80)
  } else {
    load_value(asm, value_offsets, operands[0], 8)
    asm.svc()
  }
}

fn emit_external_args(
  asm : Assembler,
  value_offsets : Array[Int],
  params : Array[@ir.Ty],
  args : Array[Int],
) -> Int {
  let mut int_index = 0
  let mut float_index = 0
  let stack_args : Array[Int] = []
  for i in 0..<args.length() {
    let ty = params[i]
    if is_float_ty(ty) {
      if float_index < 8 {
        float_index = float_index + 1
      } else {
        stack_args.push(args[i])
      }
    } else {
      if int_index < 8 {
        int_index = int_index + 1
      } else {
        stack_args.push(args[i])
      }
    }
  }
  let total = @ir.align_up(stack_args.length() * 8, 16)
  if total > 0 {
    asm.sub_sp(total)
    for i in 0..<stack_args.length() {
      load_value(asm, value_offsets, stack_args[i], 9)
      asm.add_imm(16, 31, i * 8)
      asm.str_u64(9, 16)
    }
  }
  let mut int_used = 0
  let mut float_used = 0
  for i in 0..<args.length() {
    let ty = params[i]
    if is_float_ty(ty) {
      if float_used < 8 {
        load_float(asm, value_offsets, args[i], float_used)
        float_used = float_used + 1
      }
    } else {
      if int_used < 8 {
        load_value(asm, value_offsets, args[i], int_used)
        int_used = int_used + 1
      }
    }
  }
  total
}

fn copy_block_args(
  asm : Assembler,
  value_offsets : Array[Int],
  args : Array[Int],
  target_params : Array[Int],
) -> Unit {
  if args.length() == 0 {
    return
  }
  // 先暂存全部源值，再写入目标参数槽位，保证交换参数时各值保持原样。
  let total = @ir.align_up(args.length() * 8, 16)
  asm.sub_sp(total)
  for i in 0..<args.length() {
    load_value(asm, value_offsets, args[i], 9)
    asm.add_imm(16, 31, i * 8)
    asm.str_u64(9, 16)
  }
  for i in 0..<args.length() {
    asm.add_imm(16, 31, i * 8)
    asm.ldr_u64(9, 16)
    store_value(asm, value_offsets, target_params[i], 9)
  }
  asm.add_sp(total)
}

fn is_safepoint_opcode(op : @ir.Opcode) -> Bool {
  match op {
    @ir.Call | @ir.CallIndirect | @ir.CallFallible | @ir.CallExternal
    | @ir.Syscall | @ir.PlatformPrim | @ir.Safepoint | @ir.Alloc
    | @ir.StructNew | @ir.TupleNew | @ir.ArrayNew | @ir.FixedArrayNew
    | @ir.StringNew | @ir.TextConcat | @ir.TextSlice | @ir.BytesNew
    | @ir.MapNew | @ir.MapIter | @ir.TableNew | @ir.EnumNew | @ir.ErrorNew
    | @ir.ClosureNew | @ir.RefReplace => true
    _ => false
  }
}

fn instruction_use_def(
  func : @ir.Function,
  instr : @ir.Instr,
  value_count : Int,
  slot_count : Int,
) -> (Array[Int], Array[Int]) {
  let uses : Array[Int] = []
  let defs : Array[Int] = []
  if instr.op == @ir.Safepoint {
    for slot in instr.operands {
      if slot >= 0 && slot < slot_count {
        uses.push(value_count + slot)
      }
    }
  } else {
    for value in instr.operands {
      if value >= 0 && value < value_count {
        uses.push(value)
      }
    }
  }
  for args in instr.target_args {
    for value in args {
      if value >= 0 && value < value_count {
        uses.push(value)
      }
    }
  }
  match instr.op {
    @ir.SlotRead | @ir.SlotAddr | @ir.AddrOf => {
      if instr.slot >= 0 && instr.slot < slot_count {
        uses.push(value_count + instr.slot)
      }
    }
    @ir.SlotWrite => {
      if instr.slot >= 0 && instr.slot < slot_count {
        defs.push(value_count + instr.slot)
      }
    }
    @ir.RefReplace => {
      if instr.slot >= 0 && instr.slot < slot_count {
        uses.push(value_count + instr.slot)
        defs.push(value_count + instr.slot)
      }
    }
    _ => ()
  }
  if instr.result >= 0 && instr.result < value_count {
    defs.push(instr.result)
  }
  (uses, defs)
}

fn cell_is_managed(func : @ir.Function, value_count : Int, cell : Int) -> Bool {
  if cell < value_count {
    @ir.is_managed(func.values[cell])
  } else {
    let slot = cell - value_count
    slot >= 0 && slot < func.slots.length() && @ir.is_managed(func.slots[slot].ty)
  }
}

fn compute_live_sets(
  func : @ir.Function,
  value_offsets : Array[Int],
  slot_offsets : Array[Int],
) -> Array[Array[Array[Int]]] {
  let blocks = func.blocks.length()
  let value_count = func.values.length()
  let slot_count = func.slots.length()
  let cells = value_count + slot_count
  let live_in : Array[Array[Bool]] = []
  let live_out : Array[Array[Bool]] = []
  for _ in 0..<blocks {
    live_in.push(Array::make(cells, false))
    live_out.push(Array::make(cells, false))
  }
  let succs : Array[Array[Int]] = []
  for b in 0..<blocks {
    let list : Array[Int] = []
    let instrs = func.blocks[b].instrs
    if instrs.length() > 0 {
      for target in instrs[instrs.length() - 1].targets {
        if target >= 0 && target < blocks {
          list.push(target)
        }
      }
    }
    succs.push(list)
  }
  let mut changed = true
  while changed {
    changed = false
    for b in 0..<blocks {
      let out = Array::make(cells, false)
      for succ in succs[b] {
        for c in 0..<cells {
          if live_in[succ][c] {
            out[c] = true
          }
        }
      }
      for c in 0..<cells {
        if live_out[b][c] != out[c] {
          live_out[b][c] = out[c]
          changed = true
        }
      }
      let live = out.copy()
      let instrs = func.blocks[b].instrs
      for i in 0..<instrs.length() {
        let idx = instrs.length() - 1 - i
        let (uses, defs) = instruction_use_def(func, instrs[idx], value_count, slot_count)
        for d in defs {
          live[d] = false
        }
        for u in uses {
          live[u] = true
        }
      }
      for c in 0..<cells {
        if live_in[b][c] != live[c] {
          live_in[b][c] = live[c]
          changed = true
        }
      }
    }
  }
  let result : Array[Array[Array[Int]]] = []
  for b in 0..<blocks {
    let instrs = func.blocks[b].instrs
    let per_instr : Array[Array[Int]] = []
    for _ in 0..<instrs.length() {
      per_instr.push([])
    }
    let live = live_out[b].copy()
    for i in 0..<instrs.length() {
      let idx = instrs.length() - 1 - i
      let instr = instrs[idx]
      let (uses, defs) = instruction_use_def(func, instr, value_count, slot_count)
      let at = live.copy()
      for u in uses {
        at[u] = true
      }
      let offsets : Array[Int] = []
      for c in 0..<cells {
        if at[c] && cell_is_managed(func, value_count, c) {
          if c < value_count {
            offsets.push(value_offsets[c])
          } else {
            offsets.push(slot_offsets[c - value_count])
          }
        }
      }
      per_instr[idx] = offsets
      for d in defs {
        live[d] = false
      }
      for u in uses {
        live[u] = true
      }
    }
    result.push(per_instr)
  }
  result
}
