///|
/// 编译器版本、构建标识与版本输出文本。

///|
/// 编译器发布版本号，与仓库根 `VERSION` 文件一致。
pub const COMPILER_VERSION : String = "0.1.0"

///|
/// 当前构建标识，由 `python 工具/版本.py 生成构建标识` 维护。
/// 格式为 `sunlot/<版本>+<开发|发布>.<已提交源码树摘要>`。标识保存在函数体中，
/// 公共签名保持稳定，生成的接口文件与构建标识保持独立。
pub fn compiler_build_id() -> String {
  "sunlot/0.1.0+开发.be1ae37bf847"
}

///|
/// 目标列表的一行文本。
pub fn target_list_text() -> String {
  let names = target_names()
  let builder = StringBuilder()
  for index, name in names {
    if index > 0 {
      builder.write_string("、")
    }
    builder.write_string(name)
  }
  builder.to_string()
}

///|
/// `sun version` 的完整输出：版本、目标列表与构建标识。
pub fn version_text() -> String {
  "sun " +
  COMPILER_VERSION +
  "\n目标列表：" +
  target_list_text() +
  "\n构建标识：" +
  compiler_build_id() +
  "\n"
}
