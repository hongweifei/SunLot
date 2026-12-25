///|
/// 锁文件、依赖图与工程元数据输出。

///|
fn lock_error(message : String) -> @pub.Diagnostic {
  @driver.manifest_diagnostic("<锁文件>", 1, 1, @driver.SJ_LOCK, message)
}

///|
fn json_string(text : String) -> String {
  "\"" + @pub.json_escape_text(text) + "\""
}

///|
fn json_bool(value : Bool) -> String {
  if value { "true" } else { "false" }
}

///|
fn file_relative(root : String, path : String) -> String {
  let normalized_root = @pub.normalize_slashes(root)
  let normalized_path = @pub.normalize_slashes(path)
  let relative = @pub.relative_path(normalized_root, normalized_path)
  if @pub.text_starts_with(relative, "../") || relative == ".." {
    normalized_path
  } else if relative.length() == 0 {
    @pub.path_last_segment(normalized_path)
  } else {
    relative
  }
}

///|
fn dedupe_sorted_sources(entries : Array[(String, String)]) -> Array[(String, String)] {
  let seen : Map[String, Bool] = Map([])
  let unique : Array[(String, String)] = []
  for entry in entries {
    if seen.get(entry.0) != Some(true) {
      seen[entry.0] = true
      unique.push(entry)
    }
  }
  unique.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.0, right.0)
  })
  unique
}

///|
fn module_source_entries(
  project_root : String,
  module : ModuleProject,
) -> Array[(String, String)] {
  let entries : Array[(String, String)] = []
  entries.push((file_relative(project_root, module.manifest.file), module.manifest.file))
  for pkg in module.packages {
    if pkg.external {
      continue
    }
    match pkg.config.package_file {
      Some(path) => entries.push((file_relative(project_root, path), path))
      None => ()
    }
    for file in pkg.files {
      entries.push((file_relative(project_root, file), file))
    }
  }
  dedupe_sorted_sources(entries)
}

///|
fn dependency_source_entries(
  project_root : String,
  dependency : LocalDependency,
) -> Array[(String, String)] {
  let entries : Array[(String, String)] = []
  entries.push((
    file_relative(project_root, dependency.manifest_path),
    dependency.manifest_path,
  ))
  let recursive : Array[String] = []
  let pending = [dependency.source_root]
  while pending.length() > 0 {
    let directory = pending[0]
    let _ = pending.remove(0)
    let children = try @fs.read_dir(directory).to_owned() catch { @fs.IOError(_) => [] }
    children.mut_view().stable_sort_by(@pub.lexical_compare_text)
    for name in children {
      let full = @pub.path_join(directory, name)
      let is_dir = try @fs.is_dir(full) catch { _ => false }
      if is_dir {
        pending.push(full)
      } else if @driver.is_source_file(name) || name == "sun.pkg" || name == "moon.pkg" {
        recursive.push(full)
      }
    }
  }
  recursive.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for file in recursive {
    entries.push((file_relative(project_root, file), file))
  }
  dedupe_sorted_sources(entries)
}

///|
fn sources_json(entries : Array[(String, String)]) -> Result[String, @pub.Diagnostic] {
  let builder = StringBuilder()
  builder.write_string("{")
  for index, entry in entries {
    if index > 0 {
      builder.write_string(",")
    }
    let bytes = try @fs.read_file_to_bytes(entry.1) catch {
      @fs.IOError(_) => return Err(lock_error("无法读取锁文件来源「" + entry.1 + "」。"))
    }
    builder.write_string(json_string(entry.0) + ":")
    builder.write_string(json_string("sha256:" + @driver.sha256_bytes(bytes)))
  }
  builder.write_string("}")
  Ok(builder.to_string())
}

///|
fn sorted_unique(names : Array[String]) -> Array[String] {
  let result = names.copy()
  result.mut_view().stable_sort_by(@pub.lexical_compare_text)
  let deduped : Array[String] = []
  for name in result {
    if deduped.length() == 0 || deduped[deduped.length() - 1] != name {
      deduped.push(name)
    }
  }
  deduped
}

///|
fn module_required_packages(module : ModuleProject) -> Array[String] {
  let names : Array[String] = []
  for pkg in module.packages {
    if !pkg.external {
      names.push(pkg.package_name)
    }
  }
  sorted_unique(names)
}

///|
fn dependency_json(
  project_root : String,
  dependency : LocalDependency,
) -> Result[String, @pub.Diagnostic] {
  let sources = match sources_json(dependency_source_entries(project_root, dependency)) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  Ok(
    "{" +
    "\"name\":" + json_string(dependency.declared_name) +
    ",\"kind\":" + json_string(dependency.kind) +
    ",\"path\":" + json_string(dependency.directory) +
    ",\"moduleVersion\":" + json_string(dependency.module_version) +
    ",\"features\":[]" +
    ",\"requiredPackages\":[]" +
    ",\"sources\":" + sources +
    "}",
  )
}

///|
/// 依赖图不可解析时供锁写出使用的空图（保留清单声明信息）。
fn empty_dependency_graph_for_lock() -> DependencyGraph {
  { root_modules: [], nodes: [], cycles: [] }
}

///|
fn module_json(
  project : SunProject,
  module : ModuleProject,
) -> Result[String, @pub.Diagnostic] {
  let project_root = project.root
  let sources = match sources_json(module_source_entries(project_root, module)) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let dependencies : Array[LocalDependency] = []
  for dep in module.dependencies {
    dependencies.push(dep)
  }
  dependencies.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.declared_name, right.declared_name)
  })
  let dep_builder = StringBuilder()
  dep_builder.write_string("[")
  for index, dep in dependencies {
    if index > 0 {
      dep_builder.write_string(",")
    }
    let item = match dependency_json(project_root, dep) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    dep_builder.write_string(item)
  }
  // SunLot 本地依赖之后追加 moon.mod 声明的注册表依赖，附带本地解析状态与校验和。
  let graph = match build_dependency_graph(project) {
    Ok(value) => value
    Err(_) => empty_dependency_graph_for_lock()
  }
  for index, dep in module.moon_dependencies {
    if dependencies.length() > 0 || index > 0 {
      dep_builder.write_string(",")
    }
    let mut resolved_version = dep.version
    let mut checksum = ""
    let mut source = "注册表"
    let mut status = "缺失"
    let mut directory = ""
    let mut installed = false
    for node in graph.nodes {
      if node.kind == "注册表依赖" && node.module_name == dep.module_name {
        resolved_version = node.version
        checksum = node.checksum
        source = node.source
        status = node.status
        directory = node.directory
        installed = node.installed
        break
      }
    }
    let dir_json = if directory.length() == 0 {
      "\"\""
    } else {
      json_string(file_relative(project_root, directory))
    }
    dep_builder.write_string(
      "{\"name\":" + json_string(dep.module_name) +
      ",\"kind\":" + json_string("注册表依赖") +
      ",\"path\":" + dir_json +
      ",\"source\":" + json_string(source) +
      ",\"moduleVersion\":" + json_string(dep.version) +
      ",\"resolvedVersion\":" + json_string(resolved_version) +
      ",\"checksum\":" + json_string(checksum) +
      ",\"installed\":" + json_bool(installed) +
      ",\"status\":" + json_string(status) +
      ",\"features\":[],\"requiredPackages\":[],\"sources\":{}}",
    )
  }
  dep_builder.write_string("]")
  let required = module_required_packages(module)
  let required_builder = StringBuilder()
  required_builder.write_string("[")
  for index, name in required {
    if index > 0 {
      required_builder.write_string(",")
    }
    required_builder.write_string(json_string(name))
  }
  required_builder.write_string("]")
  Ok(
    "{" +
    "\"name\":" + json_string(module.manifest.name) +
    ",\"version\":" + json_string(module.manifest.version) +
    ",\"kind\":" + json_string("本地模块") +
    ",\"path\":" + json_string(file_relative(project_root, module.root)) +
    ",\"requiredPackages\":" + required_builder.to_string() +
    ",\"dependencies\":" + dep_builder.to_string() +
    ",\"sources\":" + sources +
    "}",
  )
}

///|
/// 生成确定性锁文件文本。
pub fn build_lock_text(project : SunProject) -> Result[String, @pub.Diagnostic] {
  let modules : Array[ModuleProject] = []
  for module in project.modules {
    modules.push(module)
  }
  modules.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.manifest.name, right.manifest.name)
  })
  let builder = StringBuilder()
  builder.write_string("{\"schemaVersion\":\"1\",")
  builder.write_string("\"generatedBy\":" + json_string("sun " + @pub.COMPILER_VERSION) + ",")
  builder.write_string("\"modules\":[")
  for index, module in modules {
    if index > 0 {
      builder.write_string(",")
    }
    let text = match module_json(project, module) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    builder.write_string(text)
  }
  builder.write_string("],")
  let modules_text = builder.to_string()
  let digest = @driver.sha256_text(modules_text)
  let builder2 = StringBuilder()
  builder2.write_string(modules_text)
  builder2.write_string("\"digest\":" + json_string("sha256:" + digest))
  builder2.write_string("}\n")
  Ok(builder2.to_string())
}

///|
/// 写出锁文件；返回写入文本。
pub fn write_lock_file(project : SunProject) -> Result[String, @pub.Diagnostic] {
  let text = match build_lock_text(project) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match write_text_file_atomic(project.lock_path, text) {
    Ok(_) => Ok(text)
    Err(diag) => Err(diag)
  }
}

///|
/// 校验现有锁文件与当前工程状态是否一致。
pub fn verify_lock_file(project : SunProject) -> Result[Unit, @pub.Diagnostic] {
  if !@fs.path_exists(project.lock_path) {
    return Err(lock_error("缺少锁文件「" + project.lock_path + "」；请先运行 sun lock。"))
  }
  let existing = match @driver.read_text_file(project.lock_path, @driver.SF_READ_CONFIG, "锁文件") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let expected = match build_lock_text(project) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  if existing != expected {
    return Err(lock_mismatch_diagnostic(project, existing, expected))
  }
  Ok(())
}

///|
/// 比较锁文件与当前解析结果，给出最具体的不一致原因。
fn lock_mismatch_diagnostic(
  project : SunProject,
  existing : String,
  expected : String,
) -> @pub.Diagnostic {
  let parsed_existing : @json.Json? = try {
    Some(@json.parse(existing))
  } catch {
    _ => None
  }
  match parsed_existing {
    None =>
      return lock_error(
        "锁文件「" + project.lock_path + "」不是合法 JSON；请运行 `sun lock` 重新生成。",
      )
    Some(value) => ()
  }
  let existing_obj = match parsed_existing {
    Some(@json.Json::Object(fields)) => fields
    _ => return lock_error("锁文件应为 JSON 对象；请运行 `sun lock` 重新生成。")
  }
  let existing_modules = match existing_obj.get("modules") {
    Some(@json.Json::Array(items)) => items
    _ => return lock_error("锁文件缺少 modules 数组；请运行 `sun lock` 重新生成。")
  }
  // 用重新解析的期望 JSON 对比模块清单与依赖声明。
  let expected_json = try {
    @json.parse(expected)
  } catch {
    _ => return lock_error("锁文件与当前模块、依赖或源文件摘要不一致。")
  }
  let expected_modules = match expected_json {
    @json.Json::Object(fields) =>
      match fields.get("modules") {
        Some(@json.Json::Array(items)) => items
        _ => []
      }
    _ => []
  }
  let module_count = existing_modules.length()
  let existing_names : Array[String] = []
  for item in existing_modules {
    match item {
      @json.Json::Object(fields) =>
        match fields.get("name") {
          Some(@json.Json::String(name)) => existing_names.push(name)
          _ => ()
        }
      _ => ()
    }
  }
  let expected_names : Array[String] = []
  for item in expected_modules {
    match item {
      @json.Json::Object(fields) =>
        match fields.get("name") {
          Some(@json.Json::String(name)) => expected_names.push(name)
          _ => ()
        }
      _ => ()
    }
  }
  existing_names.mut_view().stable_sort_by(@pub.lexical_compare_text)
  expected_names.mut_view().stable_sort_by(@pub.lexical_compare_text)
  if module_count != expected_modules.length() ||
    existing_names != expected_names {
    return lock_error(
      "锁文件与当前模块清单不一致：锁文件模块为 [" +
      join_lock_names(existing_names) + "]，当前模块为 [" +
      join_lock_names(expected_names) + "]；请运行 `sun lock` 更新。",
    )
  }
  // 对比每个模块的版本与依赖声明，定位清单变化。
  let mut manifest_changed = false
  for index in 0..<existing_modules.length() {
    let existing_item = existing_modules[index]
    let (existing_version, existing_deps) = lock_module_signature(existing_item)
    if index >= expected_modules.length() {
      manifest_changed = true
      break
    }
    let (expected_version, expected_deps) = lock_module_signature(expected_modules[index])
    if existing_version != expected_version || existing_deps != expected_deps {
      manifest_changed = true
      break
    }
  }
  if manifest_changed {
    return lock_error(
      "锁文件与当前模块清单、版本或依赖声明不一致；请运行 `sun lock` 更新。",
    )
  }
  lock_error(
    "锁文件与当前源文件摘要不一致：源文件内容在锁生成后发生变化；请运行 `sun lock` 更新。",
  )
}

///|
/// 以中文顿号拼接模块名列表。
fn join_lock_names(names : Array[String]) -> String {
  let builder = StringBuilder()
  for index, name in names {
    if index > 0 {
      builder.write_string("、")
    }
    builder.write_string(name)
  }
  builder.to_string()
}

///|
/// 提取锁模块的版本与依赖声明签名。
fn lock_module_signature(item : @json.Json) -> (String, Array[String]) {
  let fields = match item {
    @json.Json::Object(fields) => fields
    _ => return ("", [])
  }
  let version = match fields.get("version") {
    Some(@json.Json::String(value)) => value
    _ => ""
  }
  let deps : Array[String] = []
  match fields.get("dependencies") {
    Some(@json.Json::Array(items)) =>
      for dep in items {
        match dep {
          @json.Json::Object(dep_fields) => {
            let name = match dep_fields.get("name") {
              Some(@json.Json::String(value)) => value
              _ => ""
            }
            let dep_version = match dep_fields.get("moduleVersion") {
              Some(@json.Json::String(value)) => value
              _ => ""
            }
            deps.push(name + "@" + dep_version)
          }
          _ => ()
        }
      }
    _ => ()
  }
  deps.mut_view().stable_sort_by(@pub.lexical_compare_text)
  (version, deps)
}

///|
/// 执行锁文件生成或校验。
pub fn lock_project(project : SunProject, locked : Bool) -> Result[String, @pub.Diagnostic] {
  if locked {
    match verify_lock_file(project) {
      Ok(_) => Ok(project.lock_path)
      Err(diag) => Err(diag)
    }
  } else {
    match write_lock_file(project) {
      Ok(_) => Ok(project.lock_path)
      Err(diag) => Err(diag)
    }
  }
}

///|
fn package_display_type(pkg : PackageSpec) -> String {
  match pkg.config.package_type {
    Some(PackageType::Executable) => "可执行"
    Some(PackageType::Library) => "库"
    Some(PackageType::ForeignLibrary) => "外部库"
    None => "库"
  }
}

///|
fn package_import_paths(pkg : PackageSpec) -> Array[String] {
  let names : Array[String] = []
  for item in pkg.config.imports {
    names.push(item.path)
  }
  sorted_unique(names)
}

///|
/// 生成依赖图 JSON。
pub fn build_tree_json(project : SunProject) -> String {
  let modules : Array[ModuleProject] = []
  for module in project.modules {
    modules.push(module)
  }
  modules.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.manifest.name, right.manifest.name)
  })
  let builder = StringBuilder()
  builder.write_string("{\"schemaVersion\":\"1\",\"root\":\".\",\"modules\":[")
  for index, module in modules {
    if index > 0 {
      builder.write_string(",")
    }
    let dep_names : Array[String] = []
    for dep in module.dependencies {
      dep_names.push(dep.declared_name)
    }
    for dep in module.moon_dependencies {
      dep_names.push(dep.module_name)
    }
    let sorted_deps = sorted_unique(dep_names)
    builder.write_string("{\"name\":" + json_string(module.manifest.name))
    builder.write_string(",\"version\":" + json_string(module.manifest.version))
    builder.write_string(",\"kind\":" + json_string("本地模块"))
    builder.write_string(",\"path\":" + json_string(file_relative(project.root, module.root)))
    builder.write_string(",\"dependencies\":[")
    for dep_index, name in sorted_deps {
      if dep_index > 0 { builder.write_string(",") }
      builder.write_string(json_string(name))
    }
    builder.write_string("],\"packages\":[")
    let packages : Array[PackageSpec] = []
    for pkg in module.packages {
      if !pkg.external {
        packages.push(pkg)
      }
    }
    packages.mut_view().stable_sort_by(fn(left, right) {
      @pub.lexical_compare_text(left.package_name, right.package_name)
    })
    for pkg_index, pkg in packages {
      if pkg_index > 0 { builder.write_string(",") }
      let imports = package_import_paths(pkg)
      builder.write_string("{\"path\":" + json_string(pkg.package_name))
      builder.write_string(",\"type\":" + json_string(package_display_type(pkg)))
      builder.write_string(",\"dependencies\":[")
      for import_index, name in imports {
        if import_index > 0 { builder.write_string(",") }
        builder.write_string(json_string(name))
      }
      builder.write_string("]}")
    }
    builder.write_string("]}")
  }
  builder.write_string("],\"edges\":[")
  let edges : Array[(String, String, String)] = []
  for module in modules {
    for dep in module.dependencies {
      edges.push((module.manifest.name, dep.declared_name, "模块依赖"))
    }
    for dep in module.moon_dependencies {
      edges.push((module.manifest.name, dep.module_name, "注册表依赖"))
    }
    for pkg in module.packages {
      if pkg.external { continue }
      for item in pkg.config.imports {
        edges.push((pkg.package_name, item.path, "包依赖"))
      }
    }
  }
  edges.mut_view().stable_sort_by(fn(left, right) {
    let first = @pub.lexical_compare_text(left.0, right.0)
    if first != 0 {
      first
    } else {
      let second = @pub.lexical_compare_text(left.1, right.1)
      if second != 0 { second } else { @pub.lexical_compare_text(left.2, right.2) }
    }
  })
  for index, edge in edges {
    if index > 0 { builder.write_string(",") }
    builder.write_string("{\"from\":" + json_string(edge.0))
    builder.write_string(",\"to\":" + json_string(edge.1))
    builder.write_string(",\"kind\":" + json_string(edge.2) + "}")
  }
  builder.write_string("]")
  // 解析后的依赖图：含传递依赖、版本、来源、安装状态、冲突与循环。
  let graph = match build_dependency_graph(project) {
    Ok(value) => Some(value)
    Err(_) => None
  }
  builder.write_string(",\"resolved\":")
  match graph {
    Some(value) => {
      builder.write_string("{\"rootModules\":[")
      for index, name in value.root_modules {
        if index > 0 { builder.write_string(",") }
        builder.write_string(json_string(name))
      }
      builder.write_string("],\"modules\":[")
      for index, node in value.nodes {
        if index > 0 { builder.write_string(",") }
        builder.write_string("{\"name\":" + json_string(node.module_name))
        builder.write_string(",\"version\":" + json_string(node.version))
        builder.write_string(",\"kind\":" + json_string(node.kind))
        builder.write_string(",\"source\":" + json_string(node.source))
        builder.write_string(",\"path\":" + json_string(file_relative(project.root, node.directory)))
        builder.write_string(",\"checksum\":" + json_string(node.checksum))
        builder.write_string(",\"direct\":" + json_bool(node.direct))
        builder.write_string(",\"installed\":" + json_bool(node.installed))
        builder.write_string(",\"status\":" + json_string(node.status))
        builder.write_string(",\"requirements\":[")
        for req_index, version in node.requirement_versions {
          if req_index > 0 { builder.write_string(",") }
          builder.write_string(json_string(version))
        }
        builder.write_string("],\"requiredBy\":[")
        for req_index, name in node.required_by {
          if req_index > 0 { builder.write_string(",") }
          builder.write_string(json_string(name))
        }
        builder.write_string("],\"dependencies\":[")
        for dep_index, name in node.dependencies {
          if dep_index > 0 { builder.write_string(",") }
          builder.write_string(json_string(name))
        }
        builder.write_string("],\"notes\":[")
        for note_index, note in node.notes {
          if note_index > 0 { builder.write_string(",") }
          builder.write_string(json_string(note))
        }
        builder.write_string("]}")
      }
      builder.write_string("],\"cycles\":[")
      for index, cycle in value.cycles {
        if index > 0 { builder.write_string(",") }
        builder.write_string("[")
        for cycle_index, name in cycle {
          if cycle_index > 0 { builder.write_string(",") }
          builder.write_string(json_string(name))
        }
        builder.write_string("]")
      }
      builder.write_string("]}")
    }
    None => builder.write_string("null")
  }
  builder.write_string("}")
  builder.to_string()
}

///|
fn profile_definition_json(definition : ProfileDefinition) -> String {
  "{" +
  "\"name\":" + json_string(definition.name) +
  ",\"inherit\":" + (match definition.inherit {
    Some(value) => json_string(value)
    None => "null"
  }) +
  ",\"optimization\":" + (match definition.opt_level {
    Some(value) => value.to_string()
    None => "null"
  }) +
  ",\"debugInfo\":" + (match definition.debug_info {
    Some(value) => json_bool(value)
    None => "null"
  }) +
  ",\"backend\":" + (match definition.backend {
    Some(value) => json_string(value)
    None => "null"
  }) +
  ",\"target\":" + (match definition.target {
    Some(value) => json_string(value)
    None => "null"
  }) +
  "}"
}

///|
fn metadata_packages_json(module : ModuleProject) -> String {
  let packages : Array[PackageSpec] = []
  for pkg in module.packages {
    if !pkg.external {
      packages.push(pkg)
    }
  }
  packages.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.package_name, right.package_name)
  })
  let builder = StringBuilder()
  builder.write_string("[")
  for index, pkg in packages {
    if index > 0 { builder.write_string(",") }
    builder.write_string("{\"path\":" + json_string(pkg.package_name))
    builder.write_string(",\"type\":" + json_string(package_display_type(pkg)))
    builder.write_string(",\"imports\":{")
    let imports = pkg.config.imports.copy()
    imports.mut_view().stable_sort_by(fn(left, right) {
      @pub.lexical_compare_text(left.path, right.path)
    })
    for import_index, item in imports {
      if import_index > 0 { builder.write_string(",") }
      builder.write_string(json_string(item.path) + ":" + json_string(item.package_alias))
    }
    builder.write_string("},\"dependencies\":[")
    let paths = package_import_paths(pkg)
    for path_index, name in paths {
      if path_index > 0 { builder.write_string(",") }
      builder.write_string(json_string(name))
    }
    builder.write_string("]}")
  }
  builder.write_string("]")
  builder.to_string()
}

///|
fn metadata_dependencies_json(
  project_root : String,
  module : ModuleProject,
) -> Result[String, @pub.Diagnostic] {
  let dependencies : Array[LocalDependency] = []
  for dep in module.dependencies {
    dependencies.push(dep)
  }
  dependencies.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.declared_name, right.declared_name)
  })
  let builder = StringBuilder()
  builder.write_string("[")
  for index, dep in dependencies {
    if index > 0 { builder.write_string(",") }
    let sources = match sources_json(dependency_source_entries(project_root, dep)) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    let features = StringBuilder()
    features.write_string("[")
    for feature_index, feature in dep.features {
      if feature_index > 0 { features.write_string(",") }
      features.write_string(json_string(feature))
    }
    features.write_string("]")
    builder.write_string("{\"name\":" + json_string(dep.declared_name))
    builder.write_string(",\"kind\":" + json_string(dep.kind))
    builder.write_string(",\"path\":" + json_string(dep.directory))
    builder.write_string(",\"moduleVersion\":" + json_string(dep.module_version))
    builder.write_string(",\"features\":" + features.to_string())
    builder.write_string(",\"sources\":" + sources)
    builder.write_string(",\"requiredPackages\":[]}")
  }
  builder.write_string("]")
  Ok(builder.to_string())
}

///|
fn metadata_graph_json(module : ModuleProject) -> String {
  let edges : Array[(String, String, String)] = []
  for pkg in module.packages {
    if pkg.external { continue }
    for item in pkg.config.imports {
      edges.push((pkg.package_name, item.path, "包依赖"))
    }
  }
  edges.mut_view().stable_sort_by(fn(left, right) {
    let first = @pub.lexical_compare_text(left.0, right.0)
    if first != 0 {
      first
    } else {
      let second = @pub.lexical_compare_text(left.1, right.1)
      if second != 0 { second } else { @pub.lexical_compare_text(left.2, right.2) }
    }
  })
  let builder = StringBuilder()
  builder.write_string("[")
  for index, edge in edges {
    if index > 0 { builder.write_string(",") }
    builder.write_string("{\"from\":" + json_string(edge.0))
    builder.write_string(",\"to\":" + json_string(edge.1))
    builder.write_string(",\"kind\":" + json_string(edge.2) + "}")
  }
  builder.write_string("]")
  builder.to_string()
}

///|
/// 生成工程元数据 JSON。
pub fn build_metadata_json(
  project : SunProject,
  module : ModuleProject,
  options : @driver.Options,
  profile : ResolvedProfile,
) -> Result[String, @pub.Diagnostic] {
  let dependencies = match metadata_dependencies_json(project.root, module) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let lock_status = if !@fs.path_exists(project.lock_path) {
    "missing"
  } else {
    match build_lock_text(project) {
      Ok(expected) =>
        match @driver.read_text_file(project.lock_path, @driver.SF_READ_CONFIG, "锁文件") {
          Ok(existing) => if existing == expected { "locked" } else { "stale" }
          Err(_) => "stale"
        }
      Err(_) => "stale"
    }
  }
  let definitions : Array[ProfileDefinition] = []
  for definition in profile.definitions {
    definitions.push(definition)
  }
  definitions.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.name, right.name)
  })
  let builder = StringBuilder()
  builder.write_string("{\"schemaVersion\":\"1\",")
  builder.write_string("\"module\":{")
  builder.write_string("\"name\":" + json_string(module.manifest.name))
  builder.write_string(",\"version\":" + json_string(module.manifest.version))
  builder.write_string(",\"license\":" + json_string(module.manifest.license))
  builder.write_string(",\"description\":" + json_string(module.manifest.description))
  builder.write_string("},")
  builder.write_string("\"workspace\":")
  match project.workspace {
    Some(workspace) => {
      builder.write_string("{\"members\":[")
      for index, member in workspace.members {
        if index > 0 { builder.write_string(",") }
        builder.write_string(json_string(member))
      }
      builder.write_string("],\"sharedDependencies\":[")
      for index, dep in workspace.dependencies {
        if index > 0 { builder.write_string(",") }
        builder.write_string(json_string(dep.name))
      }
      builder.write_string("],\"sharedProfiles\":[")
      for index, definition in workspace.profiles {
        if index > 0 { builder.write_string(",") }
        builder.write_string(json_string(definition.name))
      }
      builder.write_string("]}")
    }
    None => builder.write_string("null")
  }
  builder.write_string(",\"dependencies\":" + dependencies)
  builder.write_string(",\"packages\":" + metadata_packages_json(module))
  builder.write_string(",\"packageGraph\":" + metadata_graph_json(module))
  builder.write_string(",\"profiles\":{\"selected\":" + json_string(profile.name))
  builder.write_string(",\"definitions\":[")
  for index, definition in definitions {
    if index > 0 { builder.write_string(",") }
    builder.write_string(profile_definition_json(definition))
  }
  builder.write_string("],\"active\":{")
  builder.write_string("\"优化\":" + profile.opt_level.to_string())
  builder.write_string(",\"调试信息\":" + json_bool(profile.debug_info))
  builder.write_string(",\"后端\":" + json_string(profile.backend))
  builder.write_string(",\"目标\":" + json_string(@pub.target_text(profile.target)))
  builder.write_string("}}")
  builder.write_string(",\"target\":" + json_string(@pub.target_text(profile.target)))
  builder.write_string(",\"backend\":{\"id\":" + json_string(profile.backend))
  builder.write_string(",\"version\":" + json_string(@pub.COMPILER_VERSION))
  builder.write_string(",\"capabilities\":[\"原生\"]}")
  builder.write_string(",\"lock\":{\"path\":" + json_string(file_relative(project.root, project.lock_path)))
  builder.write_string(",\"status\":" + json_string(lock_status))
  builder.write_string(",\"schemaVersion\":\"1\"}}")
  Ok(builder.to_string())
}
