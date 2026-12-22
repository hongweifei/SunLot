///|
/// 工程与工作区定位、清单解析、依赖加载与配置档解析。

///|
/// 工程定位结果。
pub(all) struct ProjectLocation {
  root : String
  module_manifest : String?
  workspace_manifest : String?
  explicit_file : String?
}

///|
/// 将路径转换为绝对路径。
pub fn absolute_path(path : String) -> String {
  let normalized = @pub.normalize_slashes(path)
  if is_absolute_path(normalized) {
    return normalized
  }
  let cwd = match @env.current_dir() {
    Some(value) => @pub.normalize_slashes(value)
    None => "."
  }
  if normalized == "." || normalized.length() == 0 {
    return cwd
  }
  let rel = if @pub.text_starts_with(normalized, "./") {
    String::from_array(normalized.to_array()[2:normalized.length()])
  } else {
    normalized
  }
  @pub.path_join(cwd, rel)
}

///|
fn find_upward(start_directory : String, file_name : String) -> String? {
  let mut directory = @pub.normalize_slashes(start_directory)
  let mut steps = 0
  while directory.length() > 0 && steps < 32 {
    steps = steps + 1
    let candidate = @pub.path_join(directory, file_name)
    if @fs.path_exists(candidate) {
      return Some(candidate)
    }
    if directory == "/" || directory == "." {
      return None
    }
    let chars = directory.to_array()
    if chars.length() == 2 && chars[1] == ':' {
      return None
    }
    let parent = @pub.path_parent(directory)
    if parent.length() == 0 || parent == directory {
      return None
    }
    directory = parent
  }
  None
}

///|
/// 定位工程或工作区根目录。
pub fn resolve_project_location(path : String) -> Result[ProjectLocation, @pub.Diagnostic] {
  let target = absolute_path(path)
  if !@fs.path_exists(target) {
    return Err(
      @driver.input_error(path, @driver.SF_READ_SOURCE, "无法读取工程路径「" + path + "」：路径不存在。"),
    )
  }
  let is_dir = try @fs.is_dir(target) catch { _ => false }
  let explicit_file = if is_dir { None } else { Some(target) }
  let start = if is_dir {
    target
  } else {
    let parent = @pub.path_parent(target)
    if parent.length() > 0 { parent } else { target }
  }
  let workspace = find_upward(start, "sun.work")
  let module_manifest = find_upward(start, "sun.mod")
  let root = match (workspace, module_manifest) {
    (Some(ws), _) => {
      let parent = @pub.path_parent(ws)
      if parent.length() > 0 { parent } else { start }
    }
    (None, Some(manifest)) => {
      let parent = @pub.path_parent(manifest)
      if parent.length() > 0 { parent } else { start }
    }
    (None, None) => start
  }
  Ok({ root, module_manifest, workspace_manifest: workspace, explicit_file })
}

///|
/// 由依赖区块解析单个依赖目录。
fn load_dependency(
  dependency : DependencyManifest,
  base_root : String,
) -> Result[LocalDependency, @pub.Diagnostic] {
  let path = if is_absolute_path(dependency.path) {
    @pub.normalize_slashes(dependency.path)
  } else {
    @pub.normalize_slashes(@pub.path_join(base_root, dependency.path))
  }
  if !@fs.path_exists(path) || !(try @fs.is_dir(path) catch { _ => false }) {
    return Err(
      @driver.manifest_diagnostic(
        "<依赖>", dependency.line, dependency.column, @driver.SJ_DEPENDENCY,
        "依赖「" + dependency.name + "」的目录「" + dependency.path + "」不存在。",
      ),
    )
  }
  let sun_mod = @pub.path_join(path, "sun.mod")
  if @fs.path_exists(sun_mod) {
    let manifest = match load_module_manifest(sun_mod) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let source_root = if is_absolute_path(manifest.source_dir) {
      @pub.normalize_slashes(manifest.source_dir)
    } else {
      @pub.normalize_slashes(@pub.path_join(path, manifest.source_dir))
    }
    return Ok({
      declared_name: dependency.name,
      module_name: manifest.name,
      directory: path,
      source_root,
      module_version: manifest.version,
      kind: "本地模块",
      features: dependency.features,
      manifest_path: sun_mod,
    })
  }
  let moon_mod = @pub.path_join(path, "moon.mod")
  let moon_pkg = @pub.path_join(path, "moon.pkg")
  if @fs.path_exists(moon_mod) && @fs.path_exists(moon_pkg) {
    let name = match read_manifest_field(moon_mod, "name") {
      Some(value) => value
      None => dependency.name
    }
    let version = match read_manifest_field(moon_mod, "version") {
      Some(value) => value
      None => "0.0.0"
    }
    let source_dir = match read_manifest_field(moon_mod, "source") {
      Some(value) => value
      None => if @fs.path_exists(@pub.path_join(path, "src")) { "src" } else { "." }
    }
    let source_root = @pub.normalize_slashes(@pub.path_join(path, source_dir))
    return Ok({
      declared_name: dependency.name,
      module_name: name,
      directory: path,
      source_root,
      module_version: version,
      kind: "生态包",
      features: dependency.features,
      manifest_path: moon_mod,
    })
  }
  Err(
    @driver.manifest_diagnostic(
      "<依赖>", dependency.line, dependency.column, @driver.SJ_DEPENDENCY,
      "依赖目录「" + dependency.path + "」缺少 sun.mod 或 moon.mod/moon.pkg。",
    ),
  )
}

///|
fn load_ordered_dependencies(
  dependencies : Array[DependencyManifest],
  base_root : String,
) -> Result[Array[LocalDependency], @pub.Diagnostic] {
  let result : Array[LocalDependency] = []
  for dependency in dependencies {
    let loaded = match load_dependency(dependency, base_root) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    for existing in result {
      if existing.declared_name == loaded.declared_name {
        return Err(
          @driver.manifest_diagnostic(
            "<依赖>", dependency.line, dependency.column, @driver.SJ_DEPENDENCY,
            "依赖名称「" + loaded.declared_name + "」重复。",
          ),
        )
      }
    }
    result.push(loaded)
  }
  Ok(result)
}

///|
/// 合并工作区共享依赖与模块依赖；模块同名依赖优先。
fn merge_shared_dependencies(
  module_deps : Array[LocalDependency],
  shared : Array[LocalDependency],
) -> Array[LocalDependency] {
  let result : Array[LocalDependency] = []
  for dep in module_deps {
    result.push(dep)
  }
  for dep in shared {
    let mut exists = false
    for existing in result {
      if existing.declared_name == dep.declared_name {
        exists = true
      }
    }
    if !exists {
      result.push(dep)
    }
  }
  result
}

///|
/// 加载单个模块工程。
pub fn load_module_project(
  root : String,
  shared_dependencies : Array[LocalDependency],
) -> Result[ModuleProject, @pub.Diagnostic] {
  let manifest_path = @pub.path_join(root, "sun.mod")
  let manifest = match load_module_manifest(manifest_path) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let source_root = if is_absolute_path(manifest.source_dir) {
    @pub.normalize_slashes(manifest.source_dir)
  } else {
    @pub.normalize_slashes(@pub.path_join(root, manifest.source_dir))
  }
  let module_deps = match load_ordered_dependencies(manifest.dependencies, root) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let dependencies = merge_shared_dependencies(module_deps, shared_dependencies)
  let discovered = match discover_module_packages(
    root, manifest.name, source_root, root, false, PackageType::Executable,
  ) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  if discovered.length() == 0 {
    return Err(
      @driver.manifest_diagnostic(
        manifest_path, 1, 1, @driver.SJ_DEPENDENCY,
        "模块「" + manifest.name + "」未发现源文件。",
      ),
    )
  }
  let packages : Array[PackageSpec] = []
  for pkg in discovered {
    packages.push(pkg)
  }
  match expand_local_dependency_packages(packages, dependencies, root) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  let ordered = match order_packages_by_dependencies(packages) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let main_package = choose_main_package(ordered, manifest.name)
  Ok({
    root,
    manifest,
    packages: ordered,
    dependencies,
    profiles: manifest.profiles,
    main_package,
  })
}

///|
/// 合并模块清单中与工作区共享的配置档定义。
fn merge_profile_definitions(
  module_profiles : Array[ProfileDefinition],
  shared_profiles : Array[ProfileDefinition],
) -> Array[ProfileDefinition] {
  let result : Array[ProfileDefinition] = []
  for shared in shared_profiles {
    result.push(shared)
  }
  for profile in module_profiles {
    let mut replaced = false
    for index in 0..<result.length() {
      if result[index].name == profile.name {
        let base = result[index]
        result[index] = {
          name: profile.name,
          inherit: match profile.inherit {
            Some(value) => Some(value)
            None => base.inherit
          },
          opt_level: match profile.opt_level {
            Some(value) => Some(value)
            None => base.opt_level
          },
          debug_info: match profile.debug_info {
            Some(value) => Some(value)
            None => base.debug_info
          },
          backend: match profile.backend {
            Some(value) => Some(value)
            None => base.backend
          },
          target: match profile.target {
            Some(value) => Some(value)
            None => base.target
          },
          line: profile.line,
        }
        replaced = true
      }
    }
    if !replaced {
      result.push(profile)
    }
  }
  result
}

///|
/// 加载工作区工程。
pub fn load_workspace_project(
  root : String,
  workspace_path : String,
) -> Result[SunProject, @pub.Diagnostic] {
  let workspace = match load_workspace_manifest(workspace_path) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let shared_deps = match load_ordered_dependencies(workspace.dependencies, root) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let modules : Array[ModuleProject] = []
  let packages : Array[PackageSpec] = []
  for member in workspace.members {
    let member_root = @pub.normalize_slashes(@pub.path_join(root, member))
    if !@fs.path_exists(@pub.path_join(member_root, "sun.mod")) {
      return Err(
        @driver.manifest_diagnostic(
          workspace_path, 1, 1, @driver.SJ_WORKSPACE,
          "工作区成员「" + member + "」缺少 sun.mod。",
        ),
      )
    }
    let module = match load_module_project(member_root, shared_deps) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    for existing in modules {
      if existing.manifest.name == module.manifest.name {
        return Err(
          @driver.manifest_diagnostic(
            workspace_path, 1, 1, @driver.SJ_WORKSPACE,
            "工作区成员模块名「" + module.manifest.name + "」重复。",
          ),
        )
      }
    }
    modules.push({
      ..module,
      profiles: merge_profile_definitions(module.profiles, workspace.profiles),
    })
    for pkg in module.packages {
      packages.push(pkg)
    }
  }
  let first = modules[0]
  let main_package = if first.main_package.length() > 0 {
    first.main_package
  } else {
    choose_main_package(packages, first.manifest.name)
  }
  Ok({
    root,
    module_name: first.manifest.name,
    version: first.manifest.version,
    license: first.manifest.license,
    description: first.manifest.description,
    source_dir: first.manifest.source_dir,
    packages,
    main_package,
    local_dependencies: shared_deps,
    modules,
    workspace: Some(workspace),
    profiles: workspace.profiles,
    lock_path: @pub.path_join(root, "sun.lock"),
  })
}

///|
fn load_single_module_project(
  root : String,
  manifest_path : String,
) -> Result[SunProject, @pub.Diagnostic] {
  let module = match load_module_project(root, []) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let packages : Array[PackageSpec] = []
  for pkg in module.packages {
    packages.push(pkg)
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
    local_dependencies: module.dependencies,
    modules: [module],
    workspace: None,
    profiles: module.profiles,
    lock_path: @pub.path_join(root, "sun.lock"),
  })
}

///|
fn has_legacy_manifest(path : String) -> Bool {
  @fs.path_exists(@pub.path_join(path, "moon.mod.json")) ||
  @fs.path_exists(@pub.path_join(path, "moon.pkg.json")) ||
  @fs.path_exists(@pub.path_join(@pub.path_join(path, "src"), "moon.pkg.json"))
}

///|
/// 为无清单的单文件或目录创建直接源文件工程，仅供检查/构建直接源文件使用。
fn load_standalone_project(location : ProjectLocation) -> Result[SunProject, @pub.Diagnostic] {
  let root = location.root
  if has_legacy_manifest(root) {
    return Err(
      @driver.manifest_diagnostic(
        @pub.path_join(root, "moon.mod.json"), 1, 1, @driver.SJ_MANIFEST_SYNTAX,
        "检测到 JSON 格式清单；SunLot 工程清单使用区块 DSL 的 sun.mod 与 sun.pkg。",
      ),
    )
  }
  let files : Array[String] = []
  match location.explicit_file {
    Some(file) => files.push(file)
    None => {
      let entries = try @fs.read_dir(root).to_owned() catch { @fs.IOError(_) => [] }
      for name in entries {
        let full = @pub.path_join(root, name)
        let is_dir = try @fs.is_dir(full) catch { _ => false }
        if !is_dir && @driver.is_source_file(name) {
          files.push(full)
        }
      }
    }
  }
  if files.length() == 0 {
    return Err(
      @driver.manifest_diagnostic(
        root, 1, 1, @driver.SJ_DEPENDENCY, "未找到可检查的源文件。",
      ),
    )
  }
  let name = match location.explicit_file {
    Some(file) => @pub.path_last_segment(file)
    None => @pub.path_last_segment(root)
  }
  let module_name = if name.length() > 0 { name } else { "主包" }
  let config : ProjectConfig = {
    project_root: Some(root),
    package_file: None,
    package_name: Some(module_name),
    package_type: Some(PackageType::Executable),
    backend: None,
    imports: [],
  }
  let pkg : PackageSpec = {
    package_name: module_name,
    module_name,
    directory: root,
    files,
    config,
    external: false,
  }
  let manifest : ModuleManifest = {
    file: @pub.path_join(root, "sun.mod"),
    name: module_name,
    version: "0.0.0",
    license: "",
    description: "",
    source_dir: ".",
    dependencies: [],
    profiles: [],
  }
  let module : ModuleProject = {
    root,
    manifest,
    packages: [pkg],
    dependencies: [],
    profiles: manifest.profiles,
    main_package: if pkg.config.package_type == Some(PackageType::Executable) { module_name } else { "" },
  }
  Ok({
    root,
    module_name,
    version: "0.0.0",
    license: "",
    description: "",
    source_dir: ".",
    packages: [pkg],
    main_package: module.main_package,
    local_dependencies: [],
    modules: [module],
    workspace: None,
    profiles: [],
    lock_path: @pub.path_join(root, "sun.lock"),
  })
}

///|
/// 按路径加载工程、工作区或直接源文件。
pub fn load_sun_project(path : String) -> Result[SunProject, @pub.Diagnostic] {
  let location = match resolve_project_location(path) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match location.workspace_manifest {
    Some(workspace) => load_workspace_project(location.root, workspace)
    None =>
      match location.module_manifest {
        Some(manifest) =>
          load_single_module_project(location.root, manifest)
        None => load_standalone_project(location)
      }
  }
}

///|
/// 加载当前目录所属工程。
pub fn load_current_project() -> Result[SunProject, @pub.Diagnostic] {
  load_sun_project(".")
}
