/// 中间表示模块级实体标识。
///
/// 类型、函数、全局、常量与外部声明使用独立的新类型包装编号，避免不同表
/// 的裸整数互相混用。边界转换统一经 `from_int`/`to_int` 完成，调试输出使用
/// `text` 辅助函数。

#derive(Eq, Hash, Compare, Debug)
pub(all) struct TypeId(Int)

pub fn TypeId::from_int(raw : Int) -> TypeId {
  TypeId(raw)
}

pub fn TypeId::to_int(self : TypeId) -> Int {
  self.0
}

pub fn TypeId::is_valid(self : TypeId) -> Bool {
  self.0 >= 0
}

pub fn TypeId::text(self : TypeId) -> String {
  self.0.to_string()
}

#derive(Eq, Hash, Compare, Debug)
pub(all) struct FunctionId(Int)

pub fn FunctionId::from_int(raw : Int) -> FunctionId {
  FunctionId(raw)
}

pub fn FunctionId::to_int(self : FunctionId) -> Int {
  self.0
}

pub fn FunctionId::is_valid(self : FunctionId) -> Bool {
  self.0 >= 0
}

pub fn FunctionId::text(self : FunctionId) -> String {
  self.0.to_string()
}

#derive(Eq, Hash, Compare, Debug)
pub(all) struct GlobalId(Int)

pub fn GlobalId::from_int(raw : Int) -> GlobalId {
  GlobalId(raw)
}

pub fn GlobalId::to_int(self : GlobalId) -> Int {
  self.0
}

pub fn GlobalId::is_valid(self : GlobalId) -> Bool {
  self.0 >= 0
}

pub fn GlobalId::text(self : GlobalId) -> String {
  self.0.to_string()
}

#derive(Eq, Hash, Compare, Debug)
pub(all) struct ConstantId(Int)

pub fn ConstantId::from_int(raw : Int) -> ConstantId {
  ConstantId(raw)
}

pub fn ConstantId::to_int(self : ConstantId) -> Int {
  self.0
}

pub fn ConstantId::is_valid(self : ConstantId) -> Bool {
  self.0 >= 0
}

pub fn ConstantId::text(self : ConstantId) -> String {
  self.0.to_string()
}

#derive(Eq, Hash, Compare, Debug)
pub(all) struct ExternalId(Int)

pub fn ExternalId::from_int(raw : Int) -> ExternalId {
  ExternalId(raw)
}

pub fn ExternalId::to_int(self : ExternalId) -> Int {
  self.0
}

pub fn ExternalId::is_valid(self : ExternalId) -> Bool {
  self.0 >= 0
}

pub fn ExternalId::text(self : ExternalId) -> String {
  self.0.to_string()
}

/// 函数内静态单赋值值编号。
#derive(Eq, Hash, Compare, Debug)
pub(all) struct ValueId(Int)

pub fn ValueId::from_int(raw : Int) -> ValueId {
  ValueId(raw)
}

pub fn ValueId::to_int(self : ValueId) -> Int {
  self.0
}

pub fn ValueId::is_valid(self : ValueId) -> Bool {
  self.0 >= 0
}

pub fn ValueId::text(self : ValueId) -> String {
  "%" + self.0.to_string()
}

/// 函数内槽位编号。
#derive(Eq, Hash, Compare, Debug)
pub(all) struct SlotId(Int)

pub fn SlotId::from_int(raw : Int) -> SlotId {
  SlotId(raw)
}

pub fn SlotId::to_int(self : SlotId) -> Int {
  self.0
}

pub fn SlotId::is_valid(self : SlotId) -> Bool {
  self.0 >= 0
}

pub fn SlotId::text(self : SlotId) -> String {
  "槽" + self.0.to_string()
}

/// 函数内清理动作表编号。
#derive(Eq, Hash, Compare, Debug)
pub(all) struct CleanupId(Int)

pub fn CleanupId::from_int(raw : Int) -> CleanupId {
  CleanupId(raw)
}

pub fn CleanupId::to_int(self : CleanupId) -> Int {
  self.0
}

pub fn CleanupId::is_valid(self : CleanupId) -> Bool {
  self.0 >= 0
}

pub fn CleanupId::text(self : CleanupId) -> String {
  "清理" + self.0.to_string()
}

/// 函数内基本块编号。
#derive(Eq, Hash, Compare, Debug)
pub(all) struct BlockId(Int)

pub fn BlockId::from_int(raw : Int) -> BlockId {
  BlockId(raw)
}

pub fn BlockId::to_int(self : BlockId) -> Int {
  self.0
}

pub fn BlockId::is_valid(self : BlockId) -> Bool {
  self.0 >= 0
}

pub fn BlockId::text(self : BlockId) -> String {
  "块" + self.0.to_string()
}
