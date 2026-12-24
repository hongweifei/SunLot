///|
/// 包管理：MoonBit 注册表依赖的增删、同步、依赖树与一致性校验。
///
/// 设计边界（唯一解析路径）：
/// 1. 清单写入由 SunLot 完成——`moon.mod` 的 `import` 区块是唯一权威声明，
///    写入保留原有注释、字段顺序与空行，不做隐式重写。
/// 2. 依赖下载、索引同步与归档校验委托官方 `moon` 命令（`moon add`/`moon remove`/
///    `moon fetch`/`moon update` 与 `moon check --dry-run` 同步步骤）。
/// 3. 解析读取只消费官方产物：项目 `.mooncakes`、`MOON_HOME/registry` 与 `moon.mod`。
/// 因此不存在第二套注册表客户端，也不会在下载失败时静默使用陈旧内容。

///|
/// 一次清单编辑后的依赖变更描述。
pub(all) struct ManifestEdit {
  file : String
  text : String
  dependency : String
}

///|
/// 包管理命令的同步模式。
#derive(Eq, @debug.Debug)
pub(all) enum SyncMode {
  /// 允许访问注册表并同步依赖。
  Online
  /// 只读取本地缓存，不访问网络。
  Offline
  /// 要求本地缓存与声明完全一致，否则失败。
  Frozen
}

///|
/// 把同步模式转换为官方 `moon` 命令附加参数。
pub fn SyncMode::moon_arguments(self : SyncMode) -> Array[String] {
  match self {
    SyncMode::Online => []
    SyncMode::Offline => ["--no-update"]
    SyncMode::Frozen => ["--frozen"]
  }
}

///|
/// 解析 `sun add` 的模块参数：接受 `owner/module`、`owner/module@version`。
pub fn parse_add_module_argument(text : String) -> Result[(String, String?), String] {
  let trimmed = text.trim().to_owned()
  if trimmed.length() == 0 {
    return Err("`sun add` 需要一个注册表模块名：owner/module[@version]。")
  }
  let chars = trimmed.to_array()
  let mut at = -1
  for index, ch in chars {
    if ch == '@' {
      at = index
    }
  }
  if at < 0 {
    match validate_moon_module_name(trimmed) {
      Some(message) => return Err(message)
      None => return Ok((trimmed, None))
    }
  }
  let name = String::from_array(chars[0:at]).trim().to_owned()
  let version = String::from_array(chars[at + 1:chars.length()]).trim().to_owned()
  match validate_moon_module_name(name) {
    Some(message) => return Err(message)
    None => ()
  }
  match validate_moon_version(version) {
    Some(message) => return Err(message)
    None => ()
  }
  Ok((name, Some(version)))
}

///|
/// 判断清单文本是否已声明指定注册表模块。
pub fn moon_manifest_has_dependency(text : String, module_name : String) -> Bool {
  let needle = "\"" + module_name + "@"
  text.contains(needle)
}

///|
/// 在 `moon.mod` 文本的 `import` 区块中插入一条依赖，保留其余内容。
pub fn insert_moon_import(
  text : String,
  module_name : String,
  version : String,
) -> Result[String, String] {
  if moon_manifest_has_dependency(text, module_name) {
    return Err("注册表依赖「" + module_name + "」已存在。")
  }
  let entry = "  \"" + module_name + "@" + version + "\","
  let lines = @pub.text_split_char(@pub.normalize_newlines(text), '\n')
  let output : Array[String] = []
  let mut import_start = -1
  let mut import_end = -1
  for index, line in lines {
    let trimmed = line.trim().to_owned()
    if import_start < 0 && (trimmed == "import {" || trimmed == "import{") {
      import_start = index
      continue
    }
    if import_start >= 0 && import_end < 0 && trimmed.contains("}") {
      import_end = index
    }
  }
  if import_start >= 0 && import_end > import_start {
    for index, line in lines {
      if index == import_end {
        output.push(entry)
      }
      output.push(line)
    }
    return Ok(join_moon_lines(output))
  }
  if import_start >= 0 {
    // 未闭合的 import 区块：交给清单解析给出精确诊断。
    return Err("`import` 区块缺少结束花括号，无法插入依赖。")
  }
  // 没有 import 区块：在文档末尾追加一个新的 import 区块。
  let body = text.trim_end(chars="\n").to_owned()
  let prefix = if body.length() == 0 { "" } else { body + "\n\n" }
  Ok(prefix + "import {\n" + entry + "\n}\n")
}

///|
/// 从 `moon.mod` 文本的 `import` 区块中移除一条依赖，保留其余内容与空行。
pub fn remove_moon_import(
  text : String,
  module_name : String,
) -> Result[String, String] {
  if !moon_manifest_has_dependency(text, module_name) {
    return Err("注册表依赖「" + module_name + "」不存在。")
  }
  let lines = @pub.text_split_char(@pub.normalize_newlines(text), '\n')
  let output : Array[String] = []
  let mut removed = false
  for line in lines {
    let trimmed = line.trim().to_owned()
    if trimmed.starts_with("\"" + module_name + "@") {
      removed = true
      continue
    }
    output.push(line)
  }
  if !removed {
    return Err("注册表依赖「" + module_name + "」不存在。")
  }
  Ok(join_moon_lines(output))
}

///|
/// 以单结尾换行拼接清单行，并去掉因此变空的 `import { }` 区块。
fn join_moon_lines(lines : Array[String]) -> String {
  drop_empty_import_blocks(lines)
  let builder = StringBuilder()
  for line in lines {
    builder.write_string(line)
    builder.write_char('\n')
  }
  let text = builder.to_string().trim_end(chars="\n").to_owned()
  if text.length() == 0 { "" } else { text + "\n" }
}

///|
/// 就地移除只有 `import {` 与 `}` 的空区块，连带其后的空行只保留一个。
fn drop_empty_import_blocks(lines : Array[String]) -> Unit {
  let mut index = 0
  while index + 1 < lines.length() {
    let trimmed = lines[index].trim().to_owned()
    if (trimmed == "import {" || trimmed == "import{") &&
      lines[index + 1].trim().to_owned() == "}" {
      ignore(lines.remove(index))
      ignore(lines.remove(index))
      // 吞并紧随其后的一个空行，避免残留双空行。
      if index < lines.length() && lines[index].trim().to_owned().length() == 0 {
        ignore(lines.remove(index))
      }
      continue
    }
    index = index + 1
  }
}

///|
/// 校验依赖声明是否与本地 `.mooncakes` 安装状态一致。
pub fn missing_installed_modules(
  manifest : MoonModuleManifest,
  roots : PackageRoots,
) -> Array[String] {
  let missing : Array[String] = []
  for dependency in manifest.dependencies {
    let installed = match roots.resolve_package_path(dependency.module_name) {
      Some(root) => root.version == dependency.version
      None => false
    }
    if !installed {
      missing.push(dependency.module_name + "@" + dependency.version)
    }
  }
  missing
}

///|
/// 生成依赖缺失时的确定性诊断。
pub fn missing_dependency_diagnostic(
  manifest_path : String,
  missing : Array[String],
) -> @pub.Diagnostic {
  let builder = StringBuilder()
  for index, entry in missing {
    if index > 0 {
      builder.write_string("、")
    }
    builder.write_string(entry)
  }
  @driver.manifest_diagnostic(
    manifest_path, 1, 1, @driver.SJ_DEPENDENCY,
    "以下注册表依赖尚未安装到本地 .mooncakes： " + builder.to_string() +
    "。请运行 `sun fetch` 或 `moon check` 同步依赖。",
  )
}

///|
/// 生成缓存归档校验失败诊断。
pub fn archive_mismatch_diagnostic(
  module_name : String,
  version : String,
  expected : String,
  actual : String,
) -> @pub.Diagnostic {
  @driver.config_error(
    "注册表缓存归档「" + module_name + "@" + version + "」校验和不一致：索引为 " +
    expected + "，实际为 " + actual + "；请运行 `moon clean --dep-cache` 后重新 fetch。",
  )
}

///|
/// 校验清单声明的全部注册表依赖的缓存归档。
pub fn verify_manifest_archives(
  manifest : MoonModuleManifest,
) -> Result[Unit, Array[@pub.Diagnostic]] {
  let diagnostics : Array[@pub.Diagnostic] = []
  for dependency in manifest.dependencies {
    match check_registry_archive(dependency.module_name, dependency.version) {
      Err(diag) => diagnostics.push(diag)
      Ok(ArchiveCheck::Mismatch(expected, actual)) =>
        diagnostics.push(
          archive_mismatch_diagnostic(
            dependency.module_name, dependency.version, expected, actual,
          ),
        )
      Ok(_) => ()
    }
  }
  if diagnostics.length() > 0 {
    Err(diagnostics)
  } else {
    Ok(())
  }
}

///|
/// 比较语义化版本：主版本段按数值，其余按文本。
pub fn compare_semver(left : String, right : String) -> Int {
  let left_parts = semver_numeric_prefix(left)
  let right_parts = semver_numeric_prefix(right)
  for index in 0..<3 {
    let a = if index < left_parts.length() { left_parts[index] } else { 0 }
    let b = if index < right_parts.length() { right_parts[index] } else { 0 }
    if a != b {
      return if a < b { -1 } else { 1 }
    }
  }
  @pub.lexical_compare_text(left, right)
}

///|
/// 取版本号前三段数字，缺失段按 0 补齐。
fn semver_numeric_prefix(version : String) -> Array[Int] {
  let chars = version.to_array()
  let mut end = chars.length()
  for index in 0..<chars.length() {
    if chars[index] == '-' || chars[index] == '+' {
      end = index
      break
    }
  }
  let body = String::from_array(chars[0:end])
  let parts : Array[Int] = []
  for segment in @pub.text_split_char(body, '.') {
    let mut value = 0
    for ch in segment.to_array() {
      if ch >= '0' && ch <= '9' {
        value = value * 10 + (ch.to_int() - '0'.to_int())
      }
    }
    parts.push(value)
  }
  parts
}
