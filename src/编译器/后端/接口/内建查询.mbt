/// 后端接口内建查询：直接复用内建目录的分类与降级元数据。

///|
/// 保留原后端查询入口，类型与数据均来自内建目录。
pub using @catalog {
  type BuiltinFamily,
  builtin_family_name,
  builtin_family_of,
  builtin_lowering,
}
