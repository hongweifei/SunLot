///|
/// 工程管理子命令：锁文件、依赖图、元数据与依赖增删。

///|
pub fn handle_lock(options : @driver.Options) -> CommandOutcome {
  let project = match @proj.load_sun_project(match options.path {
    Some(value) => value
    None => "."
  }) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  if options.frozen || options.offline {
    match @proj.verify_frozen_dependencies(project) {
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
      Ok(_) => ()
    }
  }
  let explicit_verify = options.locked || options.frozen || options.offline
  match @proj.lock_project(project, explicit_verify) {
    Ok(path) => success_outcome(path + "\n")
    Err(diag) => finalize_outcome(failure_outcome(diag), Map([]))
  }
}

///|
pub fn handle_tree(options : @driver.Options) -> CommandOutcome {
  let project = match @proj.load_sun_project(match options.path {
    Some(value) => value
    None => "."
  }) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  if options.frozen {
    match @proj.verify_frozen_dependencies(project) {
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
      Ok(_) => ()
    }
  }
  let graph = match @proj.build_dependency_graph(project) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  if options.json_output {
    success_outcome(@proj.build_tree_json(project) + "\n")
  } else {
    let builder = StringBuilder()
    for module in project.modules {
      builder.write_string(
        module.manifest.name + " " + module.manifest.version + " [本地模块] " +
        module.root + "\n",
      )
      // 按解析后的依赖图展示直接与传递依赖树：缩进层级、版本、来源与状态。
      let root_name = module.manifest.name
      render_dependency_subtree(builder, graph, root_name, 0, [])
      for pkg in module.packages {
        if pkg.external {
          continue
        }
        let kind = match pkg.config.package_type {
          Some(@proj.PackageType::Executable) => "可执行"
          Some(@proj.PackageType::Library) => "库"
          Some(@proj.PackageType::ForeignLibrary) => "外部库"
          None => "库"
        }
        builder.write_string("  * " + pkg.package_name + " [" + kind + "]\n")
        for item in pkg.config.imports {
          builder.write_string("      -> " + item.path + "\n")
        }
      }
    }
    success_outcome(builder.to_string())
  }
}

///|
/// 递归渲染依赖树的子节点，遇到已展开节点标注共享，遇到循环路径截断。
fn render_dependency_subtree(
  builder : StringBuilder,
  graph : @proj.DependencyGraph,
  parent : String,
  depth : Int,
  path : Array[String],
) -> Unit {
  let parent_node = find_graph_node(graph, parent)
  let children = match parent_node {
    Some(node) => node.dependencies
    None => []
  }
  for child in children {
    let child_node = find_graph_node(graph, child)
    let indent = dependency_tree_indent(depth + 1)
    let branch = if depth == 0 { "  - " } else { "    - " }
    match child_node {
      Some(node) => {
        builder.write_string(
          indent + branch + node.module_name + "@" + node.version +
          " [" + node.kind + "，来源：" + node.source + "，" + node.status + "]",
        )
        if !node.installed && node.kind == "注册表依赖" {
          builder.write_string("（缺失）")
        }
        if path.contains(child) {
          builder.write_string(" (* 循环)")
          continue
        }
        builder.write_string("\n")
        for note in node.notes {
          builder.write_string(
            dependency_tree_indent(depth + 2) + "注：" + note + "\n",
          )
        }
        let next_path = path.copy()
        next_path.push(child)
        render_dependency_subtree(builder, graph, child, depth + 1, next_path)
      }
      None => {
        builder.write_string(
          indent + branch + child + " [未解析，缺失]\n",
        )
      }
    }
  }
}

///|
fn dependency_tree_indent(depth : Int) -> String {
  let builder = StringBuilder()
  for _ in 0..<depth {
    builder.write_string("  ")
  }
  builder.to_string()
}

///|
fn find_graph_node(
  graph : @proj.DependencyGraph,
  name : String,
) -> @proj.DependencyNode? {
  for node in graph.nodes {
    if node.module_name == name {
      return Some(node)
    }
  }
  None
}

///|
pub fn handle_metadata(options : @driver.Options) -> CommandOutcome {
  let project = match @proj.load_sun_project(match options.path {
    Some(value) => value
    None => "."
  }) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let selected = match @proj.select_modules(project, options) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  if selected.length() == 0 {
    return finalize_outcome(failure_outcome(@driver.config_error("工程中没有可描述模块。")), Map([]))
  }
  let module = selected[0]
  let profile = match @proj.resolve_project_profile(project, module, options) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  if options.json_output {
    match @proj.build_metadata_json(project, module, options, profile) {
      Ok(text) => success_outcome(text + "\n")
      Err(diag) => finalize_outcome(failure_outcome(diag), Map([]))
    }
  } else {
    let builder = StringBuilder()
    builder.write_string("模块：" + module.manifest.name + "\n")
    builder.write_string("版本：" + module.manifest.version + "\n")
    builder.write_string("许可证：" + module.manifest.license + "\n")
    builder.write_string("描述：" + module.manifest.description + "\n")
    builder.write_string("根目录：" + project.root + "\n")
    builder.write_string("配置档：" + profile.name + "\n")
    builder.write_string("优化：" + profile.opt_level.to_string() + "\n")
    builder.write_string("调试信息：" + (if profile.debug_info { "真" } else { "假" }) + "\n")
    builder.write_string("后端：" + profile.backend + "\n")
    builder.write_string("目标：" + @pub.target_text(profile.target) + "\n")
    builder.write_string("包数：" + module.packages.length().to_string() + "\n")
    builder.write_string("依赖：\n")
    for dep in module.dependencies {
      builder.write_string("  - " + dep.declared_name + "\n")
    }
    success_outcome(builder.to_string())
  }
}

///|
/// 清单变更后同步锁文件。
fn sync_lock_after_edit() -> Result[Unit, @pub.Diagnostic] {
  let project = match @proj.load_sun_project(".") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match @proj.write_lock_file(project) {
    Ok(_) => Ok(())
    Err(diag) => Err(diag)
  }
}

///|
fn manifest_has_dependency(text : String, name : String) -> Bool {
  text.contains("[依赖." + name + "]")
}

///|
pub fn handle_add(options : @driver.Options) -> CommandOutcome {
  let name = match options.add_name {
    Some(value) => value
    None => return finalize_outcome(failure_outcome(@driver.config_error("add 缺少依赖名称。")), Map([]))
  }
  let path = match options.add_path {
    Some(value) => value
    None => return finalize_outcome(failure_outcome(@driver.config_error("add 缺少依赖路径。")), Map([]))
  }
  let location = match @proj.resolve_project_location(".") {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let manifest_path = match location.module_manifest {
    Some(value) => value
    None => return finalize_outcome(failure_outcome(@driver.config_error("当前目录缺少 SunLot 模块清单 sun.mod。")), Map([]))
  }
  let text = match @driver.read_text_file(manifest_path, @driver.SF_READ_CONFIG, "模块清单") {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  if manifest_has_dependency(text, name) {
    return finalize_outcome(failure_outcome(@driver.config_error("依赖「" + name + "」已存在。")), Map([]))
  }
  let dependency_path = if @proj.is_absolute_path(path) {
    @pub.normalize_slashes(path)
  } else {
    @pub.normalize_slashes(@pub.path_join(location.root, path))
  }
  if !@fs.path_exists(dependency_path) {
    return finalize_outcome(failure_outcome(@driver.manifest_diagnostic(
      manifest_path, 1, 1, @driver.SJ_DEPENDENCY,
      "依赖路径「" + path + "」不存在。",
    )), Map([]))
  }
  let mut updated = text
  if !@pub.text_ends_with(updated, "\n") {
    updated = updated + "\n"
  }
  if !@pub.text_ends_with(updated, "\n\n") {
    updated = updated + "\n"
  }
  updated = updated + "[依赖." + name + "]\n路径 = \"" + path + "\"\n"
  match @driver.write_text_file(manifest_path, updated) {
    Ok(_) => match sync_lock_after_edit() {
      Ok(_) => success_outcome("已添加依赖：" + name + "\n")
      Err(diag) => finalize_outcome(failure_outcome(diag), Map([]))
    }
    Err(diag) => finalize_outcome(failure_outcome(diag), Map([]))
  }
}

///|
pub fn handle_remove(options : @driver.Options) -> CommandOutcome {
  let name = match options.add_name {
    Some(value) => value
    None => return finalize_outcome(failure_outcome(@driver.config_error("remove 缺少依赖名称。")), Map([]))
  }
  let location = match @proj.resolve_project_location(".") {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let manifest_path = match location.module_manifest {
    Some(value) => value
    None => return finalize_outcome(failure_outcome(@driver.config_error("当前目录缺少 SunLot 模块清单 sun.mod。")), Map([]))
  }
  let text = match @driver.read_text_file(manifest_path, @driver.SF_READ_CONFIG, "模块清单") {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let lines = @pub.text_split_char(@pub.normalize_newlines(text), '\n')
  let output : Array[String] = []
  let target = "[依赖." + name + "]"
  let mut skipping = false
  let mut found = false
  for line in lines {
    let trimmed = line.trim().to_owned()
    let is_section = @pub.text_starts_with(trimmed, "[") && @pub.text_ends_with(trimmed, "]")
    if trimmed == target {
      found = true
      skipping = true
      continue
    }
    if skipping {
      if is_section {
        skipping = false
      } else {
        continue
      }
    }
    output.push(line)
  }
  if !found {
    return finalize_outcome(failure_outcome(@driver.config_error("依赖「" + name + "」不存在。")), Map([]))
  }
  let builder = StringBuilder()
  for index, line in output {
    if index > 0 {
      builder.write_string("\n")
    }
    builder.write_string(line)
  }
  let mut updated = builder.to_string()
  if !@pub.text_ends_with(updated, "\n") {
    updated = updated + "\n"
  }
  match @driver.write_text_file(manifest_path, updated) {
    Ok(_) => match sync_lock_after_edit() {
      Ok(_) => success_outcome("已移除依赖：" + name + "\n")
      Err(diag) => finalize_outcome(failure_outcome(diag), Map([]))
    }
    Err(diag) => finalize_outcome(failure_outcome(diag), Map([]))
  }
}
