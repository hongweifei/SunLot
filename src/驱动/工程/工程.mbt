///|
/// SunLot 工程模型与包发现：模块、包、依赖与工作区。

///|
/// 工程内的一个包编译单元。
pub(all) struct PackageSpec {
  package_name : String
  module_name : String
  directory : String
  files : Array[String]
  config : ProjectConfig
  external : Bool
}

///|
/// 一个已解析的模块工程。
pub(all) struct ModuleProject {
  root : String
  manifest : ModuleManifest
  packages : Array[PackageSpec]
  dependencies : Array[LocalDependency]
  profiles : Array[ProfileDefinition]
  main_package : String
  /// 该模块声明的 MoonBit 注册表依赖（来自同目录 moon.mod 的 import 区块）。
  moon_dependencies : Array[MoonDependency]
  /// 该模块 moon.mod 的清单路径；SunLot 模块为 None。
  moon_manifest : String?
}

///|
/// 已加载的工程或工作区。
pub(all) struct SunProject {
  root : String
  module_name : String
  version : String
  license : String
  description : String
  source_dir : String
  packages : Array[PackageSpec]
  main_package : String
  local_dependencies : Array[LocalDependency]
  modules : Array[ModuleProject]
  workspace : WorkspaceManifest?
  profiles : Array[ProfileDefinition]
  lock_path : String
  /// 生态包根表：工作区成员、本地依赖与 `.mooncakes` 中已安装模块的显式根。
  package_roots : PackageRoots
  /// 由 `moon.mod` 描述的 MoonBit 模块根（SunLot 工程这些路径为空）。
  moon_modules : Array[MoonModuleManifest]
  /// 由 `moon.work` 描述的工作区成员路径。
  moon_workspace : MoonWorkspaceManifest?
}

///|
/// 列出目录中直接的源文件，按路径字典序稳定排序。
fn direct_source_files(directory : String) -> Array[String] {
  let files : Array[String] = []
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    let full = @pub.path_join(directory, name)
    let is_directory = try @fs.is_dir(full) catch { _ => false }
    if !is_directory && @driver.is_source_file(name) {
      files.push(full)
    }
  }
  files
}

///|
/// 递归发现源码目录中包含直接源文件的包目录。
fn collect_package_directories(directory : String, output : Array[String]) -> Unit {
  if !@fs.path_exists(directory) {
    return
  }
  let is_directory = try @fs.is_dir(directory) catch { _ => false }
  if !is_directory || @driver.skip_directory_name(@pub.path_last_segment(directory)) {
    return
  }
  if direct_source_files(directory).length() > 0 {
    output.push(directory)
  }
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    let full = @pub.path_join(directory, name)
    let child_is_dir = try @fs.is_dir(full) catch { _ => false }
    if child_is_dir && !@driver.skip_directory_name(name) {
      collect_package_directories(full, output)
    }
  }
}

///|
/// 将新包清单转换为工程配置结构。
fn config_from_package_manifest(
  root : String,
  package_file : String?,
  package_name : String,
  manifest : PackageManifest,
) -> ProjectConfig {
  let imports : Array[SunPkgImport] = []
  for item in manifest.imports {
    imports.push({
      path: item.path,
      package_alias: item.alias,
      members: [],
      line: item.line,
    })
  }
  { package_file, package_type: Some(manifest.package_type), imports }
}

///|
/// 读取包目录配置：SunLot 包使用区块 DSL 的 `sun.pkg`，MoonBit 包使用 `moon.pkg`；
/// 两者都不存在时使用默认包类型与空导入。
fn package_config_for_directory(
  directory : String,
  package_name : String,
  project_root : String,
  default_type : PackageType,
  include_test_imports : Bool,
) -> Result[ProjectConfig, @pub.Diagnostic] {
  let sun_pkg = @pub.path_join(directory, "sun.pkg")
  let moon_pkg = @pub.path_join(directory, "moon.pkg")
  if @fs.path_exists(sun_pkg) {
    let manifest = match load_package_manifest(sun_pkg) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    return Ok(config_from_package_manifest(project_root, Some(sun_pkg), package_name, manifest))
  }
  if @fs.path_exists(moon_pkg) {
    let text = match @driver.read_text_file(moon_pkg, @driver.SF_READ_CONFIG, "包清单") {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let data = match parse_moon_pkg_text(text) {
      Ok(value) => value
      Err(message) =>
        return Err(
          @driver.manifest_diagnostic(
            moon_pkg, 1, 1, @driver.SJ_MANIFEST_FIELD,
            "无法解析生态包清单：" + message,
          ),
        )
    }
    let imports : Array[SunPkgImport] = []
    for item in data.imports {
      imports.push(item)
    }
    if include_test_imports {
      for item in data.test_imports {
        let mut exists = false
        for existing in imports {
          if existing.path == item.path {
            exists = true
          }
        }
        if !exists {
          imports.push(item)
        }
      }
    }
    let package_type = match data.package_type {
      Some(kind) => kind
      None => default_type
    }
    return Ok({
      package_file: Some(moon_pkg),
      package_type: Some(package_type),
      imports,
    })
  }
  Ok({ package_file: None, package_type: Some(default_type), imports: [] })
}

///|
/// 发现模块源码根下的包列表。
pub fn discover_module_packages(
  module_root : String,
  module_name : String,
  source_root : String,
  project_root : String,
  external : Bool,
  root_type : PackageType,
) -> Result[Array[PackageSpec], @pub.Diagnostic] {
  let directories : Array[String] = []
  collect_package_directories(source_root, directories)
  let packages : Array[PackageSpec] = []
  let normalized_source = @pub.normalize_slashes(source_root)
  for directory in directories {
    let files : Array[String] = []
    for file in direct_source_files(directory) {
      if external && is_external_test_source(@pub.path_last_segment(file)) {
        continue
      }
      files.push(file)
    }
    if files.length() == 0 {
      continue
    }
    let relative = @pub.relative_path(normalized_source, @pub.normalize_slashes(directory))
    let package_name = if relative.length() == 0 || relative == "." {
      module_name
    } else {
      module_name + "/" + relative
    }
    let is_root = @pub.normalize_slashes(directory) == normalized_source &&
      @pub.normalize_slashes(module_root) == @pub.normalize_slashes(project_root)
    let default_type = if is_root { root_type } else { PackageType::Library }
    let config = match package_config_for_directory(
      directory, package_name, project_root, default_type, !external,
    ) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    packages.push({
      package_name,
      module_name,
      directory,
      files,
      config,
      external,
    })
  }
  Ok(packages)
}

///|
fn is_external_test_source(name : String) -> Bool {
  name.contains("_test.") || name.contains("_wbtest.")
}

///|
/// 根据导入路径从本地依赖中定位依赖包。
fn resolve_external_package(
  import_path : String,
  dependencies : Array[LocalDependency],
  project_root : String,
) -> Result[PackageSpec?, @pub.Diagnostic] {
  for dep in dependencies {
    let prefix = dep.module_name
    if import_path == prefix || @pub.text_starts_with(import_path, prefix + "/") {
      let rel = if import_path == prefix {
        ""
      } else {
        let chars = import_path.to_array()
        String::from_array(chars[prefix.length() + 1:chars.length()])
      }
      let directory = if rel.length() == 0 {
        dep.source_root
      } else {
        @pub.path_join(dep.source_root, rel)
      }
      if !@fs.path_exists(directory) ||
        !(try @fs.is_dir(directory) catch { _ => false }) {
        continue
      }
      let files : Array[String] = []
      for file in direct_source_files(directory) {
        if !is_external_test_source(@pub.path_last_segment(file)) {
          files.push(file)
        }
      }
      if files.length() == 0 {
        continue
      }
      let config = match package_config_for_directory(
        directory, import_path, project_root, PackageType::Library, false,
      ) {
        Ok(value) => value
        Err(diag) => return Err(diag)
      }
      return Ok(Some({
        package_name: import_path,
        module_name: dep.module_name,
        directory,
        files,
        config,
        external: true,
      }))
    }
  }
  Ok(None)
}

///|
/// 扩充本地依赖包闭包。
pub fn expand_local_dependency_packages(
  packages : Array[PackageSpec],
  dependencies : Array[LocalDependency],
  project_root : String,
) -> Result[Unit, @pub.Diagnostic] {
  let mut cursor = 0
  while cursor < packages.length() {
    let pkg = packages[cursor]
    cursor = cursor + 1
    for import_item in pkg.config.imports {
      let mut already = false
      for existing in packages {
        if existing.package_name == import_item.path {
          already = true
          break
        }
      }
      if already {
        continue
      }
      match resolve_external_package(import_item.path, dependencies, project_root) {
        Err(diag) => return Err(diag)
        Ok(Some(extra)) => {
          let mut duplicate = false
          for existing in packages {
            if existing.package_name == extra.package_name {
              duplicate = true
            }
          }
          if !duplicate {
            packages.push(extra)
          }
        }
        Ok(None) => ()
      }
    }
  }
  Ok(())
}

///|
/// 按包依赖关系稳定拓扑排序。
pub fn order_packages_by_dependencies(
  packages : Array[PackageSpec],
) -> Result[Array[PackageSpec], @pub.Diagnostic] {
  let sorted = packages.copy()
  sorted.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.package_name, right.package_name)
  })
  let pending = sorted.copy()
  let ordered : Array[PackageSpec] = []
  let emitted : Map[String, Bool] = Map([])
  while pending.length() > 0 {
    let mut progressed = false
    let next_pending : Array[PackageSpec] = []
    for pkg in pending {
      let mut ready = true
      for import_item in pkg.config.imports {
        for candidate in sorted {
          if candidate.package_name == import_item.path &&
            emitted.get(import_item.path) != Some(true) {
            ready = false
            break
          }
        }
      }
      if ready {
        ordered.push(pkg)
        emitted[pkg.package_name] = true
        progressed = true
      } else {
        next_pending.push(pkg)
      }
    }
    if !progressed {
      let names = StringBuilder()
      for index, pkg in next_pending {
        if index > 0 { names.write_string("、") }
        names.write_string("「" + pkg.package_name + "」")
      }
      return Err(
        @driver.manifest_diagnostic(
          "<包依赖>", 1, 1, @driver.SJ_DEPENDENCY,
          "包依赖存在循环：" + names.to_string(),
        ),
      )
    }
    pending.clear()
    for pkg in next_pending { pending.push(pkg) }
  }
  Ok(ordered)
}

///|
/// 选择主可执行包。
pub fn choose_main_package(packages : Array[PackageSpec], module_name : String) -> String {
  for pkg in packages {
    if pkg.package_name == module_name &&
      pkg.config.package_type == Some(PackageType::Executable) {
      return pkg.package_name
    }
  }
  for pkg in packages {
    if !pkg.external && pkg.config.package_type == Some(PackageType::Executable) {
      return pkg.package_name
    }
  }
  ""
}
