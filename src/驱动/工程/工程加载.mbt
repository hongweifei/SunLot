///|
/// 工程与工作区定位、清单解析、依赖加载与配置档解析。

///|
/// 工程定位结果。
pub(all) struct ProjectLocation {
  root : String
  module_manifest : String?
  workspace_manifest : String?
  explicit_file : String?
  /// 同目录或上溯找到的 MoonBit 清单：`moon.mod` 与 `moon.work`。
  moon_module_manifest : String?
  moon_workspace_manifest : String?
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
/// 判断目录是否直接声明了任一工程清单或包清单。
fn declares_project_or_package_manifest(directory : String) -> Bool {
  @fs.path_exists(@pub.path_join(directory, "sun.mod")) ||
  @fs.path_exists(@pub.path_join(directory, "sun.work")) ||
  @fs.path_exists(@pub.path_join(directory, "moon.mod")) ||
  @fs.path_exists(@pub.path_join(directory, "moon.work")) ||
  @fs.path_exists(@pub.path_join(directory, "sun.pkg")) ||
  @fs.path_exists(@pub.path_join(directory, "moon.pkg"))
}

///|
/// 判断目录是否直接包含源文件。
fn contains_direct_sources(directory : String) -> Bool {
  for name in direct_source_files(directory) {
    let _ = name
    return true
  }
  false
}

///|
/// 判定起始目录应按独立源文件工程处理：既无工程或包清单，又直接含源文件。
fn is_standalone_source_directory(
  start : String,
  explicit_file : String?,
) -> Bool {
  if declares_project_or_package_manifest(start) {
    return false
  }
  match explicit_file {
    Some(_) => true
    None => contains_direct_sources(start)
  }
}

///|
/// 规范化用于成员身份比较的目录路径：统一斜杠并去掉尾部多余斜杠。
fn normalize_directory_identity(path : String) -> String {
  let normalized = @pub.normalize_slashes(path)
  let chars = normalized.to_array()
  let mut end = chars.length()
  while end > 1 && chars[end - 1] == '/' {
    if end == 3 && chars[1] == ':' {
      break
    }
    end = end - 1
  }
  String::from_array(chars[0:end])
}

///|
/// 工作区成员身份判定：`moon.work` 只对显式登记的成员模块及其根目录生效。
fn is_moon_workspace_member(
  workspace_path : String,
  module_root : String,
) -> Bool {
  let workspace_root = normalize_directory_identity(@pub.path_parent(workspace_path))
  let normalized_module = normalize_directory_identity(module_root)
  match load_moon_workspace_manifest(workspace_path) {
    Ok(workspace) => {
      for member in workspace.members {
        let member_path = if member == "." {
          workspace_root
        } else {
          normalize_directory_identity(@pub.path_join(workspace_root, member))
        }
        if member_path == normalized_module {
          return true
        }
      }
      false
    }
    // 畸形工作区仍交由后续加载阶段给出精确诊断，不在定位阶段静默跳过。
    Err(_) => true
  }
}

///|
/// 自模块根上溯查找显式包含该模块的工作区清单；未登记的祖先 `moon.work`
/// 不改变模块归属，避免任意嵌套模块继承无关工作区。
pub fn find_moon_workspace_for_module(
  start : String,
  module_root : String,
) -> String? {
  let mut directory = normalize_directory_identity(start)
  let normalized_module = normalize_directory_identity(module_root)
  let mut steps = 0
  while directory.length() > 0 && steps < 32 {
    steps = steps + 1
    let candidate = @pub.path_join(directory, "moon.work")
    if @fs.path_exists(candidate) &&
      is_moon_workspace_member(candidate, normalized_module) {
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
    directory = normalize_directory_identity(parent)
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
  let moon_module = find_upward(start, "moon.mod")
  let moon_workspace = match moon_module {
    Some(manifest) => {
      let module_root = @pub.path_parent(manifest)
      find_moon_workspace_for_module(start, module_root)
    }
    None => find_upward(start, "moon.work")
  }
  // 启动目录只有旧版 JSON 清单而没有 moon.mod：就地快速失败，不再上溯到
  // 父目录的无关模块，否则错误会指向用户没在编辑的工程。
  if !@fs.path_exists(@pub.path_join(start, "moon.mod")) &&
    @fs.path_exists(@pub.path_join(start, "moon.mod.json")) {
    let legacy = @pub.path_join(start, "moon.mod.json")
    return Err(
      @driver.manifest_diagnostic(
        legacy, 1, 1, @driver.SJ_MANIFEST_SYNTAX,
        "检测到旧版 JSON 模块清单「" + legacy +
        "」；MoonBit 生态已迁移到 moon.mod，请运行 moon fmt 迁移后重试。",
      ),
    )
  }
  // 起始目录自身没有清单、但直接提供源文件：按独立源文件工程处理，不上溯，
  // 以免把临时目录或样本目录误判为上层模块的包。
  if is_standalone_source_directory(start, explicit_file) {
    return Ok({
      root: start,
      module_manifest: None,
      workspace_manifest: None,
      explicit_file,
      moon_module_manifest: None,
      moon_workspace_manifest: None,
    })
  }
  let root = match (workspace, module_manifest, moon_module, moon_workspace) {
    (Some(ws), _, _, _) => {
      let parent = @pub.path_parent(ws)
      if parent.length() > 0 { parent } else { start }
    }
    (None, Some(manifest), _, _) => {
      let parent = @pub.path_parent(manifest)
      if parent.length() > 0 { parent } else { start }
    }
    // MoonBit 工作区成员模块以模块自身的 moon.mod 为工程根；
    // moon.work 只扩展可解析的工作区成员，不改变模块源码根。
    (None, None, Some(manifest), _) => {
      let parent = @pub.path_parent(manifest)
      if parent.length() > 0 { parent } else { start }
    }
    (None, None, None, Some(ws)) => {
      let parent = @pub.path_parent(ws)
      if parent.length() > 0 { parent } else { start }
    }
    (None, None, None, None) => start
  }
  Ok({
    root,
    module_manifest,
    workspace_manifest: workspace,
    explicit_file,
    moon_module_manifest: moon_module,
    moon_workspace_manifest: moon_workspace,
  })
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
  if @fs.path_exists(moon_mod) {
    let manifest = match load_moon_module_manifest(moon_mod) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    return Ok({
      declared_name: dependency.name,
      module_name: manifest.name,
      directory: path,
      source_root: moon_module_source_root(path, manifest),
      module_version: if manifest.version.length() > 0 {
        manifest.version
      } else {
        "0.0.0"
      },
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
  let moon_manifest_path = @pub.path_join(root, "moon.mod")
  let (moon_dependencies, moon_manifest) = if @fs.path_exists(moon_manifest_path) {
    let moon = match load_moon_module_manifest(moon_manifest_path) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    (moon.dependencies, Some(moon_manifest_path))
  } else {
    ([], None)
  }
  Ok({
    root,
    manifest,
    packages: ordered,
    dependencies,
    profiles: manifest.profiles,
    main_package,
    moon_dependencies,
    moon_manifest,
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
  let roots = empty_project_roots(root)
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
    let member_source = if is_absolute_path(module.manifest.source_dir) {
      @pub.normalize_slashes(module.manifest.source_dir)
    } else {
      @pub.normalize_slashes(@pub.path_join(member_root, module.manifest.source_dir))
    }
    roots.register(
      module.manifest.name,
      member_root,
      member_source,
      module.manifest.version,
      "sun.work 成员",
    )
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
  match scan_mooncakes_directory(
    roots, @pub.path_join(root, ".mooncakes"), "项目 .mooncakes", 0,
  ) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  for module in modules {
    let member_cakes = @pub.path_join(module.root, ".mooncakes")
    match scan_mooncakes_directory(roots, member_cakes, "模块 .mooncakes", 0) {
      Err(diag) => return Err(diag)
      Ok(_) => ()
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
    package_roots: roots,
    moon_modules: [],
    moon_workspace: None,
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
  let roots = empty_project_roots(root)
  let module_source = if is_absolute_path(module.manifest.source_dir) {
    @pub.normalize_slashes(module.manifest.source_dir)
  } else {
    @pub.normalize_slashes(@pub.path_join(root, module.manifest.source_dir))
  }
  roots.register(
    module.manifest.name,
    root,
    module_source,
    module.manifest.version,
    "sun.mod 模块",
  )
  for dependency in module.dependencies {
    roots.register(
      dependency.module_name,
      dependency.directory,
      dependency.source_root,
      dependency.module_version,
      dependency.kind,
    )
  }
  match scan_mooncakes_directory(
    roots, @pub.path_join(root, ".mooncakes"), "项目 .mooncakes", 0,
  ) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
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
    package_roots: roots,
    moon_modules: [],
    moon_workspace: None,
  })
}

///|
fn has_legacy_manifest(path : String) -> Bool {
  @fs.path_exists(@pub.path_join(path, "moon.mod.json")) ||
  @fs.path_exists(@pub.path_join(path, "moon.pkg.json")) ||
  @fs.path_exists(@pub.path_join(@pub.path_join(path, "src"), "moon.pkg.json"))
}

///|
/// 为直接提供的单文件或目录创建源文件工程，供检查与构建使用。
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
    package_file: None,
    package_type: Some(PackageType::Executable),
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
    moon_dependencies: [],
    moon_manifest: None,
  }
  let roots = match package_roots_for_root(root) {
    Err(diag) => return Err(diag)
    Ok(value) => value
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
    package_roots: roots,
    moon_modules: [],
    moon_workspace: None,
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
        None =>
          match location.moon_module_manifest {
            Some(manifest) => load_moon_project(location.root, manifest)
            None => load_standalone_project(location)
          }
      }
  }
}

///|
/// 加载当前目录所属工程。
pub fn load_current_project() -> Result[SunProject, @pub.Diagnostic] {
  load_sun_project(".")
}
