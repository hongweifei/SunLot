// 编译缓存 · 职责：缓存上下文、共享材料与包级缓存键。

///|
/// 缓存上下文：工程内缓存根目录与本次构建的共享材料。
pub struct CacheContext {
  root : String
  shared : String
}

///|
/// 构造缓存上下文。`shared_material` 由调用方按目标、目标参数、配置档与
/// 优化级别拼出；构建标识与格式版本由本模块追加。
pub fn make_context(
  project_root : String,
  target_text : String,
  profile : String,
  shared_material : String,
) -> CacheContext {
  let shared = CACHE_FORMAT_VERSION +
    "\n" +
    @pub.compiler_build_id() +
    "\n" +
    target_text +
    "\n" +
    profile +
    "\n" +
    shared_material
  {
    root: cache_root(project_root, target_text, profile),
    shared,
  }
}

///|
/// 读取文件内容并给出稳定摘要；文件缺失或不可读时给出占位摘要。
pub fn file_digest(path : String) -> String {
  if !@fs.path_exists(path) {
    return "缺失"
  }
  try {
    @pub.stable_digest_hex(@fs.read_file_to_string(path))
  } catch {
    @fs.IOError(_) => "不可读"
  }
}

///|
/// 包级缓存键：共享材料 + 包路径 + 本包源文件摘要 + 依赖接口摘要。
///
/// 只由内容决定：任一源文件或依赖接口内容变化都会改变键。
pub fn package_key(
  context : CacheContext,
  package_path : String,
  own_files : Array[String],
  dependency_entries : Array[String],
) -> String {
  let builder = StringBuilder()
  builder.write_string(context.shared)
  builder.write_char('\n')
  builder.write_string(package_path)
  builder.write_char('\n')
  for file in own_files {
    builder.write_string(file)
    builder.write_char(':')
    builder.write_string(file_digest(file))
    builder.write_char('\n')
  }
  for entry in dependency_entries {
    builder.write_string(entry)
    builder.write_char('\n')
  }
  cache_key(builder.to_string())
}

///|
/// 依赖包的接口摘要材料：包路径加上其目录内全部接口文件的摘要。
///
/// 接口文件是绑定装载的实际输入，因此用它而非依赖源码来标识依赖内容。
pub fn dependency_entry(package_path : String, interface_files : Array[String]) -> String {
  let builder = StringBuilder()
  builder.write_string(package_path)
  let sorted = interface_files.copy()
  sort_strings(sorted)
  for file in sorted {
    builder.write_char(':')
    builder.write_string(file_digest(file))
  }
  builder.to_string()
}
