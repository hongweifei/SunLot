///|
/// MoonBit 注册表与工具链的只读访问层：安装目录布局、索引记录、缓存归档校验
/// 与官方 `moon` 可执行文件定位。
///
/// 本文件不实现网络客户端。注册表下载、索引同步、校验和验证与压缩包解压
/// 全部由官方 `moon` 命令完成；SunLot 只读取其结果：
///   - `MOON_HOME/registry/index/user/<所有者>/<模块>.index`：JSONL 发布记录
///   - `MOON_HOME/registry/cache/<所有者>/<模块>/<版本>.zip`：已校验归档
///   - `MOON_HOME/lib/core`：标准库源码根
/// 因此 `sun` 不承担第二套注册表语义，也不会出现半可用状态。

///|
/// 注册表索引中的一条发布记录。
pub(all) struct RegistryRelease {
  module_name : String
  version : String
  checksum : String
  dependencies : Array[(String, String)]
  yanked : Bool
}

///|
/// 缓存归档校验结果。
#derive(Eq, @debug.Debug)
pub(all) enum ArchiveCheck {
  /// 缓存缺失。
  Missing
  /// 缓存存在且校验和与索引一致。
  Verified(String)
  /// 缓存存在但校验和与索引不一致。
  Mismatch(String, String)
  /// 索引缺少该版本的校验和，无法校验。
  Unverifiable
}

///|
/// 规范化非空目录路径：统一斜杠、转为绝对路径并移除尾部多余斜杠。
fn normalize_moon_root(text : String) -> String? {
  let trimmed = text.trim().to_owned()
  if trimmed.length() == 0 {
    return None
  }
  let normalized = @pub.normalize_slashes(trimmed)
  let absolute = absolute_path(normalized)
  let chars = absolute.to_array()
  let mut end = chars.length()
  while end > 1 && chars[end - 1] == '/' {
    // 保留盘符根（如 `C:/`）与 POSIX 根 `/`。
    if end == 3 && chars[1] == ':' {
      break
    }
    end = end - 1
  }
  Some(String::from_array(chars[0:end]))
}

///|
/// 由用户主目录推导默认 MoonBit 安装目录：优先 `HOME`，其次 `USERPROFILE`。
fn moon_default_home() -> String? {
  let candidates : Array[String?] = [
    @env.get_env_var("HOME"),
    @env.get_env_var("USERPROFILE"),
  ]
  for candidate in candidates {
    match candidate {
      Some(value) =>
        match normalize_moon_root(value) {
          Some(home) => return Some(@pub.path_join(home, ".moon"))
          None => ()
        }
      None => ()
    }
  }
  None
}

///|
/// 读取 `MOON_HOME`；未设置、空白或未配置主目录时回退到用户目录下的 `.moon`。
pub fn moon_home_root() -> String? {
  match @env.get_env_var("MOON_HOME") {
    Some(value) =>
      match normalize_moon_root(value) {
        Some(root) => Some(root)
        None => moon_default_home()
      }
    None => moon_default_home()
  }
}

///|
/// 解析 MoonBit 工具链根目录：显式 `MOON_TOOLCHAIN_ROOT` 优先，否则使用安装目录。
pub fn moon_toolchain_root() -> String? {
  match @env.get_env_var("MOON_TOOLCHAIN_ROOT") {
    Some(value) =>
      match normalize_moon_root(value) {
        Some(root) => Some(root)
        None => moon_home_root()
      }
    None => moon_home_root()
  }
}

///|
/// 按优先级列出核心库目录候选：`MOON_CORE_OVERRIDE`、工具链 `lib/core`
/// 与安装目录 `lib/core`。去重后保持固定顺序。
pub fn moon_core_root_candidates() -> Array[String] {
  let candidates : Array[String] = []
  let push_candidate = fn(path : String) {
    for existing in candidates {
      if existing == path {
        return
      }
    }
    candidates.push(path)
  }
  match @env.get_env_var("MOON_CORE_OVERRIDE") {
    Some(value) =>
      match normalize_moon_root(value) {
        Some(path) => push_candidate(path)
        None => ()
      }
    None => ()
  }
  match moon_toolchain_root() {
    Some(root) => push_candidate(@pub.path_join(@pub.path_join(root, "lib"), "core"))
    None => ()
  }
  match moon_home_root() {
    Some(root) => push_candidate(@pub.path_join(@pub.path_join(root, "lib"), "core"))
    None => ()
  }
  candidates
}

///|
/// 判断目录存在且为目录。
fn moon_root_directory_exists(path : String) -> Bool {
  @fs.path_exists(path) && (try @fs.is_dir(path) catch { _ => false })
}

///|
/// 定位当前 MoonBit 工具链的核心库源码根目录。
/// 显式 `MOON_CORE_OVERRIDE` 优先，其次 `MOON_TOOLCHAIN_ROOT/lib/core` 与
/// `MOON_HOME/lib/core`（默认主目录 `~/.moon/lib/core`）。
pub fn resolve_moon_core_root() -> String? {
  for candidate in moon_core_root_candidates() {
    if moon_root_directory_exists(candidate) {
      return Some(candidate)
    }
  }
  None
}

///|
/// 生成核心库缺失时的精确诊断文本，列出实际检查过的候选路径。
pub fn moon_core_root_diagnostic_text() -> String {
  let builder = StringBuilder()
  builder.write_string("未定位到 MoonBit 核心库目录 lib/core；已检查路径：")
  let candidates = moon_core_root_candidates()
  if candidates.length() == 0 {
    builder.write_string("（无法确定用户主目录，请设置 MOON_HOME 或 HOME/USERPROFILE）")
  } else {
    for index, candidate in candidates {
      if index > 0 {
        builder.write_string("、")
      }
      builder.write_string(candidate)
    }
  }
  builder.write_string(
    "。请安装 MoonBit 工具链，或设置 MOON_HOME 指向包含 lib/core 的安装目录。",
  )
  builder.to_string()
}

///|
/// 注册表索引的 `user` 目录。
pub fn registry_index_user_root() -> String? {
  match moon_home_root() {
    Some(home) => Some(@pub.path_join(@pub.path_join(home, "registry/index"), "user"))
    None => None
  }
}

///|
/// 注册表归档缓存根目录。
pub fn registry_cache_root() -> String? {
  match moon_home_root() {
    Some(home) => Some(@pub.path_join(@pub.path_join(home, "registry"), "cache"))
    None => None
  }
}

///|
/// 由模块名推导注册表索引文件路径：`index/user/<所有者>/<模块…>.index`。
pub fn registry_index_file(module_name : String) -> String? {
  let base = match registry_index_user_root() {
    Some(value) => value
    None => return None
  }
  let segments = @pub.text_split_char(module_name, '/')
  if segments.length() < 2 {
    return None
  }
  let owner = segments[0]
  let mut module_path = segments[1]
  for index in 2..<segments.length() {
    module_path = module_path + "/" + segments[index]
  }
  Some(@pub.path_join(@pub.path_join(base, owner), module_path + ".index"))
}

///|
/// 由模块名与版本推导注册表归档缓存路径。
pub fn registry_archive_path(
  module_name : String,
  version : String,
) -> String? {
  let base = match registry_cache_root() {
    Some(value) => value
    None => return None
  }
  let segments = @pub.text_split_char(module_name, '/')
  if segments.length() < 2 {
    return None
  }
  let owner = segments[0]
  let mut module_path = segments[1]
  for index in 2..<segments.length() {
    module_path = module_path + "/" + segments[index]
  }
  Some(
    @pub.path_join(
      @pub.path_join(@pub.path_join(base, owner), module_path),
      version + ".zip",
    ),
  )
}

///|
/// 读取 JSON 对象中的字符串字段；缺失或类型不符返回 None。
fn registry_field_string(
  object : Map[String, @json.Json],
  key : String,
) -> String? {
  match object.get(key) {
    Some(@json.Json::String(value)) => Some(value)
    _ => None
  }
}

///|
/// 读取 JSON 对象中的布尔字段；缺失或类型不符按假处理。
fn registry_field_bool(
  object : Map[String, @json.Json],
  key : String,
) -> Bool {
  match object.get(key) {
    Some(@json.Json::True) => true
    _ => false
  }
}

///|
/// 读取发布记录的 `deps` 表：`{ "owner/module": "版本" }`。
fn registry_field_dependencies(
  object : Map[String, @json.Json],
) -> Result[Array[(String, String)], @pub.Diagnostic] {
  let fields = match object.get("deps") {
    Some(@json.Json::Object(fields)) => fields
    Some(@json.Json::Null) => return Ok([])
    None => return Ok([])
    Some(other) =>
      return Err(
        @driver.config_error(
          "注册表索引的 deps 字段应为对象，实际为 " +
          @json.Json::stringify(other) + "。",
        ),
      )
  }
  let result : Array[(String, String)] = []
  for key, item in fields {
    match item {
      @json.Json::String(version) => result.push((key, version))
      _ =>
        return Err(
          @driver.config_error(
            "注册表索引 deps 字段「" + key + "」的版本应为字符串。",
          ),
        )
    }
  }
  result.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.0, right.0)
  })
  Ok(result)
}

///|
/// 解析注册表索引中的一行发布记录；格式非法时给出精确诊断，
/// 不做跳过坏行的宽松处理。
fn parse_registry_release_line(
  module_name : String,
  path : String,
  line_number : Int,
  line : String,
) -> Result[RegistryRelease, @pub.Diagnostic] {
  let parsed = try {
    @json.parse(line)
  } catch {
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          path, line_number, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表索引第 " + line_number.to_string() + " 行不是合法 JSON。",
        ),
      )
  }
  let object = match parsed {
    @json.Json::Object(fields) => fields
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          path, line_number, 1, @driver.SJ_MANIFEST_SYNTAX,
          "注册表索引第 " + line_number.to_string() + " 行应为 JSON 对象。",
        ),
      )
  }
  let version = match registry_field_string(object, "version") {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          path, line_number, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表索引第 " + line_number.to_string() + " 行缺少 version 字段。",
        ),
      )
  }
  let checksum = match registry_field_string(object, "checksum") {
    Some(value) => value
    None =>
      return Err(
        @driver.manifest_diagnostic(
          path, line_number, 1, @driver.SJ_MANIFEST_FIELD,
          "注册表发布「" + module_name + "@" + version + "」缺少 checksum 字段。",
        ),
      )
  }
  let dependencies = match registry_field_dependencies(object) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  Ok({
    module_name,
    version,
    checksum,
    dependencies,
    yanked: registry_field_bool(object, "yanked"),
  })
}

///|
/// 读取注册表索引中某模块的全部发布记录；索引缺失时返回空表。
pub fn read_registry_releases(
  module_name : String,
) -> Result[Array[RegistryRelease], @pub.Diagnostic] {
  let path = match registry_index_file(module_name) {
    Some(value) => value
    None =>
      return Err(
        @driver.config_error(
          "注册表索引路径无法确定：模块名「" + module_name + "」不是 owner/module 形式。",
        ),
      )
  }
  if !@fs.path_exists(path) {
    return Ok([])
  }
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, "注册表索引") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let releases : Array[RegistryRelease] = []
  let mut line_number = 0
  for line in @pub.text_split_char(@pub.normalize_newlines(text), '\n') {
    line_number = line_number + 1
    let trimmed = line.trim().to_owned()
    if trimmed.length() == 0 {
      continue
    }
    let release = match parse_registry_release_line(
      module_name, path, line_number, trimmed,
    ) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    releases.push(release)
  }
  Ok(releases)
}

///|
/// 在发布记录中查找指定版本。
pub fn find_registry_release(
  releases : Array[RegistryRelease],
  version : String,
) -> RegistryRelease? {
  for release in releases {
    if release.version == version {
      return Some(release)
    }
  }
  None
}

///|
/// 校验注册表缓存归档：比对归档 SHA-256 与索引记录的校验和。
pub fn check_registry_archive(
  module_name : String,
  version : String,
) -> Result[ArchiveCheck, @pub.Diagnostic] {
  let path = match registry_archive_path(module_name, version) {
    Some(value) => value
    None => return Ok(ArchiveCheck::Unverifiable)
  }
  if !@fs.path_exists(path) {
    return Ok(ArchiveCheck::Missing)
  }
  let releases = match read_registry_releases(module_name) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let expected = match find_registry_release(releases, version) {
    Some(release) =>
      if release.checksum.length() == 0 {
        return Ok(ArchiveCheck::Unverifiable)
      } else {
        release.checksum
      }
    None => return Ok(ArchiveCheck::Unverifiable)
  }
  let bytes = try {
    @fs.read_file_to_bytes(path)
  } catch {
    @fs.IOError(message) =>
      return Err(
        @driver.input_error(
          path, @driver.SF_READ_CONFIG, "无法读取缓存归档「" + path + "」：" + message,
        ),
      )
  }
  let actual = @driver.sha256_bytes(bytes)
  if actual == expected {
    Ok(ArchiveCheck::Verified(actual))
  } else {
    Ok(ArchiveCheck::Mismatch(expected, actual))
  }
}

///|
/// 定位官方 `moon` 可执行文件：`MOON_HOME/bin` 优先，其次按 PATH 查找。
pub fn resolve_moon_executable() -> String? {
  let candidates_names : Array[String] = ["moon", "moon.exe"]
  match moon_home_root() {
    Some(home) => {
      for name in candidates_names {
        let candidate = @pub.path_join(@pub.path_join(home, "bin"), name)
        if @fs.path_exists(candidate) {
          return Some(candidate)
        }
      }
      None
    }
    None => {
      match @env.get_env_var("PATH") {
        Some(path_value) => {
          let separator = if path_value.contains(";") { ';' } else { ':' }
          for directory in @pub.text_split_char(path_value, separator) {
            let trimmed = directory.trim().to_owned()
            if trimmed.length() == 0 {
              continue
            }
            for name in candidates_names {
              let candidate = @pub.path_join(trimmed, name)
              if @fs.path_exists(candidate) {
                return Some(candidate)
              }
            }
          }
          None
        }
        None => None
      }
    }
  }
}
