///|
/// 包管理子命令：`add`、`remove`、`fetch`、`update` 与依赖树。
///
/// 清单编辑由 SunLot 完成；依赖下载与注册表同步委托官方 `moon` 命令。
/// 任何一步失败都按原样报告官方输出与退出码，绝不静默改写清单或使用陈旧缓存。

///|
/// 执行外部命令并等待完成，返回退出码。
fn run_tool_command(executable : String, args : Array[String]) -> Int {
  @service.run_host_process(executable, args)
}

///|
/// 把同步模式转换为官方 `moon` 参数。
fn sync_arguments(
  mode : @proj.SyncMode,
  options : @driver.Options,
) -> Array[String] {
  if options.frozen {
    @proj.SyncMode::Frozen.moon_arguments()
  } else if options.offline {
    @proj.SyncMode::Offline.moon_arguments()
  } else {
    mode.moon_arguments()
  }
}

///|
/// 定位包含 `moon.mod` 的工程根；优先使用当前工程定位结果。
fn locate_moon_module_root() -> Result[(String, String), @pub.Diagnostic] {
  let location = match @proj.resolve_project_location(".") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let manifest = match location.moon_module_manifest {
    Some(value) => value
    None =>
      return Err(
        @driver.config_error(
          "当前目录未找到 MoonBit 模块清单 moon.mod；请先创建或进入 MoonBit 工程。",
        ),
      )
  }
  // 依赖根取声明该 moon.mod 的目录：工作区上溯会把 root 指向工作区根，
  // 与清单所属模块目录不一致，写入与同步必须落在模块自身。
  let root = @pub.path_parent(manifest)
  let resolved = if root.length() > 0 {
    @pub.normalize_slashes(root)
  } else {
    @pub.normalize_slashes(location.root)
  }
  Ok((resolved, manifest))
}

///|
/// 校验依赖的本地状态：`.mooncakes` 中已安装版本与清单一致；`frozen` 模式下
/// 还要求缓存归档校验和与索引一致，任何缺失或不一致都失败。
fn verify_local_dependencies(
  manifest : @proj.MoonModuleManifest,
  manifest_path : String,
  root : String,
  options : @driver.Options,
) -> Result[Array[String], @pub.Diagnostic] {
  let frozen = options.frozen || options.offline
  if frozen {
    match @proj.verify_manifest_archives(manifest) {
      Err(diagnostics) =>
        if diagnostics.length() > 0 {
          return Err(diagnostics[0])
        } else {
          return Err(@driver.config_error("注册表归档校验失败。"))
        }
      Ok(_) => ()
    }
  }
  let roots = match @proj.package_roots_for_root(root) {
    Err(diag) => return Err(diag)
    Ok(value) => value
  }
  let missing = @proj.missing_installed_modules(manifest, roots)
  if missing.length() > 0 {
    return Err(@proj.missing_dependency_diagnostic(manifest_path, missing))
  }
  Ok(missing)
}

///|
/// 执行 `sun fetch`：同步 `moon.mod` 声明的注册表依赖到 `.mooncakes`。
///
/// - 在线模式调用官方 `moon check --dry-run` 完成索引同步与下载；
/// - `--offline`/`--frozen` 只校验本地状态，不访问网络、不调用 `moon`。
pub fn handle_fetch(options : @driver.Options) -> CommandOutcome {
  let (root, _) = match locate_moon_module_root() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let manifest_path = @pub.path_join(root, "moon.mod")
  let manifest = match @proj.load_moon_module_manifest(manifest_path) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  if !(options.offline || options.frozen) {
    let executable = match @proj.resolve_moon_executable() {
      Some(value) => value
      None =>
        return finalize_outcome(
          failure_outcome(
            @driver.config_error(
              "未找到官方 moon 命令；请把 MoonBit 工具链加入 PATH 或设置 MOON_HOME。",
            ),
          ),
          Map([]),
        )
    }
    // `moon check --dry-run` 只解析与下载依赖，不编译源码，对 SunLot 工程同样适用。
    let args : Array[String] = ["-C", root, "check", "--dry-run", "--quiet"]
    let code = run_tool_command(executable, args)
    if code != 0 {
      return finalize_outcome(
        failure_outcome(
          @driver.config_error(
            "依赖同步失败：官方 moon 返回退出码 " + code.to_string() +
            "；请检查上方 moon 输出。",
          ),
        ),
        Map([]),
      )
    }
  }
  match verify_local_dependencies(manifest, manifest_path, root, options) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => ()
  }
  let builder = StringBuilder()
  for dependency in manifest.dependencies {
    builder.write_string(
      "已安装 " + dependency.module_name + "@" + dependency.version + "\n",
    )
  }
  if manifest.dependencies.length() == 0 {
    builder.write_string("moon.mod 未声明注册表依赖。\n")
  }
  success_outcome(builder.to_string())
}

///|
/// 执行 `sun update`：刷新注册表索引并报告可用更新，不修改声明。
pub fn handle_update(options : @driver.Options) -> CommandOutcome {
  let (root, _) = match locate_moon_module_root() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let executable = match @proj.resolve_moon_executable() {
    Some(value) => value
    None =>
      return finalize_outcome(
        failure_outcome(
          @driver.config_error(
            "未找到官方 moon 命令；请把 MoonBit 工具链加入 PATH 或设置 MOON_HOME。",
          ),
        ),
        Map([]),
      )
  }
  let args : Array[String] = ["-C", root, "update"]
  if options.offline || options.frozen {
    return finalize_outcome(
      failure_outcome(
        @driver.config_error("`sun update` 需要访问注册表，不能与 --offline/--frozen 组合。"),
      ),
      Map([]),
    )
  }
  let code = run_tool_command(executable, args)
  if code != 0 {
    return finalize_outcome(
      failure_outcome(
        @driver.config_error(
          "注册表索引刷新失败：官方 moon 返回退出码 " + code.to_string() + "。",
        ),
      ),
      Map([]),
    )
  }
  let manifest_path = @pub.path_join(root, "moon.mod")
  let manifest = match @proj.load_moon_module_manifest(manifest_path) {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let builder = StringBuilder()
  for dependency in manifest.dependencies {
    let releases = match @proj.read_registry_releases(dependency.module_name) {
      Ok(value) => value
      Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    }
    let latest = latest_release_version(releases)
    builder.write_string(
      dependency.module_name + " " + dependency.version,
    )
    match latest {
      Some(version) =>
        if version == dependency.version {
          builder.write_string("（已是最新）\n")
        } else {
          builder.write_string(" → 可更新到 " + version + "\n")
        }
      None => builder.write_string("（索引中暂无该模块）\n")
    }
  }
  if manifest.dependencies.length() == 0 {
    builder.write_string("moon.mod 未声明注册表依赖。\n")
  }
  success_outcome(builder.to_string())
}

///|
/// 在发布记录中取最大版本；按数字段比较，忽略被撤回的版本。
fn latest_release_version(releases : Array[@proj.RegistryRelease]) -> String? {
  let mut best : String? = None
  for release in releases {
    if release.yanked {
      continue
    }
    best = match best {
      None => Some(release.version)
      Some(current) =>
        if @proj.compare_semver(release.version, current) > 0 {
          Some(release.version)
        } else {
          Some(current)
        }
    }
  }
  best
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
/// 注册表依赖新增：先解析参数，再编辑 `moon.mod`，最后委托官方同步。
fn handle_add_registry(
  options : @driver.Options,
  argument : String,
) -> CommandOutcome {
  let (module_name, requested) = match @proj.parse_add_module_argument(argument) {
    Ok(value) => value
    Err(message) =>
      return finalize_outcome(failure_outcome(@driver.config_error(message)), Map([]))
  }
  let (root, manifest_path) = match locate_moon_module_root() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let text = match @driver.read_text_file(manifest_path, @driver.SF_READ_CONFIG, "模块清单") {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  if @proj.moon_manifest_has_dependency(text, module_name) {
    return finalize_outcome(
      failure_outcome(
        @driver.config_error("注册表依赖「" + module_name + "」已存在于 moon.mod。"),
      ),
      Map([]),
    )
  }
  let version = match requested {
    Some(value) => value
    None =>
      match @proj.read_registry_releases(module_name) {
        Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
        Ok(releases) =>
          match latest_release_version(releases) {
            Some(value) => value
            None =>
              return finalize_outcome(
                failure_outcome(
                  @driver.config_error(
                    "注册表索引中没有模块「" + module_name +
                    "」；请先运行 `sun update` 刷新索引，或显式给出 @版本。",
                  ),
                ),
                Map([]),
              )
          }
      }
  }
  // 官方 moon 不可用时不做半成品写入：明确失败并保持清单不变。
  let executable = match @proj.resolve_moon_executable() {
    Some(value) => value
    None =>
      return finalize_outcome(
        failure_outcome(
          @driver.config_error(
            "未找到官方 moon 命令，无法安装依赖；请把 MoonBit 工具链加入 PATH 或设置 MOON_HOME。",
          ),
        ),
        Map([]),
      )
  }
  let updated = match @proj.insert_moon_import(text, module_name, version) {
    Ok(value) => value
    Err(message) =>
      return finalize_outcome(failure_outcome(@driver.config_error(message)), Map([]))
  }
  match @driver.write_text_file(manifest_path, updated) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
    Ok(_) => ()
  }
  // 编辑后立刻用官方同步安装依赖；失败时保留清单编辑并报告官方退出码。
  let args : Array[String] = ["-C", root, "add", "--no-update"]
  args.push(module_name + "@" + version)
  let code = run_tool_command(executable, args)
  if code != 0 {
    return finalize_outcome(
      failure_outcome(
        @driver.config_error(
          "已把依赖写入 moon.mod，但官方 moon 安装失败（退出码 " +
          code.to_string() + "）；请检查上方输出后重试 `sun fetch`。",
        ),
      ),
      Map([]),
    )
  }
  success_outcome("已添加注册表依赖：" + module_name + "@" + version + "\n")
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
  let location = match @proj.resolve_project_location(".") {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let moon_manifest = location.moon_module_manifest
  let registry_removed : CommandOutcome? = match moon_manifest {
    Some(path) =>
      match remove_registry_dependency(location.root, path, name) {
        Err(diag) => Some(finalize_outcome(failure_outcome(diag), Map([])))
        Ok(Some(text)) => Some(success_outcome(text))
        Ok(None) => None
      }
    None => None
  }
  match registry_removed {
    Some(outcome) => outcome
    None => {
      // 存在 moon.mod 但未声明该依赖，且工程没有 sun.mod：给出精确的注册表诊断。
      if moon_manifest is Some(_) && location.module_manifest is None {
        finalize_outcome(
          failure_outcome(
            @driver.config_error("moon.mod 中不存在注册表依赖「" + name + "」。"),
          ),
          Map([]),
        )
      } else {
        handle_remove(options)
      }
    }
  }
}

///|
/// 从 moon.mod 移除注册表依赖并委托官方清理；清单未声明时返回 None。
fn remove_registry_dependency(
  root : String,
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
  let executable = match @proj.resolve_moon_executable() {
    Some(value) => value
    None =>
      return Err(
        @driver.config_error(
          "未找到官方 moon 命令，无法清理依赖；请把 MoonBit 工具链加入 PATH 或设置 MOON_HOME。",
        ),
      )
  }
  let updated = match @proj.remove_moon_import(text, name) {
    Ok(value) => value
    Err(message) => return Err(@driver.config_error(message))
  }
  match @driver.write_text_file(manifest_path, updated) {
    Err(diag) => return Err(diag)
    Ok(_) => ()
  }
  let code = run_tool_command(executable, ["-C", root, "remove", name])
  if code != 0 {
    return Err(
      @driver.config_error(
        "已从 moon.mod 移除依赖，但官方 moon 清理失败（退出码 " +
        code.to_string() + "）。",
      ),
    )
  }
  Ok(Some("已移除注册表依赖：" + name + "\n"))
}
