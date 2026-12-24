/// SunLot 中间表示函数与槽位。
///
/// 函数由基本块组成，采用带类型静态单赋值形式；每个值只定义一次。
/// 可变局部变量、参数与需要地址的存储放在槽位中。块参数替代传统 φ 节点。
/// 槽位、基本块与值编号使用强类型标识，数组下标转换只在 IR 内部访问器完成。

/// 槽位。
pub(all) struct Slot {
  id : SlotId
  name : String
  ty : Ty
  /// 是否允许写入；参数与不可变局部返回假。
  mutable : Bool
  /// 是否存放受管理引用并在安全点进入根集合。
  root : Bool
  /// 是否为函数参数槽位。
  is_param : Bool
  line : Int
  col : Int
}

/// 基本块。
pub(all) struct Block {
  id : BlockId
  label : String
  /// 块参数值编号列表。
  params : Array[ValueId]
  /// 块内指令列表，最后一条必须为终止指令。
  instrs : Array[Instr]
}

/// 函数参数。
pub(all) struct Param {
  name : String
  slot : SlotId
  ty : Ty
}

/// 安全点栈映射条目。
pub(all) struct Safepoint {
  block : BlockId
  instr_index : Int
  kind : SafepointKind
  /// 安全点处活跃的受管理槽位编号。
  live_slots : Array[SlotId]
}

/// 清理动作：离开作用域或退出路径上按后进先出顺序调用的函数。
pub(all) struct CleanupAction {
  func_index : FunctionId
  args : Array[ValueId]
  line : Int
  col : Int
}

/// 函数。
pub(all) struct Function {
  name : String
  symbol : String
  /// 是否为值函数（闭包入口）。
  is_value : Bool
  params : Array[Param]
  ret_ty : Ty
  /// 可能抛出的错误类型集合。
  error_types : Array[TypeId]
  conv : CallConv
  blocks : Array[Block]
  slots : Array[Slot]
  /// 值编号到类型的映射，数组下标即值编号。
  values : Array[Ty]
  safepoints : Array[Safepoint]
  /// 函数级清理动作表；CleanupPush 的字段为动作下标。
  cleanups : Array[CleanupAction]
  root_frame : Bool
  is_main : Bool
  is_init : Bool
  is_external : Bool
  is_syscall_bridge : Bool
  is_platform : Bool
  is_runtime : Bool
  inline_hint : Bool
  frame_size : Int
  root_frame_offset : Int
  file : String
  line : Int
  col : Int
}

/// 构造空函数。
pub fn new_function(name : String, symbol : String, conv : CallConv) -> Function {
  {
    name,
    symbol,
    is_value: false,
    params: [],
    ret_ty: TUnit,
    error_types: [],
    conv,
    blocks: [],
    slots: [],
    values: [],
    safepoints: [],
    cleanups: [],
    root_frame: false,
    is_main: false,
    is_init: false,
    is_external: false,
    is_syscall_bridge: false,
    is_platform: false,
    is_runtime: false,
    inline_hint: false,
    frame_size: 0,
    root_frame_offset: 0,
    file: "",
    line: 0,
    col: 0,
  }
}

/// 按值标识读取值类型；仅在调用方已确保编号有效时使用。
pub fn Function::value_ty_at(self : Function, id : ValueId) -> Ty {
  self.values[id.to_int()]
}

/// 按槽位标识读取槽位。
pub fn Function::slot_at(self : Function, id : SlotId) -> Slot {
  self.slots[id.to_int()]
}

/// 按基本块标识读取基本块。
pub fn Function::block_at(self : Function, id : BlockId) -> Block {
  self.blocks[id.to_int()]
}

/// 函数构造器。
pub(all) struct FuncBuilder {
  mut func : Function
  mut current_block : BlockId
  mut next_label : Int
}

/// 创建函数构造器并添加入口块。
pub fn new_func_builder(name : String, symbol : String, conv : CallConv) -> FuncBuilder {
  let builder : FuncBuilder = {
    func: new_function(name, symbol, conv),
    current_block: BlockId::from_int(-1),
    next_label: 0,
  }
  let entry = builder.add_block("入口")
  builder.set_block(entry)
  builder
}

/// 设置函数返回类型。
pub fn FuncBuilder::set_return_type(self : FuncBuilder, ty : Ty) -> Unit {
  self.func = { ..self.func, ret_ty: ty }
}

/// 添加参数并创建参数槽位；返回槽位编号。
pub fn FuncBuilder::add_param(
  self : FuncBuilder,
  name : String,
  ty : Ty,
) -> SlotId {
  let slot = self.add_slot(name, ty, false, true)
  self.func.slots[slot.to_int()] = {
    ..self.func.slots[slot.to_int()],
    is_param: true,
  }
  self.func.params.push({ name, slot, ty })
  slot
}

/// 添加局部槽位；返回槽位编号。
pub fn FuncBuilder::add_slot(
  self : FuncBuilder,
  name : String,
  ty : Ty,
  mutable : Bool,
  is_param : Bool,
) -> SlotId {
  let raw = self.func.slots.length()
  let id = SlotId::from_int(raw)
  let slot : Slot = {
    id,
    name,
    ty,
    mutable,
    root: is_managed(ty),
    is_param,
    line: 0,
    col: 0,
  }
  self.func.slots.push(slot)
  id
}

/// 添加新的基本块；返回块编号。
pub fn FuncBuilder::add_block(self : FuncBuilder, label : String) -> BlockId {
  let raw = self.func.blocks.length()
  let id = BlockId::from_int(raw)
  self.func.blocks.push({ id, label, params: [], instrs: [] })
  id
}

/// 生成一个唯一的内部块标签。
pub fn FuncBuilder::fresh_label(self : FuncBuilder, prefix : String) -> String {
  self.next_label = self.next_label + 1
  prefix + self.next_label.to_string()
}

/// 向基本块添加块参数值；返回该值编号。
pub fn FuncBuilder::add_block_param(
  self : FuncBuilder,
  block : BlockId,
  ty : Ty,
) -> ValueId {
  let value = self.new_value(ty)
  self.func.blocks[block.to_int()].params.push(value)
  value
}

/// 切换当前基本块。
pub fn FuncBuilder::set_block(self : FuncBuilder, block : BlockId) -> Unit {
  self.current_block = block
}

/// 返回当前基本块编号。
pub fn FuncBuilder::current(self : FuncBuilder) -> BlockId {
  self.current_block
}

/// 新建一个值并登记类型；返回值编号。
pub fn FuncBuilder::new_value(self : FuncBuilder, ty : Ty) -> ValueId {
  let id = ValueId::from_int(self.func.values.length())
  self.func.values.push(ty)
  id
}

/// 查询值类型。
pub fn FuncBuilder::value_ty(self : FuncBuilder, value : ValueId) -> Ty {
  self.func.values[value.to_int()]
}

/// 向当前基本块追加指令。
pub fn FuncBuilder::emit(self : FuncBuilder, instr : Instr) -> Unit {
  if !self.current_block.is_valid() {
    abort("中间表示构造：尚未选择基本块。")
  }
  self.func.blocks[self.current_block.to_int()].instrs.push(instr)
}

/// 判断当前基本块是否已有终止指令。
pub fn FuncBuilder::current_terminated(self : FuncBuilder) -> Bool {
  if !self.current_block.is_valid() {
    return false
  }
  let instrs = self.func.blocks[self.current_block.to_int()].instrs
  if instrs.length() == 0 {
    return false
  }
  is_terminator(instrs[instrs.length() - 1])
}

/// 结束构造并返回函数。
pub fn FuncBuilder::finish(self : FuncBuilder) -> Function {
  self.func
}
