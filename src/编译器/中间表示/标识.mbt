/// 中间表示模块级实体标识。
///
/// 类型、函数、全局、常量与外部声明使用独立的新类型包装编号，避免不同表
/// 的裸整数互相混用。边界转换统一经 `from_int`/`to_int` 完成，调试输出使用
/// `text` 辅助函数。

#derive(Eq, Hash, Compare)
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

#derive(Eq, Hash, Compare)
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

#derive(Eq, Hash, Compare)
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

#derive(Eq, Hash, Compare)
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

#derive(Eq, Hash, Compare)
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
