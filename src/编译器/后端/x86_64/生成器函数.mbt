fn compile_function(
  asm : Assembler,
  module : @ir.Module,
  func_index : Int,
  func : @ir.Function,
  start_offset : Int,
  target : String,
) -> (@backend.FunctionMeta, Array[@backend.StackMapEntry]) {
  if @ir.is_vector(func.ret_ty) {
    abort("x86_64 后端：暂不支持向量返回值机器码传递。")
  }
  for p in func.params {
    if @ir.is_vector(p.ty) {
      abort("x86_64 后端：暂不支持向量参数机器码传递。")
    }
  }
  for block in func.blocks {
    for param in block.params {
      if @ir.is_vector(func.value_ty_at(param)) {
        abort("x86_64 后端：暂不支持向量块参数机器码传递。")
      }
    }
  }
  let layout = module.layout
  let word = layout.word_bytes()
  let value_offsets : Array[Int] = Array::make(func.values.length(), 0)
  let slot_offsets : Array[Int] = Array::make(func.slots.length(), 0)
  let mut cell = 0
  for i in 0..<func.values.length() {
    let cells = layout.ty_stack_cells(func.values[i])
    value_offsets[i] = -(cell + cells) * word
    cell = cell + cells
  }
  for i in 0..<func.slots.length() {
    let cells = layout.ty_stack_cells(func.slots[i].ty)
    slot_offsets[i] = -(cell + cells) * word
    cell = cell + cells
  }
  // 根帧节点占三个机器字：上一帧指针、函数描述符与安全点标识。
  let root_offset = -(cell + 3) * word
  cell = cell + 3
  let frame_size = layout.align_up(cell * word, layout.stack_align)
  let live_at = @gen.compute_live_sets(func, value_offsets, slot_offsets)
  let cleanup_before = @ir.cleanup_instr_stacks(func)
  // 序言。
  asm.define_label(func_label(func_index))
  asm.push_reg(RBP)
  asm.mov_reg_reg(RBP, RSP)
  asm.sub_rsp_imm(frame_size)
  // 维护 r15 根帧链：保存上一帧，写入函数描述符与安全点标识，设置当前根帧。
  asm.mov_mem_rbp_reg(root_offset, R15)
  asm.mov_reg_imm64(RAX, func_index.to_int64().reinterpret_as_uint64())
  asm.mov_mem_rbp_reg(root_offset + word, RAX)
  asm.xor_reg_reg(RAX, RAX)
  asm.mov_mem_rbp_reg(root_offset + word * 2, RAX)
  asm.lea_reg_rbp(R15, root_offset)
  // 保存传入参数到参数槽位。
  let mut int_index = 0
  let mut float_index = 0
  for i in 0..<func.params.length() {
    let p = func.params[i]
    let offset = slot_offsets[p.slot.to_int()]
    if is_float_ty(p.ty) {
      if float_index < 8 {
        asm.movsd_mem_rbp_xmm(offset, float_index)
        float_index = float_index + 1
      } else {
        let stack_offset = 16 + (float_index - 8) * 8
        asm.load_mem(RAX, RBP, stack_offset, @ir.W64, true)
        asm.mov_mem_rbp_reg(offset, RAX)
        float_index = float_index + 1
      }
    } else {
      if int_index < 6 {
        asm.mov_mem_rbp_reg(offset, int_arg_reg(int_index))
        int_index = int_index + 1
      } else {
        let stack_offset = 16 + (int_index - 6) * 8
        asm.load_mem(RAX, RBP, stack_offset, @ir.W64, true)
        asm.mov_mem_rbp_reg(offset, RAX)
        int_index = int_index + 1
      }
    }
  }
  // 函数体。
  let epilogue_label = func_label(func_index) + "尾声"
  let maps : Array[@backend.StackMapEntry] = []
  for b in 0..<func.blocks.length() {
    let block = func.blocks[b]
    asm.define_label(block_label(func_index, b))
    for i in 0..<block.instrs.length() {
      let instr = block.instrs[i]
      if @gen.is_safepoint(instr) {
        let kind = match instr.kind {
          @ir.Safepoint(kind~, ..) => if kind.length() > 0 {
            kind
          } else {
            @ir.kind_name(instr.kind)
          }
          _ => @ir.kind_name(instr.kind)
        }
        maps.push({
          function_index: func_index,
          block: b,
          instr_index: i,
          code_offset: asm.pos(),
          kind,
          live_managed: live_at[b][i],
        })
      }
      emit_instruction(
        asm,
        module,
        func,
        func_index,
        value_offsets,
        slot_offsets,
        epilogue_label,
        instr,
        i,
        target,
        cleanup_before[b][i],
      )
    }
  }
  // 尾声：恢复上一帧根帧指针。
  asm.define_label(epilogue_label)
  asm.mov_reg_mem_rbp(R15, root_offset)
  asm.mov_reg_reg(RSP, RBP)
  asm.pop_reg(RBP)
  asm.ret()
  let meta : @backend.FunctionMeta = {
    name: func.name,
    symbol: func.symbol,
    code_offset: start_offset,
    frame_size,
    root_frame_offset: root_offset,
    source_file: func.file,
    source_line: func.line,
  }
  (meta, maps)
}
