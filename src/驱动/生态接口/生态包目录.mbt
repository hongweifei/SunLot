// SunLot 生态接口 · 职责：生态包目录解析、接口绑定装载与源码包发现。

using @proj { type SunPkgImport }

///|
/// 列出目录内的 `.suni` 与 `pkg.generated.mbti` 文件。
fn directory_interface_candidates(directory : String) -> (Array[String], Array[String]) {
  let suni_files : Array[String] = []
  let mbti_files : Array[String] = []
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    if @pub.text_ends_with(name, ".suni") {
      suni_files.push(@pub.path_join(directory, name))
    } else if name == "pkg.generated.mbti" {
      mbti_files.push(@pub.path_join(directory, name))
    }
  }
  (suni_files, mbti_files)
}

///|
/// 由显式根表解析生态包目录；根表由工程加载构造，避免每个导入重复扫描。
fn resolve_ecosystem_directory_in(
  roots : @proj.PackageRoots,
  import_path : String,
) -> String? {
  roots.package_directory(import_path)
}

///|
/// 读取目录内接口摘要并装载绑定；没有接口文件时返回空结果。
fn load_directory_binding(
  import_path : String,
  directory : String,
) -> Result[(@iface.LoadedModuleBinding?, String?), Array[@pub.Diagnostic]] {
  let (suni_files, mbti_files) = directory_interface_candidates(directory)
  if suni_files.length() > 0 {
    let path = suni_files[0]
    let text = match @driver.read_text_file(
      path,
      @driver.SF_READ_INTERFACE,
      "生态包接口摘要",
    ) {
      Ok(value) => value
      Err(diag) => return Err([diag])
    }
    let binding = match @iface.load_interface_summary_text(text) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    return Ok((Some(binding), Some(path)))
  }
  if mbti_files.length() > 0 {
    let path = mbti_files[0]
    let text = match @driver.read_text_file(
      path,
      @driver.SF_READ_CONFIG,
      "生态包接口描述",
    ) {
      Ok(value) => value
      Err(diag) => return Err([diag])
    }
    let binding = match load_mbti_interface(import_path, path, text) {
      Ok(value) => value
      Err(diagnostics) => return Err(diagnostics)
    }
    return Ok((Some(binding), Some(path)))
  }
  Ok((None, None))
}

///|
/// 按导入包路径加载生态包接口摘要绑定。
pub fn load_ecosystem_binding(
  roots : @proj.PackageRoots,
  import_path : String,
) -> Result[@iface.LoadedModuleBinding, Array[@pub.Diagnostic]] {
  let directory = match resolve_ecosystem_directory_in(roots, import_path) {
    Some(value) => value
    None =>
      return Err([@driver.config_error(roots.describe_unresolved(import_path))])
  }
  let (binding, interface_file) = match load_directory_binding(
    import_path,
    directory,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let _ = interface_file
  match binding {
    Some(found) => Ok(found)
    None =>
      Err([
        @driver.config_error(
          "无法加载包导入「" +
          import_path +
          "」的接口摘要：目录「" +
          directory +
          "」不包含 .suni 或 pkg.generated.mbti。",
        ),
      ])
  }
}

///|
/// 可源码编译的生态包信息。
pub(all) struct EcosystemSourcePackage {
  import_path : String
  directory : String
  files : Array[String]
  dependencies : Array[String]
  imports : Array[SunPkgImport]
}

///|
/// 生态包发现结果：目录、接口绑定、源文件与依赖关系。
pub(all) struct EcosystemPackageInfo {
  import_path : String
  directory : String
  interface_file : String?
  files : Array[String]
  dependencies : Array[String]
  imports : Array[SunPkgImport]
  binding : @iface.LoadedModuleBinding?
}

///|
/// 是否包含可编译源码。
pub fn EcosystemPackageInfo::has_source(self : EcosystemPackageInfo) -> Bool {
  self.files.length() > 0
}

///|
/// 是否包含接口摘要。
pub fn EcosystemPackageInfo::has_interface(
  self : EcosystemPackageInfo,
) -> Bool {
  match self.interface_file {
    Some(_) => true
    None => false
  }
}

///|
/// 判断源文件是否参与原生目标编译：仅保留通用文件与原生变体。
fn is_target_file_for_native(name : String) -> Bool {
  // 目标变体后缀既有下划线形式（`foo_wasm.mbt`）也有点分形式（`foo.wasm.mbt`）。
  let other_targets = [
    "_wasm", ".wasm", "_wasm_gc", ".wasm_gc", "_wasip1", ".wasip1",
    "_js", ".js", "_moonrun", ".moonrun",
  ]
  for suffix in other_targets {
    if @pub.text_ends_with(name, suffix + ".mbt") ||
      @pub.text_ends_with(name, suffix + ".moon") ||
      @pub.text_ends_with(name, suffix + ".sun") {
      return false
    }
  }
  true
}

///|
/// 列出目录内可直接编译的 MoonBit（`.mbt`/`.moon`）与 SunLot 源文件，排除测试、白盒测试与基准文件。
fn ecosystem_source_files(directory : String) -> Array[String] {
  let files : Array[String] = []
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    let is_mbt = @pub.text_ends_with(name, ".mbt")
    let is_moon = @pub.text_ends_with(name, ".moon")
    let is_sun = @pub.text_ends_with(name, ".sun")
    if !is_mbt && !is_moon && !is_sun {
      continue
    }
    if @pub.text_ends_with(name, "_test.mbt") ||
      @pub.text_ends_with(name, "_wbtest.mbt") ||
      @pub.text_ends_with(name, "_bench.mbt") ||
      @pub.text_ends_with(name, "_test.moon") ||
      @pub.text_ends_with(name, "_wbtest.moon") ||
      @pub.text_ends_with(name, "_bench.moon") ||
      @pub.text_ends_with(name, "_test.sun") ||
      @pub.text_ends_with(name, "_wtest.sun") ||
      @pub.text_ends_with(name, "_wbtest.sun") ||
      @pub.text_ends_with(name, "_bench.sun") {
      continue
    }
    // 文件名后缀按目标区分实现（如 `_native`、`_wasm`、`_js`），
    // 原生后端只保留通用文件与 `_native` 变体，避免同名声明重复定义。
    if !is_target_file_for_native(name) {
      continue
    }
    let full = @pub.path_join(directory, name)
    let is_directory = try @fs.is_dir(full) catch { _ => false }
    if !is_directory {
      files.push(full)
    }
  }
  files
}

///|
/// 去重并按字典序稳定排列依赖路径。
fn sorted_dependency_paths(paths : Array[String]) -> Array[String] {
  let sorted = paths.copy()
  sorted.mut_view().stable_sort_by(@pub.lexical_compare_text)
  let result : Array[String] = []
  for path in sorted {
    if path.length() == 0 {
      continue
    }
    let mut duplicate = false
    for existing in result {
      if existing == path {
        duplicate = true
      }
    }
    if !duplicate {
      result.push(path)
    }
  }
  result
}

///|
/// 发现生态包的目录、接口绑定、源文件与传递依赖信息。
pub fn ecosystem_package_info(
  roots : @proj.PackageRoots,
  import_path : String,
) -> Result[EcosystemPackageInfo, Array[@pub.Diagnostic]] {
  let directory = match resolve_ecosystem_directory_in(roots, import_path) {
    Some(value) => value
    None =>
      return Err([@driver.config_error(roots.describe_unresolved(import_path))])
  }
  let (binding, interface_file) = match load_directory_binding(
    import_path,
    directory,
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let moon_pkg_path = @pub.path_join(directory, "moon.pkg")
  let sun_pkg_path = @pub.path_join(directory, "sun.pkg")
  let mut moon_pkg_text : String? = None
  let mut sun_pkg_text : String? = None
  if @fs.path_exists(moon_pkg_path) {
    match @driver.read_text_file(
      moon_pkg_path, @driver.SF_READ_CONFIG, "包清单",
    ) {
      Ok(text) => moon_pkg_text = Some(text)
      Err(diag) => return Err([diag])
    }
  }
  if @fs.path_exists(sun_pkg_path) {
    match @driver.read_text_file(
      sun_pkg_path, @driver.SF_READ_CONFIG, "包清单",
    ) {
      Ok(text) => sun_pkg_text = Some(text)
      Err(diag) => return Err([diag])
    }
  }
  let pkg_text : String? = match moon_pkg_text {
    Some(text) => Some(text)
    None => sun_pkg_text
  }
  let all_files = ecosystem_source_files(directory)
  let files : Array[String] = []
  for file in all_files {
    let base = @pub.path_last_segment(@pub.normalize_slashes(file))
    let excluded = match pkg_text {
      Some(text) => @proj.moon_pkg_target_file_excluded(text, base)
      None => false
    }
    if !excluded {
      files.push(file)
    }
  }
  if files.length() == 0 && binding is None {
    return Err([
      @driver.config_error(
        "生态包「" + import_path + "」在目录「" + directory +
        "」中既没有接口摘要，也没有可编译的 MoonBit 源文件。",
      ),
    ])
  }
  let manifest_imports : Array[SunPkgImport] = match moon_pkg_text {
    Some(text) =>
      match @proj.parse_moon_pkg_text(text) {
        Ok(data) => data.imports
        Err(message) =>
          return Err([
            @driver.manifest_diagnostic(
              moon_pkg_path, 1, 1, @driver.SJ_MANIFEST_SYNTAX,
              "无法解析生态包清单：" + message,
            ),
          ])
      }
    None => match sun_pkg_text {
      Some(_) => {
        let manifest = match @proj.load_package_manifest(sun_pkg_path) {
          Ok(value) => value
          Err(diag) => return Err([diag])
        }
        let result : Array[SunPkgImport] = []
        for import_item in manifest.imports {
          result.push({
            path: import_item.path,
            package_alias: import_item.alias,
            members: [],
            line: import_item.line,
          })
        }
        result
      }
      None => []
    }
  }
  let dependency_paths : Array[String] = []
  match binding {
    Some(found) => {
      for dependency in found.interface_summary.dependencies {
        dependency_paths.push(dependency)
      }
    }
    None => ()
  }
  for item in manifest_imports {
    dependency_paths.push(item.path)
  }
  if import_path != "moonbitlang/core/builtin" {
    dependency_paths.push("moonbitlang/core/builtin")
  }
  let dependencies = sorted_dependency_paths(dependency_paths)
  let imports : Array[SunPkgImport] = []
  if manifest_imports.length() > 0 {
    for item in manifest_imports {
      imports.push(item)
    }
    let mut has_builtin_import = false
    for item in imports {
      if item.path == "moonbitlang/core/builtin" {
        has_builtin_import = true
      }
    }
    if !has_builtin_import {
      imports.push({
        path: "moonbitlang/core/builtin",
        package_alias: "builtin",
        members: [],
        line: 1,
      })
    }
  } else {
    for dependency in dependencies {
      imports.push({
        path: dependency,
        package_alias: @pub.path_last_segment(dependency),
        members: [],
        line: 1,
      })
    }
  }
  Ok({
    import_path,
    directory,
    interface_file,
    files,
    dependencies,
    imports,
    binding,
  })
}

///|
/// 解析生态包源码目录清单；仅含接口摘要的包返回缺少源码的明确诊断。
pub fn ecosystem_source_package(
  roots : @proj.PackageRoots,
  import_path : String,
) -> Result[EcosystemSourcePackage, Array[@pub.Diagnostic]] {
  let info = match ecosystem_package_info(roots, import_path) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  if info.files.length() == 0 {
    let detail = if info.has_interface() {
      "仅有接口摘要，缺少可编译的 MoonBit 源文件。"
    } else {
      "没有可编译的 MoonBit 源文件。"
    }
    return Err([
      @driver.config_error(
        "生态包「" + import_path + "」在目录「" + info.directory + "」中" +
        detail,
      ),
    ])
  }
  Ok({
    import_path: info.import_path,
    directory: info.directory,
    files: info.files,
    dependencies: info.dependencies,
    imports: info.imports,
  })
}
