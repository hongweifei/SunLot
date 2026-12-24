///|
/// MoonBit 原生工程：只含 `moon.mod` / `moon.work` 的目录按 MoonBit 生态语义
/// 加载为 SunLot 可检查、可构建的工程。
///
/// 与 SunLot 工程的关键差别只在清单来源：
///   - 模块名、版本与源码根来自 `moon.mod`；
///   - 模块依赖来自 `moon.mod` 的 `import` 区块（注册表版本声明）；
///   - 包清单、包导入与包类型来自各包目录的 `moon.pkg`；
///   - 工作区成员来自 `moon.work` 的 `members`。
/// 包发现、排序与解析全部复用 `discover_module_packages` 与根表，不存在第二套路径。

///|
/// 由 `moon.mod` 构造等价的 SunLot 模块清单视图。
fn module_manifest_from_moon(
  manifest_path : String,
  manifest : MoonModuleManifest,
) -> ModuleManifest {
  {
    file: manifest_path,
    name: manifest.name,
    version: if manifest.version.length() > 0 {
      manifest.version
    } else {
      "0.0.0"
    },
    license: manifest.license,
    description: manifest.description,
    source_dir: manifest.source_dir,
    dependencies: [],
    profiles: [],
  }
}

///|
/// 加载单个 MoonBit 模块为 `ModuleProject`。
pub fn load_moon_module_project(
  root : String,
  manifest_path : String,
  manifest : MoonModuleManifest,
) -> Result[ModuleProject, @pub.Diagnostic] {
  let source_root = moon_module_source_root(root, manifest)
  if !roots_directory_exists(source_root) {
    return Err(
      @driver.manifest_diagnostic(
        manifest_path, 1, 1, @driver.SJ_MANIFEST_FIELD,
        "moon.mod 的 source 目录「" + manifest.source_dir + "」不存在于模块根「" + root + "」。",
      ),
    )
  }
  let discovered = match discover_module_packages(
    root,
    manifest.name,
    source_root,
    root,
    false,
    PackageType::Executable,
  ) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  if discovered.length() == 0 {
    return Err(
      @driver.manifest_diagnostic(
        manifest_path, 1, 1, @driver.SJ_DEPENDENCY,
        "模块「" + manifest.name + "」在源码根「" + manifest.source_dir + "」下未发现包清单或源文件。",
      ),
    )
  }
  let packages : Array[PackageSpec] = []
  for pkg in discovered {
    packages.push(pkg)
  }
  let ordered = match order_packages_by_dependencies(packages) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let main_package = choose_main_package(ordered, manifest.name)
  Ok({
    root,
    manifest: module_manifest_from_moon(manifest_path, manifest),
    packages: ordered,
    dependencies: [],
    profiles: [],
    main_package,
    moon_dependencies: manifest.dependencies,
    moon_manifest: Some(manifest_path),
  })
}

///|
/// 加载单个 MoonBit 工程（含 `moon.mod` 而无 `sun.mod`）。
pub fn load_moon_project(
  root : String,
  manifest_path : String,
) -> Result[SunProject, @pub.Diagnostic] {
  let manifest = match load_moon_module_manifest(manifest_path) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let module = match load_moon_module_project(root, manifest_path, manifest) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let packages : Array[PackageSpec] = []
  for pkg in module.packages {
    packages.push(pkg)
  }
  let roots = empty_project_roots(root)
  let version = if manifest.version.length() > 0 { manifest.version } else { "0.0.0" }
  roots.register(
    manifest.name,
    root,
    moon_module_source_root(root, manifest),
    version,
    "moon.mod 模块",
  )
  // 工作区成员与模块内本地依赖在根表中按模块名解析，版本无关紧要；
  // 注册表依赖由 `.mooncakes` 中的同名模块提供。
  match scan_mooncakes_directory(
    roots, @pub.path_join(root, ".mooncakes"), "项目 .mooncakes", 0,
  ) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  let moon_workspace = match find_moon_workspace_manifest(root) {
    Some(path) =>
      match load_moon_workspace_manifest(path) {
        Ok(value) => {
          let workspace_root = @pub.path_parent(path)
          for member in value.members {
            let member_root = @pub.normalize_slashes(@pub.path_join(workspace_root, member))
            if member_root == @pub.normalize_slashes(root) {
              continue
            }
            match roots.register_module_directory(member_root, "moon.work 成员") {
              Err(diag) => return Err(diag)
              Ok(_) => ()
            }
          }
          Some(value)
        }
        Err(diag) => return Err(diag)
      }
    None => None
  }
  Ok({
    root,
    module_name: module.manifest.name,
    version: module.manifest.version,
    license: module.manifest.license,
    description: module.manifest.description,
    source_dir: module.manifest.source_dir,
    packages,
    main_package: module.main_package,
    local_dependencies: [],
    modules: [module],
    workspace: None,
    profiles: [],
    lock_path: @pub.path_join(root, "sun.lock"),
    package_roots: roots,
    moon_modules: [manifest],
    moon_workspace,
  })
}

///|
/// 在模块根向上查找 `moon.work`（最多上溯到文件系统根）。
fn find_moon_workspace_manifest(start : String) -> String? {
  let mut directory = @pub.normalize_slashes(start)
  let mut steps = 0
  while directory.length() > 0 && steps < 32 {
    steps = steps + 1
    let candidate = @pub.path_join(directory, "moon.work")
    if @fs.path_exists(candidate) {
      return Some(candidate)
    }
    if directory == "/" || directory == "." {
      return None
    }
    let chars = directory.to_array()
    if chars.length() == 2 && chars[1] == ':' {
      let candidate_root = @pub.path_join(directory + "/", "moon.work")
      return if @fs.path_exists(candidate_root) { Some(candidate_root) } else { None }
    }
    let parent = @pub.path_parent(directory)
    if parent.length() == 0 || parent == directory {
      return None
    }
    directory = parent
  }
  None
}
