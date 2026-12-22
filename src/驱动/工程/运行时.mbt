///|
/// 运行库与平台适配层编译清单管理：按目标选择平台目录，收集核心、内建与平台原语源码。

///|
/// 目标对应的平台适配层目录名。
pub fn platform_directory(target : @pub.Target) -> String {
  match target {
    @pub.Target::WindowsX86_64 | @pub.Target::WindowsAarch64 => "Windows"
    @pub.Target::LinuxX86_64 | @pub.Target::LinuxAarch64 => "Linux"
    @pub.Target::MacosX86_64 | @pub.Target::MacosArm64 => "MacOS"
    @pub.Target::BareMetalX86_64 | @pub.Target::BareMetalAarch64 => "BareMetal"
    @pub.Target::Wasm32 => "Wasm"
  }
}

///|
/// 后端驱动当前支持的原生目标三元组集合。
pub fn backend_target_supported(target : @pub.Target) -> Bool {
  match target {
    @pub.Target::LinuxX86_64
    | @pub.Target::LinuxAarch64
    | @pub.Target::WindowsX86_64
    | @pub.Target::WindowsAarch64
    | @pub.Target::MacosX86_64
    | @pub.Target::MacosArm64
    | @pub.Target::BareMetalX86_64
    | @pub.Target::BareMetalAarch64 => true
    _ => false
  }
}

///|
/// 判断目录是否为包含核心、内建与平台源码的规范运行库根目录。
fn is_runtime_root_directory(directory : String) -> Bool {
  if directory.length() == 0 || !@fs.path_exists(directory) {
    return false
  }
  let is_directory = try @fs.is_dir(directory) catch { _ => false }
  if !is_directory {
    return false
  }
  @fs.path_exists(@pub.path_join(directory, "核心")) &&
  @fs.path_exists(@pub.path_join(directory, "内建")) &&
  @fs.path_exists(@pub.path_join(directory, "平台"))
}

///|
/// 构造运行库目录定位失败的输入诊断。
fn runtime_root_missing_error(tried : Array[String]) -> @pub.Diagnostic {
  let builder = StringBuilder()
  for index, path in tried {
    if index > 0 {
      builder.write_string("、")
    }
    builder.write_string("「" + path + "」")
  }
  @driver.input_error(
    "<运行库>",
    @driver.SF_READ_SOURCE,
    "无法定位运行库源码目录：请设置环境变量「SUN_RUNTIME_DIR」，或在可执行文件所在仓库/发行布局与当前目录的「运行库」目录中提供「核心」「内建」与「平台」源码；已检查：" +
    builder.to_string(),
  )
}

///|
/// 按规范顺序定位运行库源码根目录：
/// 环境变量 `SUN_RUNTIME_DIR` > 可执行文件相对路径 > 当前目录 `运行库/`。
pub fn resolve_runtime_root() -> Result[String, @pub.Diagnostic] {
  let tried : Array[String] = []
  match @env.get_env_var("SUN_RUNTIME_DIR") {
    Some(directory) =>
      if directory.length() > 0 {
        tried.push(directory)
        if is_runtime_root_directory(directory) {
          return Ok(directory)
        }
        return Err(
          @driver.input_error(
            directory,
            @driver.SF_READ_SOURCE,
            "无法读取环境变量 SUN_RUNTIME_DIR 指定的运行库源码目录「" + directory +
            "」：路径不存在或缺少「核心」「内建」与「平台」目录。",
          ),
        )
      }
    None => ()
  }
  let cwd = match @env.current_dir() {
    Some(directory) => @pub.normalize_slashes(directory)
    None => ""
  }
  let args = @env.args()
  if args.length() > 0 {
    let executable = args[0]
    let normalized_executable = @pub.normalize_slashes(executable)
    let mut exe_dir = @pub.path_parent(normalized_executable)
    if exe_dir.length() == 0 || exe_dir == executable {
      if cwd.length() > 0 {
        exe_dir = cwd
      }
    }
    let mut directory = exe_dir
    let mut depth = 0
    while directory.length() > 0 && depth < 12 {
      depth = depth + 1
      let root_candidate = @pub.path_join(directory, "运行库")
      tried.push(root_candidate)
      if is_runtime_root_directory(root_candidate) {
        return Ok(root_candidate)
      }
      let runtime_candidate = @pub.path_join(directory, "lib/runtime")
      tried.push(runtime_candidate)
      if is_runtime_root_directory(runtime_candidate) {
        return Ok(runtime_candidate)
      }
      if directory == "/" || directory == "." {
        break
      }
      let chars = directory.to_array()
      if chars.length() == 2 && chars[1] == ':' {
        break
      }
      let parent = @pub.path_parent(directory)
      if parent.length() == 0 || parent == directory {
        break
      }
      directory = parent
    }
  }
  if cwd.length() > 0 {
    let cwd_candidate = @pub.path_join(cwd, "运行库")
    tried.push(cwd_candidate)
    if is_runtime_root_directory(cwd_candidate) {
      return Ok(cwd_candidate)
    }
  }
  Err(runtime_root_missing_error(tried))
}

///|
/// 判断文件名是否为运行库测试声明文件；普通运行库编译清单只包含生产源文件。
fn is_runtime_test_source(name : String) -> Bool {
  @pub.text_ends_with(name, "_test.sun")
}

///|
/// 收集目录内的 `.sun` 源文件（递归），按路径字典序稳定排序；目录不存在时返回空数组。
fn collect_sunlot_directory(directory : String) -> Array[String] {
  let files : Array[String] = []
  if !@fs.path_exists(directory) {
    return files
  }
  let is_directory = try @fs.is_dir(directory) catch { _ => false }
  if !is_directory {
    return files
  }
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    let full = @pub.path_join(directory, name)
    let child_is_directory = try @fs.is_dir(full) catch { _ => false }
    if child_is_directory {
      if !@driver.skip_directory_name(name) {
        for nested in collect_sunlot_directory(full) {
          files.push(nested)
        }
      }
    } else if @driver.is_sunlot_source(name) && !is_runtime_test_source(name) {
      files.push(full)
    }
  }
  files
}

///|
/// 仅收集目录直接包含的 `.sun` 源文件，按路径字典序稳定排序。
fn collect_sunlot_flat(directory : String) -> Array[String] {
  let files : Array[String] = []
  if !@fs.path_exists(directory) {
    return files
  }
  let is_directory = try @fs.is_dir(directory) catch { _ => false }
  if !is_directory {
    return files
  }
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    let full = @pub.path_join(directory, name)
    let child_is_directory = try @fs.is_dir(full) catch { _ => false }
    if !child_is_directory && @driver.is_sunlot_source(name) && !is_runtime_test_source(name) {
      files.push(full)
    }
  }
  files
}

///|
/// 目标对应的平台适配层源文件目录（相对运行库根）。
pub fn platform_source_directory_name(target : @pub.Target) -> String? {
  match target {
    @pub.Target::WindowsX86_64 | @pub.Target::WindowsAarch64 => Some("平台/Windows")
    @pub.Target::LinuxX86_64 => Some("平台/Linux/x86_64")
    @pub.Target::LinuxAarch64 => Some("平台/Linux/aarch64")
    @pub.Target::MacosX86_64 => Some("平台/MacOS/x86_64")
    @pub.Target::MacosArm64 => Some("平台/MacOS/aarch64")
    @pub.Target::BareMetalX86_64 => Some("平台/BareMetal/x86_64")
    @pub.Target::BareMetalAarch64 => Some("平台/BareMetal/aarch64")
    @pub.Target::Wasm32 => None
  }
}

///|
/// 按目标生成运行库核心与平台适配层源文件清单。
pub fn runtime_source_lists(
  runtime_root : String,
  target : @pub.Target,
) -> Result[(Array[String], Array[String]), @pub.Diagnostic] {
  let platform_relative = match platform_source_directory_name(target) {
    Some(value) => value
    None =>
      return Err(
        @driver.backend_diagnostic(
          @driver.SB_UNKNOWN_TARGET,
           "当前后端不支持目标「" +
          @pub.target_text(target) +
           "」：请选择受支持的原生目标。",
        ),
      )
  }
  if !@fs.path_exists(runtime_root) {
    return Err(
      @driver.input_error(
        runtime_root,
        @driver.SF_READ_SOURCE,
        "无法读取运行库源码目录「" + runtime_root + "」：路径不存在。",
      ),
    )
  }
  let core_dir = @pub.path_join(runtime_root, "核心")
  let builtin_dir = @pub.path_join(runtime_root, "内建")
  let platform_dir = @pub.path_join(runtime_root, platform_relative)
  if !@fs.path_exists(core_dir) {
    return Err(
      @driver.input_error(
        core_dir,
        @driver.SF_READ_SOURCE,
        "无法读取运行库核心目录「" + core_dir + "」：路径不存在。",
      ),
    )
  }
  if !@fs.path_exists(builtin_dir) {
    return Err(
      @driver.input_error(
        builtin_dir,
        @driver.SF_READ_SOURCE,
        "无法读取运行库内建目录「" + builtin_dir + "」：路径不存在。",
      ),
    )
  }
  if !@fs.path_exists(platform_dir) {
    return Err(
      @driver.input_error(
        platform_dir,
        @driver.SF_READ_SOURCE,
        "无法读取目标「" +
        @pub.target_text(target) +
        "」的平台适配层目录「" +
        platform_dir +
        "」：路径不存在。",
      ),
    )
  }
  let core_files = collect_sunlot_directory(core_dir)
  for path in collect_sunlot_directory(builtin_dir) {
    core_files.push(path)
  }
  let platform_files = collect_sunlot_flat(platform_dir)
  if core_files.length() == 0 {
    return Err(
      @driver.input_error(
        core_dir,
        @driver.SF_READ_SOURCE,
        "运行库核心与内建目录不包含 .sun 源文件。",
      ),
    )
  }
  if platform_files.length() == 0 {
    return Err(
      @driver.input_error(
        platform_dir,
        @driver.SF_READ_SOURCE,
        "平台适配层目录「" + platform_dir + "」不包含 .sun 源文件。",
      ),
    )
  }
  Ok((core_files, platform_files))
}
