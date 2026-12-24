///|
/// 新版 SunLot 清单模型与 `sun.mod`、`sun.pkg`、`sun.work` 区块解析。

///|
/// 模块依赖声明。
pub(all) struct DependencyManifest {
  name : String
  path : String
  features : Array[String]
  line : Int
  column : Int
}

///|
/// 模块清单模型。
pub(all) struct ModuleManifest {
  file : String
  name : String
  version : String
  license : String
  description : String
  source_dir : String
  dependencies : Array[DependencyManifest]
  profiles : Array[ProfileDefinition]
}

///|
/// 包导入声明。
pub(all) struct PackageImport {
  path : String
  alias : String
  line : Int
}

///|
/// 包清单模型。
pub(all) struct PackageManifest {
  file : String
  package_type : PackageType
  imports : Array[PackageImport]
}

///|
/// 配置档定义。
pub(all) struct ProfileDefinition {
  name : String
  inherit : String?
  opt_level : Int?
  debug_info : Bool?
  backend : String?
  target : String?
  line : Int
}

///|
/// 工作区清单模型。
pub(all) struct WorkspaceManifest {
  file : String
  members : Array[String]
  dependencies : Array[DependencyManifest]
  profiles : Array[ProfileDefinition]
}

///|
/// 将清单解析错误转换为结构化诊断。
pub fn manifest_diagnostic_of(
  file : String,
  error : ManifestError,
) -> @pub.Diagnostic {
  @driver.manifest_diagnostic(file, error.line, error.column, error.code, error.message)
}

///|
/// 读取并解析清单文档；读取失败返回输入诊断。
fn read_manifest_document(
  path : String,
  purpose : String,
) -> Result[ManifestDocument, @pub.Diagnostic] {
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, purpose) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match parse_manifest_text(path, text) {
    Ok(document) => Ok(document)
    Err(error) => Err(manifest_diagnostic_of(path, error))
  }
}

///|
/// 读取字符串字段。
fn string_entry(
  file : String,
  section : ManifestSection,
  key : String,
  required : Bool,
) -> Result[String?, @pub.Diagnostic] {
  match find_entry(section, key) {
    Some(entry) =>
      match entry.value {
        StringValue(value) => Ok(Some(value))
        _ =>
          Err(
            @driver.manifest_diagnostic(
              file, entry.line, entry.column, @driver.SJ_MANIFEST_FIELD,
              "字段「" + key + "」应为字符串。",
            ),
          )
      }
    None =>
      if required {
        Err(
          @driver.manifest_diagnostic(
            file, section.line, 1, @driver.SJ_MANIFEST_FIELD,
            "区块缺少必填字段「" + key + "」。",
          ),
        )
      } else {
        Ok(None)
      }
  }
}

///|
/// 读取整数字段。
fn int_entry(
  file : String,
  section : ManifestSection,
  key : String,
) -> Result[Int?, @pub.Diagnostic] {
  match find_entry(section, key) {
    Some(entry) =>
      match entry.value {
        IntValue(value) => Ok(Some(value))
        _ =>
          Err(
            @driver.manifest_diagnostic(
              file, entry.line, entry.column, @driver.SJ_MANIFEST_FIELD,
              "字段「" + key + "」应为整数。",
            ),
          )
      }
    None => Ok(None)
  }
}

///|
/// 读取布尔字段。
fn bool_entry(
  file : String,
  section : ManifestSection,
  key : String,
) -> Result[Bool?, @pub.Diagnostic] {
  match find_entry(section, key) {
    Some(entry) =>
      match entry.value {
        BoolValue(value) => Ok(Some(value))
        _ =>
          Err(
            @driver.manifest_diagnostic(
              file, entry.line, entry.column, @driver.SJ_MANIFEST_FIELD,
              "字段「" + key + "」应为布尔值。",
            ),
          )
      }
    None => Ok(None)
  }
}

///|
/// 读取字符串数组字段。
fn string_array_entry(
  file : String,
  section : ManifestSection,
  key : String,
) -> Result[Array[String]?, @pub.Diagnostic] {
  match find_entry(section, key) {
    Some(entry) =>
      match entry.value {
        StringArrayValue(values) => Ok(Some(values))
        _ =>
          Err(
            @driver.manifest_diagnostic(
              file, entry.line, entry.column, @driver.SJ_MANIFEST_FIELD,
              "字段「" + key + "」应为字符串数组。",
            ),
          )
      }
    None => Ok(None)
  }
}

///|
/// 校验区块字段集合，未知字段报告 SJ1001。
fn check_fields(
  file : String,
  section : ManifestSection,
  allowed : Array[String],
) -> Result[Unit, @pub.Diagnostic] {
  for entry in section.entries {
    let mut found = false
    for key in allowed {
      if entry.key == key {
        found = true
      }
    }
    if !found {
      return Err(
        @driver.manifest_diagnostic(
          file, entry.line, entry.column, @driver.SJ_MANIFEST_FIELD,
          "未知字段「" + entry.key + "」。",
        ),
      )
    }
  }
  Ok(())
}

///|
/// 要求唯一区块。
fn unique_section(
  document : ManifestDocument,
  name : String,
  file : String,
) -> Result[ManifestSection?, @pub.Diagnostic] {
  let found : Array[ManifestSection] = []
  for section in document.sections {
    if section.name == name {
      found.push(section)
    }
  }
  if found.length() > 1 {
    Err(
      @driver.manifest_diagnostic(
        file, found[1].line, 1, @driver.SJ_MANIFEST_SYNTAX,
        "区块「[" + name + "]」重复出现。",
      ),
    )
  } else if found.length() == 1 {
    Ok(Some(found[0]))
  } else {
    Ok(None)
  }
}

///|
/// 解析依赖区块。
fn parse_dependencies(
  file : String,
  document : ManifestDocument,
) -> Result[Array[DependencyManifest], @pub.Diagnostic] {
  let dependencies : Array[DependencyManifest] = []
  for section in document.sections {
    if section.name != "依赖" {
      continue
    }
    let name = match section.suffix {
      Some(value) => value
      None =>
        return Err(
          @driver.manifest_diagnostic(
            file, section.line, 1, @driver.SJ_MANIFEST_SYNTAX,
            "依赖区块必须写成 [依赖.<名称>]。",
          ),
        )
    }
    for existing in dependencies {
      if existing.name == name {
        return Err(
          @driver.manifest_diagnostic(
            file, section.line, 1, @driver.SJ_MANIFEST_FIELD,
            "依赖名称「" + name + "」重复。",
          ),
        )
      }
    }
    match check_fields(file, section, ["路径", "特性"]) {
      Err(diag) => return Err(diag)
      Ok(_) => ()
    }
    let path = match string_entry(file, section, "路径", true) {
      Ok(Some(value)) => value
      Ok(None) => ""
      Err(diag) => return Err(diag)
    }
    let features = match string_array_entry(file, section, "特性") {
      Ok(Some(values)) => values
      Ok(None) => []
      Err(diag) => return Err(diag)
    }
    let line = match find_entry(section, "路径") {
      Some(entry) => entry.line
      None => section.line
    }
    let column = match find_entry(section, "路径") {
      Some(entry) => entry.column
      None => 1
    }
    dependencies.push({ name, path, features, line, column })
  }
  Ok(dependencies)
}

///|
/// 解析配置档区块集合。
fn parse_profiles(
  file : String,
  document : ManifestDocument,
) -> Result[Array[ProfileDefinition], @pub.Diagnostic] {
  let profiles : Array[ProfileDefinition] = []
  for section in document.sections {
    if section.name != "配置" {
      continue
    }
    let name = match section.suffix {
      Some(value) => value
      None =>
        return Err(
          @driver.manifest_diagnostic(
            file, section.line, 1, @driver.SJ_MANIFEST_SYNTAX,
            "配置档区块必须写成 [配置.<名称>]。",
          ),
        )
    }
    for existing in profiles {
      if existing.name == name {
        return Err(
          @driver.manifest_diagnostic(
            file, section.line, 1, @driver.SJ_PROFILE,
            "配置档「" + name + "」重复定义。",
          ),
        )
      }
    }
    match check_fields(file, section, ["优化", "调试信息", "后端", "目标", "继承"]) {
      Err(diag) => return Err(diag)
      Ok(_) => ()
    }
    let opt_level = match int_entry(file, section, "优化") {
      Ok(Some(value)) =>
        if value < 0 || value > 2 {
          return Err(
            @driver.manifest_diagnostic(
              file, section.line, 1, @driver.SJ_PROFILE,
              "配置档「" + name + "」的优化级别应为 0、1 或 2。",
            ),
          )
        } else {
          Some(value)
        }
      Ok(None) => None
      Err(diag) => return Err(diag)
    }
    let debug_info = match bool_entry(file, section, "调试信息") {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let backend = match string_entry(file, section, "后端", false) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let target = match string_entry(file, section, "目标", false) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let inherit = match string_entry(file, section, "继承", false) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    profiles.push({ name, inherit, opt_level, debug_info, backend, target, line: section.line })
  }
  Ok(profiles)
}

///|
/// 解析模块清单文件。
pub fn load_module_manifest(
  path : String,
) -> Result[ModuleManifest, @pub.Diagnostic] {
  let document = match read_manifest_document(path, "模块清单") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  for section in document.sections {
    if section.name != "模块" && section.name != "依赖" && section.name != "配置" {
      return Err(
        @driver.manifest_diagnostic(
          path, section.line, 1, @driver.SJ_MANIFEST_SYNTAX,
          "模块清单不允许区块「[" + section.name + "]」。",
        ),
      )
    }
  }
  let module_section = match unique_section(document, "模块", path) {
    Ok(Some(value)) => value
    Ok(None) =>
      return Err(
        @driver.manifest_diagnostic(
          path, 1, 1, @driver.SJ_MANIFEST_FIELD, "模块清单缺少 [模块] 区块。",
        ),
      )
    Err(diag) => return Err(diag)
  }
  match check_fields(path, module_section, ["名称", "版本", "许可证", "描述", "源目录"]) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  let name = match string_entry(path, module_section, "名称", true) {
    Ok(Some(value)) => value
    Ok(None) => ""
    Err(diag) => return Err(diag)
  }
  if name.length() == 0 {
    return Err(
      @driver.manifest_diagnostic(
        path, module_section.line, 1, @driver.SJ_MANIFEST_FIELD, "模块名称不能为空。",
      ),
    )
  }
  let version = match string_entry(path, module_section, "版本", false) {
    Ok(Some(value)) => value
    Ok(None) => "0.0.0"
    Err(diag) => return Err(diag)
  }
  let license = match string_entry(path, module_section, "许可证", false) {
    Ok(Some(value)) => value
    Ok(None) => ""
    Err(diag) => return Err(diag)
  }
  let description = match string_entry(path, module_section, "描述", false) {
    Ok(Some(value)) => value
    Ok(None) => ""
    Err(diag) => return Err(diag)
  }
  let source_dir = match string_entry(path, module_section, "源目录", false) {
    Ok(Some(value)) => value
    Ok(None) => "src"
    Err(diag) => return Err(diag)
  }
  let dependencies = match parse_dependencies(path, document) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let profiles = match parse_profiles(path, document) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  Ok({ file: path, name, version, license, description, source_dir, dependencies, profiles })
}

///|
/// 解析工作区清单文件。
pub fn load_workspace_manifest(
  path : String,
) -> Result[WorkspaceManifest, @pub.Diagnostic] {
  let document = match read_manifest_document(path, "工作区清单") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  for section in document.sections {
    if section.name != "工作区" && section.name != "依赖" && section.name != "配置" {
      return Err(
        @driver.manifest_diagnostic(
          path, section.line, 1, @driver.SJ_MANIFEST_SYNTAX,
          "工作区清单不允许区块「[" + section.name + "]」。",
        ),
      )
    }
  }
  let workspace_section = match unique_section(document, "工作区", path) {
    Ok(Some(value)) => value
    Ok(None) =>
      return Err(
        @driver.manifest_diagnostic(
          path, 1, 1, @driver.SJ_MANIFEST_FIELD, "工作区清单缺少 [工作区] 区块。",
        ),
      )
    Err(diag) => return Err(diag)
  }
  match check_fields(path, workspace_section, ["成员"]) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  let members = match string_array_entry(path, workspace_section, "成员") {
    Ok(Some(values)) => values
    Ok(None) => []
    Err(diag) => return Err(diag)
  }
  let dependencies = match parse_dependencies(path, document) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let profiles = match parse_profiles(path, document) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  Ok({ file: path, members, dependencies, profiles })
}

///|
/// 解析包清单文件。
pub fn load_package_manifest(
  path : String,
) -> Result[PackageManifest, @pub.Diagnostic] {
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, "包清单") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let document = match parse_manifest_text(path, text) {
    Ok(value) => value
    Err(error) => return Err(manifest_diagnostic_of(path, error))
  }
  finish_package_manifest(path, document)
}

///|
/// 解析包清单文本，供单元测试与内存校验使用。
pub fn parse_package_manifest_text(
  path : String,
  text : String,
) -> Result[PackageManifest, @pub.Diagnostic] {
  let document = match parse_manifest_text(path, text) {
    Ok(value) => value
    Err(error) => return Err(manifest_diagnostic_of(path, error))
  }
  finish_package_manifest(path, document)
}

///|
/// 由已解析的文档构造包清单模型，校验区块、字段与导入名唯一性。
fn finish_package_manifest(
  path : String,
  document : ManifestDocument,
) -> Result[PackageManifest, @pub.Diagnostic] {
  for section in document.sections {
    if section.name != "包" && section.name != "导入" {
      return Err(
        @driver.manifest_diagnostic(
          path, section.line, 1, @driver.SJ_MANIFEST_SYNTAX,
          "包清单不允许区块「[" + section.name + "]」。",
        ),
      )
    }
  }
  let package_section = match unique_section(document, "包", path) {
    Ok(Some(value)) => value
    Ok(None) =>
      return Err(
        @driver.manifest_diagnostic(
          path, 1, 1, @driver.SJ_MANIFEST_FIELD, "包清单缺少 [包] 区块。",
        ),
      )
    Err(diag) => return Err(diag)
  }
  match check_fields(path, package_section, ["类型"]) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  let type_name = match string_entry(path, package_section, "类型", true) {
    Ok(Some(value)) => value
    Ok(None) => ""
    Err(diag) => return Err(diag)
  }
  let package_type = match type_name {
    "可执行" => PackageType::Executable
    "库" => PackageType::Library
    "外部库" => PackageType::ForeignLibrary
    _ =>
      return Err(
        @driver.manifest_diagnostic(
          path, package_section.line, 1, @driver.SJ_MANIFEST_FIELD,
          "包类型应为「可执行」或「库」。",
        ),
      )
  }
  let imports : Array[PackageImport] = []
  for section in find_sections_named(document, "导入") {
    for entry in section.entries {
      let alias = match entry.value {
        StringValue(value) => value
        _ =>
          return Err(
            @driver.manifest_diagnostic(
              path, entry.line, entry.column, @driver.SJ_MANIFEST_FIELD,
              "导入名应为字符串。",
            ),
          )
      }
      let final_alias = if alias.length() == 0 {
        @pub.path_last_segment(entry.key)
      } else {
        alias
      }
      if final_alias.length() == 0 {
        return Err(
          @driver.manifest_diagnostic(
            path, entry.line, entry.column, @driver.SJ_MANIFEST_FIELD,
            "导入名不能为空。",
          ),
        )
      }
      for existing in imports {
        if existing.alias == final_alias {
          return Err(
            @driver.manifest_diagnostic(
              path, entry.line, entry.column, @driver.SJ_MANIFEST_FIELD,
              "导入名「" + final_alias + "」重复。",
            ),
          )
        }
      }
      imports.push({ path: entry.key, alias: final_alias, line: entry.line })
    }
  }
  Ok({ file: path, package_type, imports })
}
