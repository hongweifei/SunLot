///|
/// MoonBit 官方清单只读解析：`moon.mod`（模块）与 `moon.work`（工作区）。
///
/// SunLot 不维护自有注册表，模块依赖语义完全沿用 MoonBit 生态约定：
/// `moon.mod` 的 `import { "owner/module@version", ... }` 声明注册表依赖，
/// `moon.work` 的 `members` 声明工作区模块根。本文件只负责解析与校验，
/// 不负责下载；下载由官方 `moon` 命令完成（见包管理命令）。

///|
/// `moon.mod` 中声明的一条注册表依赖。
pub(all) struct MoonDependency {
  module_name : String
  version : String
  line : Int
  column : Int
}

///|
/// 解析后的 `moon.mod` 模块清单。
pub(all) struct MoonModuleManifest {
  file : String
  name : String
  version : String
  source_dir : String
  license : String
  description : String
  preferred_target : String?
  supported_targets : Array[String]
  dependencies : Array[MoonDependency]
}

///|
/// 解析后的 `moon.work` 工作区清单。
pub(all) struct MoonWorkspaceManifest {
  file : String
  members : Array[String]
}

///|
/// MoonBit 清单解析游标：原始文本、字符数组与当前行号。
struct MoonManifestCursor {
  text : String
  chars : Array[Char]
  mut index : Int
  mut line : Int
  file : String
}

///|
/// 构造清单解析游标。
fn moon_manifest_cursor(file : String, text : String) -> MoonManifestCursor {
  let cleaned = strip_manifest_comments(text)
  { text: cleaned, chars: cleaned.to_array(), index: 0, line: 1, file }
}

///|
/// 构造 MoonBit 清单语法诊断。
fn moon_manifest_error(
  file : String,
  line : Int,
  column : Int,
  message : String,
) -> @pub.Diagnostic {
  @driver.manifest_diagnostic(file, line, column, @driver.SJ_MANIFEST_SYNTAX, message)
}

///|
/// 构造 MoonBit 清单字段诊断。
fn moon_manifest_field_error(
  file : String,
  line : Int,
  column : Int,
  message : String,
) -> @pub.Diagnostic {
  @driver.manifest_diagnostic(file, line, column, @driver.SJ_MANIFEST_FIELD, message)
}

///|
/// 统计文本前 offset 个字符所处的行号。
fn moon_line_at(text : String, offset : Int) -> Int {
  let chars = text.to_array()
  let mut line = 1
  let mut index = 0
  while index < offset && index < chars.length() {
    if chars[index] == '\n' {
      line = line + 1
    }
    index = index + 1
  }
  line
}

///|
/// 前进一个字符并维护行号。
fn MoonManifestCursor::advance(self : MoonManifestCursor) -> Unit {
  if self.index < self.chars.length() {
    if self.chars[self.index] == '\n' {
      self.line = self.line + 1
    }
    self.index = self.index + 1
  }
}

///|
/// 跳过空白字符。
fn MoonManifestCursor::skip_space(self : MoonManifestCursor) -> Unit {
  while self.index < self.chars.length() &&
    (self.chars[self.index] == ' ' || self.chars[self.index] == '\t' ||
    self.chars[self.index] == '\r' || self.chars[self.index] == '\n') {
    self.advance()
  }
}

///|
/// 判断字符是否可作为键名组成字符。
fn is_moon_key_char(ch : Char) -> Bool {
  (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
  (ch >= '0' && ch <= '9') || ch == '_' || ch == '-'
}

///|
/// 读取键名；当前游标应位于键名首个字符。
fn MoonManifestCursor::read_key(self : MoonManifestCursor) -> String {
  let begin = self.index
  while self.index < self.chars.length() && is_moon_key_char(self.chars[self.index]) {
    self.advance()
  }
  String::from_array(self.chars[begin:self.index])
}

///|
/// 跳过 `{` 与 `}` 之间的内容，返回是否闭合。
fn MoonManifestCursor::skip_block(self : MoonManifestCursor) -> Bool {
  let mut depth = 1
  let mut in_string = false
  while self.index < self.chars.length() && depth > 0 {
    let ch = self.chars[self.index]
    if ch == '"' {
      in_string = !in_string
    } else if !in_string {
      if ch == '{' {
        depth = depth + 1
      } else if ch == '}' {
        depth = depth - 1
      }
    }
    self.advance()
  }
  depth == 0
}

///|
/// 读取一个字符串值。
fn MoonManifestCursor::read_string(
  self : MoonManifestCursor,
) -> Result[String, @pub.Diagnostic] {
  let (value, next) = match read_quoted_string(self.chars, self.index) {
    Ok(pair) => pair
    Err(message) =>
      return Err(
        moon_manifest_error(self.file, self.line, self.index + 1, message),
      )
  }
  while self.index < next {
    self.advance()
  }
  Ok(value)
}

///|
/// 读取字符串数组；元素之间的逗号可选。
fn MoonManifestCursor::read_string_array(
  self : MoonManifestCursor,
) -> Result[Array[String], @pub.Diagnostic] {
  let values : Array[String] = []
  // 跳过 '['
  self.advance()
  while true {
    self.skip_space()
    if self.index >= self.chars.length() {
      return Err(
        moon_manifest_error(self.file, self.line, self.index + 1, "数组缺少结束方括号。"),
      )
    }
    if self.chars[self.index] == ']' {
      self.advance()
      break
    }
    if self.chars[self.index] == '"' {
      match self.read_string() {
        Ok(value) => values.push(value)
        Err(diag) => return Err(diag)
      }
    } else {
      let token = self.read_key()
      if token.length() > 0 {
        values.push(token)
      }
    }
    self.skip_space()
    if self.index < self.chars.length() && self.chars[self.index] == ',' {
      self.advance()
    }
  }
  Ok(values)
}

///|
/// 校验模块自身声明的名字：允许 MoonBit 旧式本地名（如 `sunlot`），
/// 但拒绝空名、绝对路径、`.`/`..` 前缀与空白。
pub fn validate_moon_module_declaration(name : String) -> String? {
  if name.length() == 0 {
    return Some("模块名不能为空。")
  }
  if @pub.text_starts_with(name, "/") || @pub.text_starts_with(name, ".") ||
    name.contains("\\") || name.contains(" ") || name.contains("\t") {
    return Some("模块名「" + name + "」不能是路径或包含空白。")
  }
  for segment in @pub.text_split_char(name, '/') {
    if segment.length() == 0 {
      return Some("模块名「" + name + "」包含空路径段。")
    }
  }
  None
}

///|
/// 校验注册表依赖引用：必须是 `owner/module` 形式，不允许空白、路径分隔符写本地路径。
pub fn validate_moon_module_name(name : String) -> String? {
  if name.length() == 0 {
    return Some("模块名不能为空。")
  }
  if @pub.text_starts_with(name, ".") || @pub.text_starts_with(name, "/") {
    return Some("模块名不能是本地路径「" + name + "」；注册表依赖只接受 owner/module 形式。")
  }
  // MoonBit 仍接受旧式本地模块名（如 `sunlot`）：它们在 moon.work 工作区内解析，
  // `@version` 被忽略。因此只拒绝空段、绝对路径与非法字符，不强制所有者前缀。
  let segments = @pub.text_split_char(name, '/')
  for segment in segments {
    if segment.length() == 0 {
      return Some("模块名「" + name + "」包含空路径段。")
    }
    for ch in segment.to_array() {
      if ch == ' ' || ch == '\t' || ch == '\\' || ch == ':' || ch == '@' {
        return Some("模块名「" + name + "」包含非法字符。")
      }
    }
  }
  None
}

///|
/// 校验语义化版本：三段数字主体，可选 `-` 预发布后缀与 `+` 构建后缀。
pub fn validate_moon_version(version : String) -> String? {
  if version.length() == 0 {
    return Some("版本号不能为空。")
  }
  let body = match version.find("-") {
    Some(index) =>
      String::from_array(version.to_array()[0:index.to_int()])
    None =>
      match version.find("+") {
        Some(index) =>
          String::from_array(version.to_array()[0:index.to_int()])
        None => version
      }
  }
  let parts = @pub.text_split_char(body, '.')
  if parts.length() != 3 {
    return Some("版本号「" + version + "」不符合语义化版本 2.0.0（应为 x.y.z）。")
  }
  for part in parts {
    if part.length() == 0 {
      return Some("版本号「" + version + "」存在空数字段。")
    }
    for ch in part.to_array() {
      if ch < '0' || ch > '9' {
        return Some("版本号「" + version + "」的主版本段必须为数字。")
      }
    }
    if part.length() > 1 && part.to_array()[0] == '0' {
      return Some("版本号「" + version + "」的数字段不允许多余前导零。")
    }
  }
  None
}

///|
/// 把 `"owner/module@x.y.z"` 拆成模块名与版本；缺少版本视为解析错误。
pub fn split_moon_dependency_text(
  text : String,
  file : String,
  line : Int,
  column : Int,
) -> Result[(String, String), @pub.Diagnostic] {
  let chars = text.to_array()
  let mut at = -1
  for index, ch in chars {
    if ch == '@' {
      at = index
    }
  }
  if at < 0 {
    return Err(
      moon_manifest_field_error(
        file, line, column,
        "注册表依赖「" + text + "」缺少版本：应写成 \"owner/module@x.y.z\"。",
      ),
    )
  }
  let name = String::from_array(chars[0:at]).trim().to_owned()
  let version = String::from_array(chars[at + 1:chars.length()]).trim().to_owned()
  match validate_moon_module_name(name) {
    Some(message) => return Err(moon_manifest_field_error(file, line, column, message))
    None => ()
  }
  match validate_moon_version(version) {
    Some(message) => return Err(moon_manifest_field_error(file, line, column, message))
    None => ()
  }
  Ok((name, version))
}

///|
/// 解析 `import { ... }` 区块中的依赖项。
fn MoonManifestCursor::read_import_block(
  self : MoonManifestCursor,
) -> Result[Array[MoonDependency], @pub.Diagnostic] {
  let dependencies : Array[MoonDependency] = []
  let block_line = self.line
  self.advance()
  while true {
    self.skip_space()
    if self.index >= self.chars.length() {
      return Err(
        moon_manifest_error(
          self.file, block_line, self.index + 1, "`import` 区块缺少结束花括号。",
        ),
      )
    }
    if self.chars[self.index] == '}' {
      self.advance()
      break
    }
    if self.chars[self.index] != '"' {
      return Err(
        moon_manifest_error(
          self.file, self.line, self.index + 1,
          "`import` 区块只接受带双引号的 \"owner/module@version\" 项。",
        ),
      )
    }
    let entry_line = self.line
    let entry_column = self.index + 1
    let text = match self.read_string() {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let (name, version) = match split_moon_dependency_text(
      text, self.file, entry_line, entry_column,
    ) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    for existing in dependencies {
      if existing.module_name == name {
        return Err(
          moon_manifest_field_error(
            self.file, entry_line, entry_column,
            "注册表依赖「" + name + "」重复声明。",
          ),
        )
      }
    }
    dependencies.push({
      module_name: name, version, line: entry_line, column: entry_column,
    })
    self.skip_space()
    if self.index < self.chars.length() && self.chars[self.index] == ',' {
      self.advance()
    }
  }
  Ok(dependencies)
}

///|
/// 解析 `moon.mod` 文本。未知的顶层键被忽略，但旧格式依赖写法直接报错。
pub fn parse_moon_mod_text(
  file : String,
  text : String,
) -> Result[MoonModuleManifest, @pub.Diagnostic] {
  let cursor = moon_manifest_cursor(file, text)
  let mut name : String? = None
  let mut version = ""
  let mut source_dir = "."
  let mut license = ""
  let mut description = ""
  let mut preferred_target : String? = None
  let mut supported_targets : Array[String] = []
  let dependencies : Array[MoonDependency] = []
  let mut seen_import = false
  while true {
    cursor.skip_space()
    if cursor.index >= cursor.chars.length() {
      break
    }
    let statement_line = cursor.line
    let statement_column = cursor.index + 1
    let ch = cursor.chars[cursor.index]
    if ch == '{' || ch == '[' {
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column,
          "检测到 JSON 清单格式；moon.mod 使用声明式语法，旧格式 moon.mod.json 需先运行 moon fmt 迁移。",
        ),
      )
    }
    let key = cursor.read_key()
    if key.length() == 0 {
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column,
          "无法识别的清单语句：应为 `键 = 值` 或 `import { ... }`。",
        ),
      )
    }
    if key == "import" {
      if seen_import {
        return Err(
          moon_manifest_field_error(
            file, statement_line, statement_column,
            "`import` 区块重复出现；请合并为一个 import 区块。",
          ),
        )
      }
      cursor.skip_space()
      if cursor.index >= cursor.chars.length() || cursor.chars[cursor.index] != '{' {
        return Err(
          moon_manifest_error(
            file, statement_line, statement_column, "`import` 后应为 `{` 区块。",
          ),
        )
      }
      let parsed = match cursor.read_import_block() {
        Ok(value) => value
        Err(diag) => return Err(diag)
      }
      for dependency in parsed {
        dependencies.push(dependency)
      }
      seen_import = true
      continue
    }
    cursor.skip_space()
    if cursor.index < cursor.chars.length() && cursor.chars[cursor.index] == '(' {
      // 形如 `options(...)` 的调用语句：旧版集中配置容器，依赖写法不再接受。
      let reason = if key == "options" {
        "moon.mod 不再接受 options(...) 集中配置；依赖请写入顶层 import 区块，其余字段使用顶层键。"
      } else {
        "moon.mod 不接受调用式语句「" + key + "(...)」；请改用顶层键赋值。"
      }
      return Err(
        moon_manifest_error(file, statement_line, statement_column, reason),
      )
    }
    if cursor.index >= cursor.chars.length() || cursor.chars[cursor.index] != '=' {
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column,
          "清单键「" + key + "」后应为 `=`。",
        ),
      )
    }
    cursor.advance()
    cursor.skip_space()
    if cursor.index >= cursor.chars.length() {
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column,
          "清单键「" + key + "」缺少取值。",
        ),
      )
    }
    if key == "deps" {
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column,
          "moon.mod 不接受 deps 字段；注册表依赖必须写成 import { \"owner/module@version\" }。",
        ),
      )
    }
    let value_ch = cursor.chars[cursor.index]
    if key == "import" {
      continue
    }
    if value_ch == '"' {
      let value = match cursor.read_string() {
        Ok(text) => text
        Err(diag) => return Err(diag)
      }
      match key {
        "name" =>
          match validate_moon_module_declaration(value) {
            Some(message) =>
              return Err(
                moon_manifest_field_error(
                  file, statement_line, statement_column, message,
                ),
              )
            None => name = Some(value)
          }
        "version" =>
          match validate_moon_version(value) {
            Some(message) =>
              return Err(
                moon_manifest_field_error(
                  file, statement_line, statement_column, message,
                ),
              )
            None => version = value
          }
        "source" => source_dir = if value.length() == 0 { "." } else { value }
        "license" => license = value
        "description" => description = value
        "preferred_target" => preferred_target = Some(value)
        _ => ()
      }
      continue
    }
    if value_ch == '[' {
      let values = match cursor.read_string_array() {
        Ok(value) => value
        Err(diag) => return Err(diag)
      }
      match key {
        "supported_targets" => supported_targets = values
        _ => ()
      }
      continue
    }
    if value_ch == '{' {
      // 对象值只出现在旧字段（如 deps）中，统一拒绝以免误读。
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column,
          "moon.mod 字段「" + key + "」不接受对象值；注册表依赖请写入 import 区块。",
        ),
      )
    }
    // 布尔、整数与裸词：与模块解析无关，跳过到行尾。
    while cursor.index < cursor.chars.length() &&
      cursor.chars[cursor.index] != '\n' {
      cursor.advance()
    }
  }
  let resolved_name = match name {
    Some(value) => value
    None =>
      return Err(
        moon_manifest_field_error(file, 1, 1, "moon.mod 缺少必填字段 name。"),
      )
  }
  if source_dir.contains("..") || source_dir.contains(":") {
    return Err(
      moon_manifest_field_error(
        file, 1, 1, "moon.mod 的 source 必须是模块根目录下的相对子目录。",
      ),
    )
  }
  Ok({
    file,
    name: resolved_name,
    version,
    source_dir,
    license,
    description,
    preferred_target,
    supported_targets,
    dependencies,
  })
}

///|
/// 判断目录内是否存在旧版 JSON 模块清单。
fn moon_legacy_module_manifest(path : String) -> String? {
  let json = @pub.path_join(path, "moon.mod.json")
  if @fs.path_exists(json) {
    return Some(json)
  }
  None
}

///|
/// 读取并解析 `moon.mod`；存在旧版 JSON 清单而没有 moon.mod 时快速失败。
pub fn load_moon_module_manifest(
  path : String,
) -> Result[MoonModuleManifest, @pub.Diagnostic] {
  if !@fs.path_exists(path) {
    let directory = @pub.path_parent(path)
    match moon_legacy_module_manifest(directory) {
      Some(json) =>
        return Err(
          @driver.manifest_diagnostic(
            json, 1, 1, @driver.SJ_MANIFEST_SYNTAX,
            "检测到旧版 JSON 模块清单「" + json +
            "」；MoonBit 生态已迁移到 moon.mod，请运行 moon fmt 迁移后重试。",
          ),
        )
      None => ()
    }
    return Err(
      @driver.input_error(
        path, @driver.SF_READ_CONFIG, "无法读取模块清单「" + path + "」：文件不存在。",
      ),
    )
  }
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, "模块清单") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  parse_moon_mod_text(path, text)
}

///|
/// 解析 `moon.work` 文本：仅接受 `members = [ ... ]` 与注释。
pub fn parse_moon_work_text(
  file : String,
  text : String,
) -> Result[MoonWorkspaceManifest, @pub.Diagnostic] {
  let cursor = moon_manifest_cursor(file, text)
  let members : Array[String] = []
  let mut seen_members = false
  while true {
    cursor.skip_space()
    if cursor.index >= cursor.chars.length() {
      break
    }
    let statement_line = cursor.line
    let statement_column = cursor.index + 1
    let key = cursor.read_key()
    if key.length() == 0 {
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column,
          "无法识别的清单语句：moon.work 只接受 members = [ ... ]。",
        ),
      )
    }
    cursor.skip_space()
    if cursor.index < cursor.chars.length() && cursor.chars[cursor.index] == '(' {
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column,
          "moon.work 不接受调用式语句「" + key + "(...)」。",
        ),
      )
    }
    if cursor.index >= cursor.chars.length() || cursor.chars[cursor.index] != '=' {
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column, "清单键「" + key + "」后应为 `=`。",
        ),
      )
    }
    cursor.advance()
    cursor.skip_space()
    if key != "members" {
      return Err(
        moon_manifest_field_error(
          file, statement_line, statement_column,
          "moon.work 不支持字段「" + key + "」；工作区成员请写入 members。",
        ),
      )
    }
    if cursor.index >= cursor.chars.length() || cursor.chars[cursor.index] != '[' {
      return Err(
        moon_manifest_error(
          file, statement_line, statement_column,
          "moon.work 的 members 必须是字符串数组。",
        ),
      )
    }
    if seen_members {
      return Err(
        moon_manifest_field_error(
          file, statement_line, statement_column, "members 重复声明。",
        ),
      )
    }
    let values = match cursor.read_string_array() {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    for value in values {
      if value.length() == 0 {
        return Err(
          moon_manifest_field_error(
            file, statement_line, statement_column, "members 不允许空成员路径。",
          ),
        )
      }
      for existing in members {
        if existing == value {
          return Err(
            moon_manifest_field_error(
              file, statement_line, statement_column,
              "工作区成员「" + value + "」重复声明。",
            ),
          )
        }
      }
      members.push(value)
    }
    seen_members = true
  }
  Ok({ file, members })
}

///|
/// 读取并解析 `moon.work`。
pub fn load_moon_workspace_manifest(
  path : String,
) -> Result[MoonWorkspaceManifest, @pub.Diagnostic] {
  if !@fs.path_exists(path) {
    return Err(
      @driver.input_error(
        path, @driver.SF_READ_CONFIG, "无法读取工作区清单「" + path + "」：文件不存在。",
      ),
    )
  }
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, "工作区清单") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  parse_moon_work_text(path, text)
}

///|
/// 计算 `moon.mod` 的源码根目录绝对路径。
pub fn moon_module_source_root(module_root : String, manifest : MoonModuleManifest) -> String {
  let normalized_root = @pub.normalize_slashes(module_root)
  let source = @pub.normalize_slashes(manifest.source_dir)
  if source.length() == 0 || source == "." {
    normalized_root
  } else {
    @pub.path_join(normalized_root, source)
  }
}

///|
/// 行号辅助：把依赖声明位置转换为诊断行。
pub fn moon_dependency_diagnostic(
  file : String,
  dependency : MoonDependency,
  message : String,
) -> @pub.Diagnostic {
  @driver.manifest_diagnostic(
    file, dependency.line, dependency.column, @driver.SJ_DEPENDENCY, message,
  )
}
