///|
/// 工程依赖图：统一解析 `sun.mod` 本地路径依赖、`moon.mod` 注册表依赖与
/// `moon.work` 工作区成员，构造确定排序的传递依赖图并检测循环与冲突。
///
/// 本模块只读取本地状态，不访问网络：注册表版本、校验和与传递依赖来自
/// `MOON_HOME` 下的元数据缓存与本地索引；在线下载与安装由包管理流程完成。

///|
/// 依赖图中的一个模块节点。
pub(all) struct DependencyNode {
  module_name : String
  version : String
  kind : String
  source : String
  directory : String
  checksum : String
  direct : Bool
  installed : Bool
  status : String
  notes : Array[String]
  dependencies : Array[String]
  required_by : Array[String]
  requirement_versions : Array[String]
  installed_archive : Bool
}

///|
/// 工程依赖图：根模块、排序后的节点与检测到的循环。
pub(all) struct DependencyGraph {
  root_modules : Array[String]
  nodes : Array[DependencyNode]
  cycles : Array[Array[String]]
}

///|
/// 去重并按字典序排列字符串。
pub fn graph_sorted_unique(values : Array[String]) -> Array[String] {
  let sorted = values.copy()
  sorted.mut_view().stable_sort_by(@pub.lexical_compare_text)
  let result : Array[String] = []
  for value in sorted {
    if value.length() == 0 {
      continue
    }
    if result.length() == 0 || result[result.length() - 1] != value {
      result.push(value)
    }
  }
  result
}

///|
/// 按固定分隔符拼接字符串数组。
pub fn graph_join(values : Array[String], separator : String) -> String {
  let builder = StringBuilder()
  for index, value in values {
    if index > 0 {
      builder.write_string(separator)
    }
    builder.write_string(value)
  }
  builder.to_string()
}

///|
/// 注册表模块的安装目录：`.mooncakes/<所有者>/<模块>`。
pub fn registry_install_directory(
  project_root : String,
  module_name : String,
) -> String {
  let segments = @pub.text_split_char(module_name, '/')
  if segments.length() < 2 {
    return ""
  }
  let mut unqual = segments[1]
  for index in 2..<segments.length() {
    unqual = unqual + "/" + segments[index]
  }
  @pub.path_join(
    @pub.path_join(@pub.path_join(project_root, ".mooncakes"), segments[0]),
    unqual,
  )
}

///|
/// 判断路径是否为已存在的目录。
fn graph_directory_exists(path : String) -> Bool {
  @fs.path_exists(path) && (try @fs.is_dir(path) catch { _ => false })
}

///|
/// 本地模块记录：名称、版本、来源与直接声明。
priv struct LocalModuleRecord {
  name : String
  version : String
  directory : String
  kind : String
  source : String
  local_dependencies : Array[(String, String, String, String)]
  registry_dependencies : Array[(String, String)]
}

///|
/// 读取依赖目录中模块清单的模块名与版本。
fn read_dependency_directory_version(
  directory : String,
) -> Result[(String, String, String, String), @pub.Diagnostic] {
  let moon_manifest = @pub.path_join(directory, "moon.mod")
  if @fs.path_exists(moon_manifest) {
    let manifest = match load_moon_module_manifest(moon_manifest) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    return Ok((
      manifest.name,
      if manifest.version.length() > 0 { manifest.version } else { "0.0.0" },
      "生态包",
      "moon.mod",
    ))
  }
  let sun_manifest = @pub.path_join(directory, "sun.mod")
  if @fs.path_exists(sun_manifest) {
    let manifest = match load_module_manifest(sun_manifest) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    return Ok((manifest.name, manifest.version, "本地模块", "sun.mod"))
  }
  Err(
    @driver.config_error(
      "依赖目录「" + directory + "」缺少 sun.mod 或 moon.mod。",
    ),
  )
}

///|
/// 读取单个本地模块目录的全部声明。
fn read_local_module_record(
  directory : String,
  declared_name : String,
  kind : String,
  source : String,
) -> Result[LocalModuleRecord, @pub.Diagnostic] {
  let sun_manifest_path = @pub.path_join(directory, "sun.mod")
  let moon_manifest_path = @pub.path_join(directory, "moon.mod")
  let has_sun = @fs.path_exists(sun_manifest_path)
  let has_moon = @fs.path_exists(moon_manifest_path)
  if !has_sun && !has_moon {
    return Err(
      @driver.config_error(
        "模块目录「" + directory + "」缺少 sun.mod 或 moon.mod。",
      ),
    )
  }
  let mut name = declared_name
  let mut version = "0.0.0"
  let local_dependencies : Array[(String, String, String, String)] = []
  let registry_dependencies : Array[(String, String)] = []
  if has_sun {
    let manifest = match load_module_manifest(sun_manifest_path) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    name = manifest.name
    version = manifest.version
    for dependency in manifest.dependencies {
      let path = if is_absolute_path(dependency.path) {
        @pub.normalize_slashes(dependency.path)
      } else {
        @pub.normalize_slashes(@pub.path_join(directory, dependency.path))
      }
      if !graph_directory_exists(path) {
        return Err(
          @driver.manifest_diagnostic(
            sun_manifest_path, dependency.line, dependency.column,
            @driver.SJ_DEPENDENCY,
            "依赖「" + dependency.name + "」的目录「" + dependency.path +
            "」不存在；已检查路径：" + path,
          ),
        )
      }
      let resolved = match read_dependency_directory_version(path) {
        Ok(value) => value
        Err(diag) => return Err(diag)
      }
      local_dependencies.push((dependency.name, resolved.0, path, resolved.1))
    }
  }
  if has_moon {
    let manifest = match load_moon_module_manifest(moon_manifest_path) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    if !has_sun {
      name = manifest.name
      version = if manifest.version.length() > 0 { manifest.version } else { "0.0.0" }
    }
    for dependency in manifest.dependencies {
      registry_dependencies.push((dependency.module_name, dependency.version))
    }
  }
  Ok({
    name,
    version,
    directory,
    kind,
    source,
    local_dependencies,
    registry_dependencies,
  })
}

///|
/// 已安装模块的版本与直接依赖。
priv struct InstalledModuleRecord {
  version : String
  dependencies : Array[(String, String)]
}

///|
/// 读取安装目录中的模块版本与声明依赖。
fn read_installed_module(directory : String) -> InstalledModuleRecord? {
  let moon_manifest = @pub.path_join(directory, "moon.mod")
  if @fs.path_exists(moon_manifest) {
    match load_moon_module_manifest(moon_manifest) {
      Ok(manifest) => {
        let dependencies : Array[(String, String)] = []
        for dependency in manifest.dependencies {
          dependencies.push((dependency.module_name, dependency.version))
        }
        return Some({
          version: if manifest.version.length() > 0 { manifest.version } else { "0.0.0" },
          dependencies,
        })
      }
      Err(_) => return None
    }
  }
  let sun_manifest = @pub.path_join(directory, "sun.mod")
  if @fs.path_exists(sun_manifest) {
    match load_module_manifest(sun_manifest) {
      Ok(manifest) => return Some({ version: manifest.version, dependencies: [] })
      Err(_) => return None
    }
  }
  None
}

///|
/// 列出本地注册表元数据可能所在的路径。
fn local_registry_checked_paths(module_name : String, version : String) -> Array[String] {
  let paths : Array[String] = []
  match registry_metadata_cache_path(module_name, version) {
    Ok(value) => paths.push(value)
    Err(_) => ()
  }
  match registry_index_file(module_name) {
    Some(value) => paths.push(value)
    None => ()
  }
  paths
}

///|
/// 从元数据缓存或本地索引读取指定版本的发布记录。
fn read_local_registry_metadata(
  module_name : String,
  version : String,
) -> LocalRegistryMetadata? {
  let cache_path = match registry_metadata_cache_path(module_name, version) {
    Ok(value) => value
    Err(_) => ""
  }
  if cache_path.length() > 0 && @fs.path_exists(cache_path) {
    match @driver.read_text_file(cache_path, @driver.SF_READ_CONFIG, "注册表元数据缓存") {
      Ok(text) => {
        let parsed : @json.Json? = try {
          Some(@json.parse(text))
        } catch {
          _ => None
        }
        match parsed {
          Some(value) =>
            match registry_release_from_metadata(module_name, version, value, cache_path) {
              Ok(release) =>
                return Some({ release, source: "元数据缓存" })
              Err(_) => ()
            }
          None => ()
        }
      }
      Err(_) => ()
    }
  }
  match registry_index_file(module_name) {
    Some(index_path) =>
      match read_registry_releases(module_name) {
        Ok(releases) =>
          match find_registry_release(releases, version) {
            Some(release) =>
              return Some({ release, source: "注册表索引" })
            None => ()
          }
        Err(_) => ()
      }
    None => ()
  }
  None
}

///|
/// 本地可读取的注册表发布记录及其来源。
priv struct LocalRegistryMetadata {
  release : RegistryRelease
  source : String
}

///|
/// 提取版本主版本号。
fn graph_version_major(version : String) -> Int {
  let chars = version.to_array()
  let mut end = chars.length()
  for index in 0..<chars.length() {
    if chars[index] == '.' || chars[index] == '-' || chars[index] == '+' {
      end = index
      break
    }
  }
  let mut value = 0
  for index in 0..<end {
    let ch = chars[index]
    if ch >= '0' && ch <= '9' {
      value = value * 10 + (ch.to_int() - '0'.to_int())
    }
  }
  value
}

///|
/// 判断两个版本是否处于同一 MVS 兼容集合：主版本低于 2 视为同一组，
/// 主版本不低于 2 时必须主版本相同。
fn graph_compatible_versions(left : String, right : String) -> Bool {
  let left_major = graph_version_major(left)
  let right_major = graph_version_major(right)
  if left_major < 2 && right_major < 2 {
    return true
  }
  left_major == right_major
}

///|
/// 在版本集合中选择 MVS 结果，并返回不兼容要求说明。
pub fn graph_pick_version(
  versions : Array[String],
) -> (String, String?) {
  if versions.length() == 0 {
    return ("0.0.0", Some("版本要求为空。"))
  }
  let unique = graph_sorted_unique(versions)
  let mut best = unique[0]
  for index in 1..<unique.length() {
    if compare_version_text(unique[index], best) > 0 {
      best = unique[index]
    }
  }
  for version in unique {
    if !graph_compatible_versions(version, best) {
      return (
        best,
        Some(
          "版本要求不兼容：" + graph_join(unique, "、") +
          " 不属于同一兼容主版本组。",
        ),
      )
    }
  }
  (best, None)
}

///|
/// 从依赖边表收集全部循环路径（公开给包管理流程用于安装前检测）。
pub fn collect_dependency_cycles(
  edges : Map[String, Array[String]],
  names : Array[String],
) -> Array[Array[String]] {
  let cycles : Array[Array[String]] = []
  let seen_keys : Map[String, Bool] = Map([])
  let state : Map[String, Int] = Map([])
  for name in names {
    state[name] = 0
  }
  for name in names {
    match state.get(name) {
      Some(1) | Some(2) => ()
      _ => dependency_cycle_visit(name, edges, state, [], cycles, seen_keys)
    }
  }
  cycles
}

///|
/// 深度优先访问依赖边并记录循环。
fn dependency_cycle_visit(
  name : String,
  edges : Map[String, Array[String]],
  state : Map[String, Int],
  stack : Array[String],
  cycles : Array[Array[String]],
  seen_keys : Map[String, Bool],
) -> Unit {
  state[name] = 1
  stack.push(name)
  let next = match edges.get(name) {
    Some(value) => value
    None => []
  }
  for target in next {
    let target_state = match state.get(target) {
      Some(value) => value
      None => 0
    }
    if target_state == 1 {
      let mut start = -1
      for index, item in stack {
        if item == target {
          start = index
          break
        }
      }
      if start >= 0 {
        let cycle : Array[String] = []
        for index in start..<stack.length() {
          cycle.push(stack[index])
        }
        cycle.push(target)
        let key = graph_join(cycle, "→")
        if seen_keys.get(key) is None {
          seen_keys[key] = true
          cycles.push(cycle)
        }
      }
    } else if target_state == 0 {
      dependency_cycle_visit(target, edges, state, stack, cycles, seen_keys)
    }
  }
  ignore(stack.pop())
  state[name] = 2
}

///|
/// 依赖图构建器内部状态。
priv struct GraphBuildState {
  records : Map[String, LocalModuleRecord]
  root_modules : Array[String]
  local_order : Array[String]
  registry_requirements : Map[String, Array[(String, String)]]
  edges : Map[String, Array[String]]
}

///|
fn add_edge_entry(
  edges : Map[String, Array[String]],
  from : String,
  to : String,
) -> Unit {
  if from.length() == 0 || to.length() == 0 {
    return
  }
  let existing = match edges.get(from) {
    Some(value) => value
    None => []
  }
  for item in existing {
    if item == to {
      return
    }
  }
  let next = existing.copy()
  next.push(to)
  edges[from] = next
}

///|
/// 登记一条注册表版本要求；返回是否新增。
fn add_requirement_entry(
  requirements : Map[String, Array[(String, String)]],
  module_name : String,
  version : String,
  required_by : String,
) -> Bool {
  let existing = match requirements.get(module_name) {
    Some(value) => value
    None => []
  }
  for item in existing {
    if item.0 == version && item.1 == required_by {
      return false
    }
  }
  let next = existing.copy()
  next.push((version, required_by))
  requirements[module_name] = next
  true
}

///|
/// 查找模块根中工作区成员目录。
fn collect_moon_workspace_members(
  project : SunProject,
) -> Result[Array[(String, String)], @pub.Diagnostic] {
  let members : Array[(String, String)] = []
  match project.moon_workspace {
    Some(workspace) => {
      let workspace_root = @pub.path_parent(workspace.file)
      for member_path in workspace.members {
        let directory = if member_path == "." {
          @pub.normalize_slashes(workspace_root)
        } else {
          @pub.normalize_slashes(@pub.path_join(workspace_root, member_path))
        }
        if !graph_directory_exists(directory) {
          return Err(
            @driver.manifest_diagnostic(
              workspace.file, 1, 1, @driver.SJ_WORKSPACE,
              "工作区成员「" + member_path + "」的目录「" + directory + "」不存在。",
            ),
          )
        }
        if !@fs.path_exists(@pub.path_join(directory, "moon.mod")) &&
          !@fs.path_exists(@pub.path_join(directory, "sun.mod")) {
          return Err(
            @driver.manifest_diagnostic(
              workspace.file, 1, 1, @driver.SJ_WORKSPACE,
              "工作区成员「" + member_path + "」缺少 moon.mod 或 sun.mod。",
            ),
          )
        }
        members.push((directory, "moon.work 成员"))
      }
    }
    None => ()
  }
  Ok(members)
}

///|
/// 在工程所有已知模块与 `.mooncakes` 中定位已安装模块目录。
fn locate_installed_module_directory(
  project : SunProject,
  module_name : String,
) -> String? {
  let direct = registry_install_directory(project.root, module_name)
  if direct.length() > 0 && graph_directory_exists(direct) {
    return Some(direct)
  }
  match project.package_roots.resolve_package_path(module_name) {
    Some(root) =>
      if root.module_name == module_name && graph_directory_exists(root.directory) {
        Some(root.directory)
      } else {
        None
      }
    None => None
  }
}

///|
/// 展开本地模块与本地路径依赖，返回记录、根模块与注册表要求。
fn expand_local_modules(
  project : SunProject,
  state : GraphBuildState,
) -> Result[Unit, @pub.Diagnostic] {
  let local_queue : Array[(String, String, String, String)] = []
  for module in project.modules {
    local_queue.push((
      module.root,
      module.manifest.name,
      "本地模块",
      if module.moon_manifest is Some(_) { "moon.mod" } else { "sun.mod" },
    ))
  }
  match collect_moon_workspace_members(project) {
    Ok(members) =>
      for item in members {
        local_queue.push((item.0, "", "moon.work 成员", item.1))
      }
    Err(diag) => return Err(diag)
  }
  let processed_dirs : Map[String, Bool] = Map([])
  while local_queue.length() > 0 {
    let item = local_queue.remove(0)
    let directory = item.0
    let declared_name = item.1
    let kind = item.2
    let source = item.3
    let normalized = @pub.normalize_slashes(directory)
    if processed_dirs.get(normalized) is Some(_) {
      continue
    }
    processed_dirs[normalized] = true
    let record = match read_local_module_record(
      normalized, declared_name, kind, source,
    ) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let record_name = record.name
    if state.records.get(record_name) is None {
      state.records[record_name] = record
      state.local_order.push(record_name)
    }
    let is_root = declared_name.length() > 0 &&
      (kind == "本地模块" || kind == "moon.work 成员")
    if is_root && !state.root_modules.contains(record_name) {
      state.root_modules.push(record_name)
    }
    let local_deps = record.local_dependencies
    for dep in local_deps {
      let declared = dep.0
      let target_name = dep.1
      let dep_directory = dep.2
      add_edge_entry(state.edges, record_name, target_name)
      if state.records.get(target_name) is None &&
        processed_dirs.get(@pub.normalize_slashes(dep_directory)) is None {
        local_queue.push((dep_directory, target_name, "本地依赖", "sun.mod"))
      }
      let _ = declared
    }
    for dep in record.registry_dependencies {
      ignore(
        add_requirement_entry(
          state.registry_requirements, dep.0, dep.1, record_name,
        ),
      )
    }
  }
  if state.root_modules.length() == 0 {
    for module in project.modules {
      state.root_modules.push(module.manifest.name)
    }
  }
  Ok(())
}

///|
/// 为注册表要求解析节点；返回是否发现新要求。
fn resolve_registry_requirements(
  project : SunProject,
  state : GraphBuildState,
  registry_nodes : Map[String, DependencyNode],
  registry_edges : Map[String, Array[String]],
) -> Bool {
  let local_override : Map[String, Bool] = Map([])
  for name in state.records.keys() {
    local_override[name] = true
  }
  let names : Array[String] = []
  for name in state.registry_requirements.keys() {
    if local_override.get(name) is None {
      names.push(name)
    }
  }
  names.mut_view().stable_sort_by(@pub.lexical_compare_text)
  let mut changed = false
  for name in names {
    let requirements = match state.registry_requirements.get(name) {
      Some(value) => value
      None => []
    }
    let versions : Array[String] = []
    let required_by_raw : Array[String] = []
    for req in requirements {
      versions.push(req.0)
      required_by_raw.push(req.1)
    }
    let sorted_versions = graph_sorted_unique(versions)
    let picked = graph_pick_version(sorted_versions)
    let selected = picked.0
    let notes : Array[String] = []
    match picked.1 {
      Some(message) => notes.push(message)
      None => ()
    }
    let install_dir = match locate_installed_module_directory(project, name) {
      Some(value) => value
      None => registry_install_directory(project.root, name)
    }
    let metadata = read_local_registry_metadata(name, selected)
    let mut source = "注册表"
    let mut checksum = ""
    let mut upstream_deps : Array[(String, String)] = []
    match metadata {
      Some(value) => {
        source = value.source
        checksum = value.release.checksum
        upstream_deps = value.release.dependencies
      }
      None => {
        notes.push(
          "本地缺少「" + name + "@" + selected +
          "」的注册表元数据；已检查：" +
          graph_join(local_registry_checked_paths(name, selected), "、"),
        )
      }
    }
    let installed_info = read_installed_module(install_dir)
    let mut installed = false
    let mut installed_version = ""
    match installed_info {
      Some(info) => {
        installed_version = info.version
        installed = info.version == selected
        if upstream_deps.length() == 0 {
          upstream_deps = info.dependencies
        }
      }
      None => ()
    }
    let dependency_names : Array[String] = []
    for dep in upstream_deps {
      dependency_names.push(dep.0)
      let added = add_requirement_entry(
        state.registry_requirements, dep.0, dep.1, name,
      )
      if added {
        changed = true
      }
      if local_override.get(dep.0) is Some(_) ||
        state.records.get(dep.0) is Some(_) {
        add_edge_entry(registry_edges, name, dep.0)
      } else {
        add_edge_entry(registry_edges, name, dep.0)
      }
    }
    let mut archive_ok = false
    let mut status = if installed {
      "已安装"
    } else if installed_info is Some(_) {
      "版本不一致"
    } else {
      "缺失"
    }
    if installed_info is Some(_) && !installed && installed_version.length() > 0 {
      notes.push(
        "已安装版本 " + installed_version + "，声明要求 " + selected + "。",
      )
    }
    if picked.1 is Some(_) {
      status = "版本冲突"
    }
    if checksum.length() > 0 {
      match check_registry_archive_with_checksum(name, selected, checksum) {
        Ok(ArchiveCheck::Verified(_)) => archive_ok = true
        Ok(ArchiveCheck::Mismatch(expected, actual)) => {
          notes.push(
            "缓存归档校验和不一致：期望 " + expected + "，实际 " + actual +
            "；请运行 `sun fetch` 重新下载。",
          )
          status = "缓存不一致"
        }
        Ok(ArchiveCheck::Missing) => {
          match registry_archive_path(name, selected) {
            Some(path) => notes.push("缓存归档缺失：" + path)
            None => ()
          }
        }
        Ok(ArchiveCheck::Unverifiable) => {
          notes.push("缓存归档缺少可用校验和，无法验证。")
        }
        Err(diag) => notes.push(diag.message)
      }
    } else if metadata is None {
      notes.push("缺少校验和，无法验证缓存归档。")
    }
    let previous_versions = match registry_nodes.get(name) {
      Some(node) => node.requirement_versions
      None => []
    }
    if previous_versions != sorted_versions {
      changed = true
    }
    let node : DependencyNode = {
      module_name: name,
      version: selected,
      kind: "注册表依赖",
      source,
      directory: install_dir,
      checksum,
      direct: false,
      installed,
      status,
      notes: graph_sorted_unique(notes),
      dependencies: graph_sorted_unique(dependency_names),
      required_by: graph_sorted_unique(required_by_raw),
      requirement_versions: sorted_versions,
      installed_archive: archive_ok,
    }
    registry_nodes[name] = node
  }
  changed
}

///|
/// 构造工程依赖图（只读本地状态）。
pub fn build_dependency_graph(
  project : SunProject,
) -> Result[DependencyGraph, @pub.Diagnostic] {
  let state : GraphBuildState = {
    records: Map([]),
    root_modules: [],
    local_order: [],
    registry_requirements: Map([]),
    edges: Map([]),
  }
  match expand_local_modules(project, state) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  let registry_nodes : Map[String, DependencyNode] = Map([])
  let registry_edges : Map[String, Array[String]] = Map([])
  let mut iteration = 0
  while iteration < 64 {
    iteration = iteration + 1
    let changed = resolve_registry_requirements(
      project, state, registry_nodes, registry_edges,
    )
    if !changed {
      break
    }
  }
  // 合并本地与注册表边，并补充本地模块到其依赖模块的边。
  let all_edges : Map[String, Array[String]] = Map([])
  for from in state.edges.keys() {
    match state.edges.get(from) {
      Some(targets) =>
        for target in targets {
          add_edge_entry(all_edges, from, target)
        }
      None => ()
    }
  }
  for from in registry_edges.keys() {
    match registry_edges.get(from) {
      Some(targets) =>
        for target in targets {
          add_edge_entry(all_edges, from, target)
        }
      None => ()
    }
  }
  let local_override : Map[String, Bool] = Map([])
  for name in state.records.keys() {
    local_override[name] = true
  }
  for name in state.local_order {
    let record = match state.records.get(name) {
      Some(value) => value
      None => continue
    }
    for dep in record.registry_dependencies {
      if local_override.get(dep.0) is Some(_) ||
        registry_nodes.get(dep.0) is Some(_) {
        add_edge_entry(all_edges, name, dep.0)
      }
    }
  }
  // 组装本地节点。
  let merged : Map[String, DependencyNode] = Map([])
  for name in state.local_order {
    let record = match state.records.get(name) {
      Some(value) => value
      None => continue
    }
    let dependency_names : Array[String] = []
    for dep in record.local_dependencies {
      dependency_names.push(dep.1)
    }
    for dep in record.registry_dependencies {
      if local_override.get(dep.0) is Some(_) ||
        registry_nodes.get(dep.0) is Some(_) {
        dependency_names.push(dep.0)
      }
    }
    let required_by : Array[String] = []
    for from in all_edges.keys() {
      match all_edges.get(from) {
        Some(targets) =>
          if targets.contains(name) {
            required_by.push(from)
          }
        None => ()
      }
    }
    let notes : Array[String] = []
    match registry_nodes.get(name) {
      Some(node) => {
        notes.push("本地模块覆盖注册表依赖。")
        if node.requirement_versions.length() > 0 {
          let picked = graph_pick_version(node.requirement_versions)
          if picked.1 is None &&
            compare_version_text(record.version, picked.0) < 0 {
            notes.push(
              "本地模块「" + name + "」版本 " + record.version +
              " 低于声明要求 " + picked.0 + "；使用本地版本。",
            )
          }
        }
      }
      None => ()
    }
    let node : DependencyNode = {
      module_name: name,
      version: record.version,
      kind: record.kind,
      source: record.source,
      directory: record.directory,
      checksum: "",
      direct: false,
      installed: true,
      status: "正常",
      notes: graph_sorted_unique(notes),
      dependencies: graph_sorted_unique(dependency_names),
      required_by: graph_sorted_unique(required_by),
      requirement_versions: [],
      installed_archive: false,
    }
    merged[name] = node
  }
  for name in registry_nodes.keys() {
    match registry_nodes.get(name) {
      Some(node) => merged[name] = node
      None => ()
    }
  }
  let all_names : Array[String] = []
  for name in merged.keys() {
    all_names.push(name)
  }
  all_names.mut_view().stable_sort_by(@pub.lexical_compare_text)
  let cycles = collect_dependency_cycles(all_edges, all_names)
  let cycle_members : Map[String, Bool] = Map([])
  for cycle in cycles {
    for item in cycle {
      cycle_members[item] = true
    }
  }
  let direct_names : Map[String, Bool] = Map([])
  for root in state.root_modules {
    match all_edges.get(root) {
      Some(targets) =>
        for target in targets {
          direct_names[target] = true
        }
      None => ()
    }
  }
  let nodes : Array[DependencyNode] = []
  for name in all_names {
    let node = match merged.get(name) {
      Some(value) => value
      None => continue
    }
    let dependency_names = match all_edges.get(name) {
      Some(value) => graph_sorted_unique(value)
      None => node.dependencies
    }
    let required_by : Array[String] = []
    for from in all_edges.keys() {
      match all_edges.get(from) {
        Some(targets) =>
          if targets.contains(name) {
            required_by.push(from)
          }
        None => ()
      }
    }
    let notes = node.notes.copy()
    if cycle_members.get(name) is Some(_) {
      notes.push("处于循环依赖路径中。")
    }
    nodes.push({
      ..node,
      direct: direct_names.get(name) is Some(_),
      notes: graph_sorted_unique(notes),
      dependencies: dependency_names,
      required_by: graph_sorted_unique(required_by),
    })
  }
  let sorted_roots = state.root_modules.copy()
  sorted_roots.mut_view().stable_sort_by(@pub.lexical_compare_text)
  let sorted_cycles = cycles.copy()
  sorted_cycles.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(graph_join(left, "→"), graph_join(right, "→"))
  })
  Ok({ root_modules: sorted_roots, nodes, cycles: sorted_cycles })
}
