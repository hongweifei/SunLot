///|
/// 包管理：MoonBit 注册表依赖的增删、同步、依赖树与一致性校验。
///
/// 设计边界（唯一解析路径）：
/// 1. `moon.mod` 的 `import` 区块是唯一注册表依赖声明，写入保留原有注释、字段顺序与空行。
/// 2. 依赖元数据优先读取 `MOON_HOME/config.json` 指定的 HTTP 注册表接口并按官方缓存布局保存，
///    归档下载到 `MOON_HOME/registry/cache/<所有者>/<模块>/<版本>.zip` 后以 SHA-256 校验，
///    再原子解压到项目 `.mooncakes/<所有者>/<模块>`；失败不留半成品。
/// 3. 离线、冻结模式只读本地元数据与缓存，缺失、校验和不符或无法验证一律失败；
///    在线失败不会回退到陈旧缓存。

///|
/// 一次清单编辑后的依赖变更描述。
pub(all) struct ManifestEdit {
  file : String
  text : String
  dependency : String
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

///|
/// 已解析的注册表依赖节点。
pub(all) struct PlannedRegistryDependency {
  module_name : String
  version : String
  checksum : String
  dependencies : Array[(String, String)]
}

///|
/// 判断目录是否存在且为目录。
fn planned_directory_exists(path : String) -> Bool {
  @fs.path_exists(path) && (try @fs.is_dir(path) catch { _ => false })
}

///|
/// 读取已安装模块目录的版本；不存在或缺少清单时返回 None。
fn installed_module_version(directory : String) -> String? {
  let moon_manifest = @pub.path_join(directory, "moon.mod")
  if @fs.path_exists(moon_manifest) {
    match load_moon_module_manifest(moon_manifest) {
      Ok(manifest) =>
        if manifest.version.length() > 0 {
          Some(manifest.version)
        } else {
          Some("0.0.0")
        }
      Err(_) => None
    }
  } else {
    let sun_manifest = @pub.path_join(directory, "sun.mod")
    if @fs.path_exists(sun_manifest) {
      match load_module_manifest(sun_manifest) {
        Ok(manifest) => Some(manifest.version)
        Err(_) => None
      }
    } else {
      None
    }
  }
}

///|
/// 登记一条版本要求，返回是否新增。
fn add_plan_requirement(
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
/// 解析注册表依赖图并获取每个节点的元数据（遵循 MVS、检测循环与冲突）。
/// 在线模式下访问注册表元数据接口；离线/冻结模式只读本地缓存与索引。
pub fn resolve_registry_plan(
  initial_dependencies : Array[(String, String)],
  offline : Bool,
  force_refresh : Bool,
) -> Result[Array[PlannedRegistryDependency], @pub.Diagnostic] {
  if offline && force_refresh {
    return Err(@driver.config_error("离线或冻结模式禁止刷新注册表元数据。"))
  }
  let requirements : Map[String, Array[(String, String)]] = Map([])
  for dep in initial_dependencies {
    ignore(add_plan_requirement(requirements, dep.0, dep.1, "<模块清单>"))
  }
  let planned : Map[String, PlannedRegistryDependency] = Map([])
  let mut iteration = 0
  while iteration < 64 {
    iteration = iteration + 1
    let names : Array[String] = []
    for name in requirements.keys() {
      names.push(name)
    }
    names.mut_view().stable_sort_by(@pub.lexical_compare_text)
    let mut changed = false
    for name in names {
      let reqs = match requirements.get(name) {
        Some(value) => value
        None => []
      }
      let versions : Array[String] = []
      let required_by : Array[String] = []
      for req in reqs {
        versions.push(req.0)
        required_by.push(req.1)
      }
      let unique = graph_sorted_unique(versions)
      let picked = graph_pick_version(unique)
      match picked.1 {
        Some(message) =>
          return Err(
            @driver.manifest_diagnostic(
              "<依赖图>", 1, 1, @driver.SJ_DEPENDENCY,
              "模块「" + name + "」" + message +
              "；要求来源：" + graph_join(graph_sorted_unique(required_by), "、"),
            ),
          )
        None => ()
      }
      let selected = picked.0
      let metadata_result = if force_refresh {
        refresh_registry_release(name, selected)
      } else {
        fetch_registry_release(name, selected, offline)
      }
      let release = match metadata_result {
        Ok(value) => value
        Err(diag) => return Err(diag)
      }
      let deps : Array[String] = []
      let release_deps : Array[(String, String)] = []
      for dep in release.dependencies {
        release_deps.push(dep)
        deps.push(dep.0)
        if add_plan_requirement(requirements, dep.0, dep.1, name) {
          changed = true
        }
      }
      let next : PlannedRegistryDependency = {
        module_name: name,
        version: selected,
        checksum: release.checksum,
        dependencies: release_deps,
      }
      let previous = match planned.get(name) {
        Some(item) => Some((item.version, item.dependencies))
        None => None
      }
      if previous != Some((next.version, next.dependencies)) {
        changed = true
      }
      planned[name] = next
    }
    if !changed {
      break
    }
  }
  let names : Array[String] = []
  for name in planned.keys() {
    names.push(name)
  }
  names.mut_view().stable_sort_by(@pub.lexical_compare_text)
  // 循环检测：注册表模块之间的直接或间接循环一律拒绝。
  let edges : Map[String, Array[String]] = Map([])
  for name in names {
    let item = match planned.get(name) {
      Some(value) => value
      None => continue
    }
    let targets : Array[String] = []
    for dep in item.dependencies {
      targets.push(dep.0)
    }
    edges[name] = graph_sorted_unique(targets)
  }
  let cycles = collect_dependency_cycles(edges, names)
  if cycles.length() > 0 {
    let cycle_texts : Array[String] = []
    for cycle in cycles {
      cycle_texts.push(graph_join(cycle, " → "))
    }
    return Err(
      @driver.manifest_diagnostic(
        "<依赖图>", 1, 1, @driver.SJ_DEPENDENCY,
        "注册表依赖存在循环：" + graph_join(cycle_texts, "；") + "。",
      ),
    )
  }
  let result : Array[PlannedRegistryDependency] = []
  for name in names {
    match planned.get(name) {
      Some(value) => result.push(value)
      None => ()
    }
  }
  Ok(result)
}

///|
/// 确保 `.mooncakes/.moon-lock` 目录建议锁占位文件存在。
fn ensure_moon_lock_placeholder(project_root : String) -> Result[Unit, @pub.Diagnostic] {
  let directory = @pub.path_join(project_root, ".mooncakes")
  let marker = @pub.path_join(directory, ".moon-lock")
  if @fs.path_exists(marker) {
    return Ok(())
  }
  @driver.write_text_file(marker, "")
}

///|
/// 按依赖计划校验缓存归档并安装到 `.mooncakes`。
/// 所有归档先校验再安装；安装失败时回滚本次新建的模块目录。
pub fn install_registry_plan(
  project_root : String,
  plan : Array[PlannedRegistryDependency],
  offline : Bool,
) -> Result[Array[String], @pub.Diagnostic] {
  let archives : Array[String] = []
  for item in plan {
    let archive = match ensure_registry_archive(
      item.module_name, item.version, item.checksum, offline,
    ) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    archives.push(archive)
  }
  let newly_created : Array[String] = []
  for index, item in plan {
    let target = registry_install_directory(project_root, item.module_name)
    let existed = planned_directory_exists(target)
    let installed_version = installed_module_version(target)
    if installed_version == Some(item.version) {
      continue
    }
    let archive = archives[index]
    match install_registry_module(
      project_root, item.module_name, item.version, archive,
    ) {
      Ok(_) => {
        if !existed {
          newly_created.push(item.module_name)
        }
      }
      Err(diag) => {
        for name in newly_created.rev() {
          let _ = remove_installed_module(project_root, name)
        }
        return Err(diag)
      }
    }
  }
  match ensure_moon_lock_placeholder(project_root) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  let names : Array[String] = []
  for item in plan {
    names.push(item.module_name)
  }
  Ok(graph_sorted_unique(names))
}

///|
/// 收集工程内所有 `moon.mod` 声明的初始注册表依赖。
pub fn project_moon_dependencies(project : SunProject) -> Array[(String, String)] {
  let deps : Array[(String, String)] = []
  for module in project.modules {
    for dependency in module.moon_dependencies {
      deps.push((dependency.module_name, dependency.version))
    }
  }
  deps
}

///|
/// 校验工程在冻结/离线模式下的依赖状态：每个注册表依赖必须已安装且版本一致，
/// 缓存归档必须存在且校验和可由本地元数据验证。
pub fn verify_frozen_dependencies(
  project : SunProject,
) -> Result[Unit, @pub.Diagnostic] {
  let graph = match build_dependency_graph(project) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  if graph.cycles.length() > 0 {
    let cycle_texts : Array[String] = []
    for cycle in graph.cycles {
      cycle_texts.push(graph_join(cycle, " → "))
    }
    return Err(
      @driver.manifest_diagnostic(
        "<依赖图>", 1, 1, @driver.SJ_DEPENDENCY,
        "依赖关系存在循环：" + graph_join(cycle_texts, "；") + "。",
      ),
    )
  }
  for node in graph.nodes {
    if node.kind != "注册表依赖" {
      continue
    }
    if !node.installed {
      return Err(
        @driver.manifest_diagnostic(
          "<依赖>", 1, 1, @driver.SJ_DEPENDENCY,
          "冻结模式下注册表依赖「" + node.module_name + "@" + node.version +
          "」未安装或版本不一致；" + graph_join(node.notes, "；") +
          "。请运行 `sun fetch` 同步依赖。",
        ),
      )
    }
    if node.checksum.length() == 0 {
      return Err(
        @driver.manifest_diagnostic(
          "<依赖>", 1, 1, @driver.SJ_DEPENDENCY,
          "冻结模式下无法验证注册表依赖「" + node.module_name + "@" +
          node.version + "」的缓存归档：缺少本地元数据校验和；" +
          graph_join(node.notes, "；") + "。",
        ),
      )
    }
    match check_registry_archive_with_checksum(
      node.module_name, node.version, node.checksum,
    ) {
      Ok(ArchiveCheck::Verified(_)) => ()
      Ok(ArchiveCheck::Missing) =>
        return Err(
          @driver.manifest_diagnostic(
            "<依赖>", 1, 1, @driver.SJ_DEPENDENCY,
            "冻结模式下缓存归档缺失：模块「" + node.module_name + "@" +
            node.version + "」；请先在线运行 `sun fetch`。",
          ),
        )
      Ok(ArchiveCheck::Mismatch(expected, actual)) =>
        return Err(
          archive_mismatch_diagnostic(
            node.module_name, node.version, expected, actual,
          ),
        )
      Ok(ArchiveCheck::Unverifiable) =>
        return Err(
          @driver.manifest_diagnostic(
            "<依赖>", 1, 1, @driver.SJ_DEPENDENCY,
            "冻结模式下缓存归档「" + node.module_name + "@" + node.version +
            "」缺少可用校验和，无法验证。",
          ),
        )
      Err(diag) => return Err(diag)
    }
  }
  Ok(())
}

///|
/// 原子写出文本文件：先写入同目录暂存文件，再原子替换目标，失败清理暂存文件。
pub fn write_text_file_atomic(
  path : String,
  content : String,
) -> Result[Unit, @pub.Diagnostic] {
  let parent = @pub.path_parent(path)
  let staging = if parent.length() > 0 {
    @pub.path_join(parent, @pub.path_last_segment(path) + ".tmp-" + @random.uint64().to_string())
  } else {
    path + ".tmp-" + @random.uint64().to_string()
  }
  match @driver.write_text_file(staging, content) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  match rename_file_replace(staging, path) {
    Err(diag) => {
      let _ = @fs.remove_file(staging) catch { @fs.IOError(_) => () }
      Err(diag)
    }
    Ok(_) => Ok(())
  }
}
