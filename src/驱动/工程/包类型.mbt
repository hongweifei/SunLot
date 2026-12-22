///|
/// 包类型与后端标识辅助定义。

///|
/// 包类型：库包、可执行包或外部库包。
#derive(Eq, @debug.Debug)
pub(all) enum PackageType {
  Library
  Executable
  ForeignLibrary
}

///|
/// 解析包类型文本。
pub fn parse_package_type(text : String) -> PackageType? {
  match text {
    "library" => Some(PackageType::Library)
    "executable" => Some(PackageType::Executable)
    "foreign_library" => Some(PackageType::ForeignLibrary)
    _ => None
  }
}

///|
/// 包类型规范文本。
pub fn package_type_text(kind : PackageType) -> String {
  match kind {
    PackageType::Library => "library"
    PackageType::Executable => "executable"
    PackageType::ForeignLibrary => "foreign_library"
  }
}
