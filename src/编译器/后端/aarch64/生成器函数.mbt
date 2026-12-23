fn compile_function(
  asm : Assembler,
  module : @ir.Module,
  func_index : Int,
  func : @ir.Function,
  start_offset : Int,
  target : String,
) -> (@backend.FunctionMeta, Array[@backend.StackMapEntry]) {
  if @ir.is_vector(func.ret_ty) {
    abort("AArch64 后端：暂不支持向量返回值机器码传递。")
  }
  for p in func.params {
    if @ir.is_vector(p.ty) {
      abort("AArch64 后端：暂不支持向量参数机器码传递。")
    }
  }
  for block in func.blocks {
    for param in block.params {
      if @ir.is_vector(func.value_ty_at(param)) {
        abort("AArch64 后端：暂不支持向量块参数机器码传递。")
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
  // 根帧节点占三个机器字。
  let root_offset = -(cell + 3) * word
  cell = cell + 3
  let frame_size = layout.align_up(cell * word, layout.stack_align)
  let live_at = @gen.compute_live_sets(func, value_offsets, slot_offsets)
  let cleanup_before = @ir.cleanup_instr_stacks(func)
  // 序言。
  asm.define_label(func_label(func_index))
  asm.stp_pre_sp(29, 30, -16)
  asm.add_imm(29, 31, 0)
  asm.sub_sp(frame_size)
  emit_addr_x29(asm, root_offset)
  asm.str_u64(19, 16)
  asm.mov_imm64(17, func_index.to_int64().reinterpret_as_uint64())
  emit_addr_x29(asm, root_offset + word)
  asm.str_u64(17, 16)
  asm.mov_imm64(17, 0UL)
  emit_addr_x29(asm, root_offset + word * 2)
  asm.str_u64(17, 16)
  emit_addr_x29(asm, root_offset)
  asm.mov_reg(19, 16)
  // 参数保存。
  let mut int_index = 0
  let mut float_index = 0
  let mut stack_index = 0
  for i in 0..<func.params.length() {
    let p = func.params[i]
    if is_float_ty(p.ty) {
      if float_index < 8 {
        store_slot_float(asm, slot_offsets, p.slot, float_index)
        float_index = float_index + 1
      } else {
        emit_addr_x29(asm, 16 + stack_index * 8)
        asm.ldr_u64(17, 16)
        store_slot_value(asm, slot_offsets, p.slot, 17)
        stack_index = stack_index + 1
      }
    } else {
      if int_index < 8 {
        store_slot_value(asm, slot_offsets, p.slot, int_index)
        int_index = int_index + 1
      } else {
        emit_addr_x29(asm, 16 + stack_index * 8)
        asm.ldr_u64(17, 16)
        store_slot_value(asm, slot_offsets, p.slot, 17)
        stack_index = stack_index + 1
      }
    }
  }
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
  asm.define_label(epilogue_label)
  emit_addr_x29(asm, root_offset)
  asm.ldr_u64(19, 16)
  asm.add_imm(31, 29, 0)
  asm.ldp_post_sp(29, 30, 16)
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
