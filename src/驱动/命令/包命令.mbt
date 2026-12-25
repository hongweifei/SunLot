///|
/// 包管理子命令：`add`、`remove`、`fetch`、`update` 与依赖树。
///
/// 所有清单编辑、注册表元数据读取、归档下载校验与 `.mooncakes` 安装均由 SunLot
/// 自身完成，不调用外部 `moon` 命令或系统下载/解压工具。任何一步失败都保持清单
/// 不变，不留下半成品，也不静默使用陈旧缓存。

///|
/// 统一包管理命令的执行模式：冻结优先于离线。
fn effective_offline(options : @driver.Options) -> Bool {
  options.offline || options.frozen
}

///|
/// 定位当前工程并收集其中的注册表依赖声明。
fn load_package_project() -> Result[@proj.SunProject, @pub.Diagnostic] {
  @proj.load_sun_project(".")
}

///|
/// 校验依赖的本地状态：离线/冻结模式禁止网络，要求安装版本与缓存归档一致；
/// 在线模式只检查 `.mooncakes` 安装状态。
fn verify_local_dependencies(
  project : @proj.SunProject,
  options : @driver.Options,
) -> Result[Unit, @pub.Diagnostic] {
  if effective_offline(options) {
    @proj.verify_frozen_dependencies(project)
  } else {
    let graph = match @proj.build_dependency_graph(project) {
      Ok(value) => value
      Err(diag) => return Err(diag)
    }
    for node in graph.nodes {
      if node.kind == "注册表依赖" && !node.installed {
        return Err(
          @driver.manifest_diagnostic(
            "<依赖>", 1, 1, @driver.SJ_DEPENDENCY,
            "注册表依赖「" + node.module_name + "@" + node.version +
            "」尚未安装到 .mooncakes；请运行 `sun fetch` 同步依赖。",
          ),
        )
      }
    }
    Ok(())
  }
}

///|
/// 执行 `sun fetch`：解析并同步 `moon.mod` 声明的注册表依赖。
/// 在线模式解析传递依赖、下载并校验归档后原子安装；离线/冻结模式只做严格校验。
pub fn handle_fetch(options : @driver.Options) -> CommandOutcome {
  let project = match load_package_project() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let offline = effective_offline(options)
  let deps = @proj.project_moon_dependencies(project)
  if offline {
    match verify_local_dependencies(project, options) {
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
      Ok(_) => ()
    }
  } else {
    let plan = match @proj.resolve_registry_plan(deps, false, false) {
      Ok(value) => value
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    }
    match @proj.install_registry_plan(project.root, plan, false) {
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
      Ok(_) => ()
    }
  }
  // 依赖安装或校验后刷新锁文件，使锁与解析结果保持一致。
  let refreshed = match load_package_project() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  match @proj.write_lock_file(refreshed) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => ()
  }
  let builder = StringBuilder()
  let graph = match @proj.build_dependency_graph(refreshed) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  for node in graph.nodes {
    if node.kind == "注册表依赖" {
      builder.write_string(
        "已安装 " + node.module_name + "@" + node.version + "\n",
      )
    }
  }
  if builder.to_string().length() == 0 {
    builder.write_string("moon.mod 未声明注册表依赖。\n")
  }
  success_outcome(builder.to_string())
}

///|
/// 执行 `sun update`：刷新依赖与最新版本元数据并报告可更新版本，不修改声明。
/// 该命令必须访问注册表，不接受 --offline/--frozen。
pub fn handle_update(options : @driver.Options) -> CommandOutcome {
  if options.offline || options.frozen {
    return finalize_outcome(
      failure_outcome(
        @driver.config_error("`sun update` 需要访问注册表，不能与 --offline/--frozen 组合。"),
      ),
      Map([]),
    )
  }
  let project = match load_package_project() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let deps = @proj.project_moon_dependencies(project)
  let builder = StringBuilder()
  let seen : Map[String, Bool] = Map([])
  let unique : Array[(String, String)] = []
  for dep in deps {
    if seen.get(dep.0) is None {
      seen[dep.0] = true
      unique.push(dep)
    }
  }
  unique.mut_view().stable_sort_by(fn(left, right) {
    @pub.lexical_compare_text(left.0, right.0)
  })
  for dep in unique {
    // 刷新当前声明版本的元数据，失败立即终止，不回退到旧缓存。
    match @proj.refresh_registry_release(dep.0, dep.1) {
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
      Ok(_) => ()
    }
    let latest = match @proj.query_latest_registry_release(dep.0, false) {
      Ok(value) => value
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    }
    builder.write_string(dep.0 + " " + dep.1)
    if latest.version == dep.1 {
      builder.write_string("（已是最新）\n")
    } else {
      builder.write_string(" → 可更新到 " + latest.version + "\n")
    }
  }
  if unique.length() == 0 {
    builder.write_string("moon.mod 未声明注册表依赖。\n")
  }
  match @proj.write_lock_file(project) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => ()
  }
  success_outcome(builder.to_string())
}

///|
/// 执行 `sun add`：注册表依赖写入 `moon.mod`；两个位置参数时按 SunLot 本地依赖处理。
pub fn handle_add_module_or_path(options : @driver.Options) -> CommandOutcome {
  let name = match options.add_name {
    Some(value) => value
    None =>
      return finalize_outcome(
        failure_outcome(@driver.config_error("add 缺少依赖参数。")), Map([]),
      )
  }
  match options.add_path {
    Some(_) => handle_add(options)
    None => handle_add_registry(options, name)
  }
}

///|
/// 为新模块清单构造不含依赖的初始文本。
fn initial_moon_manifest_text(project : @proj.SunProject) -> String {
  let source = if project.source_dir.length() == 0 {
    "."
  } else {
    project.source_dir
  }
  let builder = StringBuilder()
  builder.write_string("name = \"" + project.module_name + "\"\n\n")
  builder.write_string("version = \"" + project.version + "\"\n\n")
  builder.write_string("source = \"" + source + "\"\n")
  builder.to_string()
}

///|
/// 注册表依赖新增：先解析并安装依赖，再原子写入 `moon.mod`；任何失败都回滚。
fn handle_add_registry(
  options : @driver.Options,
  argument : String,
) -> CommandOutcome {
  let (module_name, requested) = match @proj.parse_add_module_argument(argument) {
    Ok(value) => value
    Err(message) =>
      return finalize_outcome(failure_outcome(@driver.config_error(message)), Map([]))
  }
  let project = match load_package_project() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let manifest_path = @pub.path_join(project.root, "moon.mod")
  let existing_manifest = @fs.path_exists(manifest_path)
  let original_text = if existing_manifest {
    match @driver.read_text_file(manifest_path, @driver.SF_READ_CONFIG, "模块清单") {
      Ok(value) => value
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    }
  } else {
    ""
  }
  let base_text = if existing_manifest {
    original_text
  } else {
    initial_moon_manifest_text(project)
  }
  if @proj.moon_manifest_has_dependency(base_text, module_name) {
    return finalize_outcome(
      failure_outcome(
        @driver.config_error("注册表依赖「" + module_name + "」已存在于 moon.mod。"),
      ),
      Map([]),
    )
  }
  let offline = effective_offline(options)
  let version = match requested {
    Some(value) => value
    None =>
      match @proj.query_latest_registry_release(module_name, offline) {
        Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
        Ok(release) => release.version
      }
  }
  // 先在清单文本中完成插入并通过解析校验，再安装依赖，避免半成品状态。
  let updated = match @proj.insert_moon_import(base_text, module_name, version) {
    Ok(value) => value
    Err(message) =>
      return finalize_outcome(failure_outcome(@driver.config_error(message)), Map([]))
  }
  match @proj.parse_moon_mod_text(manifest_path, updated) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => ()
  }
  let plan = match @proj.resolve_registry_plan([(module_name, version)], offline, false) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let newly_created : Array[String] = []
  for item in plan {
    let target = @proj.registry_install_directory(project.root, item.module_name)
    if target.length() > 0 && !@fs.path_exists(target) {
      newly_created.push(item.module_name)
    }
  }
  match @proj.install_registry_plan(project.root, plan, offline) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => ()
  }
  match @proj.write_text_file_atomic(manifest_path, updated) {
    Err(diag) => {
      rollback_new_modules(project.root, newly_created)
      return finalize_outcome(failure_outcome(diag), Map([]))
    }
    Ok(_) => ()
  }
  let refreshed = match load_package_project() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  match @proj.write_lock_file(refreshed) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => ()
  }
  success_outcome("已添加注册表依赖：" + module_name + "@" + version + "\n")
}

///|
/// 回滚本次新增的模块目录。
fn rollback_new_modules(project_root : String, names : Array[String]) -> Unit {
  for name in names {
    match @proj.remove_installed_module(project_root, name) {
      Err(_) => ()
      Ok(_) => ()
    }
  }
}

///|
/// 执行 `sun remove`：同名注册表依赖与 SunLot 本地依赖均可移除。
pub fn handle_remove_dependency(options : @driver.Options) -> CommandOutcome {
  let name = match options.add_name {
    Some(value) => value
    None =>
      return finalize_outcome(
        failure_outcome(@driver.config_error("remove 缺少依赖名称。")), Map([]),
      )
  }
  let project = match load_package_project() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let moon_manifest = @pub.path_join(project.root, "moon.mod")
  if @fs.path_exists(moon_manifest) {
    match remove_registry_dependency(project, moon_manifest, name) {
      Ok(Some(text)) => return success_outcome(text)
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
      Ok(None) => ()
    }
  }
  // 工程没有 sun.mod 时，给出精确的注册表诊断。
  if @fs.path_exists(moon_manifest) && !@fs.path_exists(@pub.path_join(project.root, "sun.mod")) {
    return finalize_outcome(
      failure_outcome(
        @driver.config_error("moon.mod 中不存在注册表依赖「" + name + "」。"),
      ),
      Map([]),
    )
  }
  handle_remove(options)
}

///|
/// 从 moon.mod 移除注册表依赖，清理安装目录并刷新锁文件；清单未声明时返回 None。
fn remove_registry_dependency(
  project : @proj.SunProject,
  manifest_path : String,
  name : String,
) -> Result[String?, @pub.Diagnostic] {
  let text = match @driver.read_text_file(manifest_path, @driver.SF_READ_CONFIG, "模块清单") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  if !@proj.moon_manifest_has_dependency(text, name) {
    return Ok(None)
  }
  let updated = match @proj.remove_moon_import(text, name) {
    Ok(value) => value
    Err(message) => return Err(@driver.config_error(message))
  }
  match @proj.write_text_file_atomic(manifest_path, updated) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  // 清理已安装模块目录；非 owner/module 形式不涉及 .mooncakes。
  if name.contains("/") {
    match @proj.remove_installed_module(project.root, name) {
      Err(diag) => return Err(diag)
      Ok(_) => ()
    }
  }
  let refreshed = match @proj.load_sun_project(".") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match @proj.write_lock_file(refreshed) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  Ok(Some("已移除注册表依赖：" + name + "\n"))
}
