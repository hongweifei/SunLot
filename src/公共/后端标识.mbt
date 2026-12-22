///|
/// 编译器当前注册的唯一原生后端规范标识。
pub const NATIVE_BACKEND_NAME : String = "原生"

///|
/// 取得唯一原生后端规范标识。
pub fn canonical_backend_name() -> String {
  NATIVE_BACKEND_NAME
}
