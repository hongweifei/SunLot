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
    compiler_source_digest(project_root) +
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
/// 判断路径是否为目录；不可访问时按非目录处理。
fn is_directory(path : String) -> Bool {
  try {
    @fs.is_dir(path)
  } catch {
    @fs.IOError(_) => false
  }
}

///|
/// 判断文件名是否为参与编译的源文件。
fn is_source_file_name(name : String) -> Bool {
  @pub.text_ends_with(name, ".mbt") || @pub.text_ends_with(name, ".mbti")
}

///|
/// 按文本升序复制排序，保证摘要与目录项顺序无关。
fn sorted_texts(values : Array[String]) -> Array[String] {
  let sorted : Array[String] = []
  for value in values {
    sorted.push(value)
  }
  let mut index = 1
  while index < sorted.length() {
    let item = sorted[index]
    let mut cursor = index - 1
    while cursor >= 0 && @pub.lexical_compare_text(sorted[cursor], item) > 0 {
      sorted[cursor + 1] = sorted[cursor]
      cursor -= 1
    }
    sorted[cursor + 1] = item
    index += 1
  }
  sorted
}

///|
/// 递归收集目录下源文件的路径与内容摘要。
fn collect_source_digests(
  root : String,
  dir : String,
  builder : StringBuilder,
) -> Unit {
  let names : Array[String] = try {
    let view = @fs.read_dir(dir)
    let found : Array[String] = []
    for name in view {
      found.push(name)
    }
    found
  } catch {
    @fs.IOError(_) => return
  }
  for name in sorted_texts(names) {
    let path = @pub.path_join(dir, name)
    if is_directory(path) {
      collect_source_digests(root, path, builder)
    } else if is_source_file_name(name) {
      let text = try {
        @fs.read_file_to_string(path)
      } catch {
        @fs.IOError(_) => ""
      }
      builder.write_string(@pub.relative_path(root, path))
      builder.write_char('\n')
      builder.write_string(@pub.stable_digest_hex(text))
      builder.write_char('\n')
    }
  }
}

///|
/// 从工程根向上查找编译器源码根：同时存在 `moon.mod` 与 `src/编译器` 的目录。
fn find_compiler_source_root(project_root : String) -> String? {
  let mut current = project_root
  let mut steps = 0
  while steps < 64 {
    let module_file = @pub.path_join(current, "moon.mod")
    let source_dir = @pub.path_join(@pub.path_join(current, "src"), "编译器")
    if @fs.path_exists(module_file) && is_directory(source_dir) {
      return Some(current)
    }
    let parent = @pub.path_parent(current)
    if parent.length() == 0 || parent == current {
      return None
    }
    current = parent
    steps += 1
  }
  None
}

///|
/// 编译器自身源码摘要：语义与降级行为由 `src` 下源码决定，
/// 构建标识不随未提交改动变化，故缓存键必须直接纳入源码内容摘要。
/// 找不到源码树时返回空串，缓存键退化为只含构建标识。
pub fn compiler_source_digest(project_root : String) -> String {
  match find_compiler_source_root(project_root) {
    Some(root) => {
      let builder = StringBuilder()
      let module_file = @pub.path_join(root, "moon.mod")
      let module_text = try {
        @fs.read_file_to_string(module_file)
      } catch {
        @fs.IOError(_) => ""
      }
      builder.write_string("moon.mod\n")
      builder.write_string(@pub.stable_digest_hex(module_text))
      builder.write_char('\n')
      for part in ["编译器", "公共", "驱动"] {
        let dir = @pub.path_join(@pub.path_join(root, "src"), part)
        collect_source_digests(root, dir, builder)
      }
      @pub.stable_digest_hex(builder.to_string())
    }
    None => ""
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
