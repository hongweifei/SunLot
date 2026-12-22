///|
/// 配置档解析与模块选择。

///|
/// 最终生效的构建配置。
pub(all) struct ResolvedProfile {
  name : String
  opt_level : Int
  debug_info : Bool
  backend : String
  target : @pub.Target
  definitions : Array[ProfileDefinition]
}

///|
fn find_profile(definitions : Array[ProfileDefinition], name : String) -> ProfileDefinition? {
  for definition in definitions {
    if definition.name == name {
      return Some(definition)
    }
  }
  None
}

///|
fn profile_cycle(name : String) -> @pub.Diagnostic {
  @driver.manifest_diagnostic(
    "<配置档>", 1, 1, @driver.SJ_PROFILE,
    "配置档继承存在循环，无法解析「" + name + "」。",
  )
}

///|
/// 递归解析配置档链。
fn resolve_profile_chain(
  definitions : Array[ProfileDefinition],
  name : String,
  visited : Array[String],
  file : String,
) -> Result[ResolvedProfile, @pub.Diagnostic] {
  for item in visited {
    if item == name {
      return Err(profile_cycle(name))
    }
  }
  let mut opt_level = 0
  let mut debug_info = true
  let mut backend = "原生"
  let mut target = @pub.default_host_target()
  let mut found = false
  let definition = find_profile(definitions, name)
  if name == "release" && definition is None {
    opt_level = 2
    debug_info = false
  }
  match definition {
    Some(value) => {
      found = true
      let next_visited = visited.copy()
      next_visited.push(name)
      match value.inherit {
        Some(parent) => {
          let inherited = match resolve_profile_chain(
            definitions, parent, next_visited, file,
          ) {
            Ok(resolved) => resolved
            Err(diag) => return Err(diag)
          }
          opt_level = inherited.opt_level
          debug_info = inherited.debug_info
          backend = inherited.backend
          target = inherited.target
        }
        None => ()
      }
      match value.opt_level {
        Some(level) => opt_level = level
        None => ()
      }
      match value.debug_info {
        Some(enabled) => debug_info = enabled
        None => ()
      }
      match value.backend {
        Some(name) => backend = name
        None => ()
      }
      match value.target {
        Some(text) =>
          match @pub.parse_target(text) {
            Some(parsed) => target = parsed
            None =>
              return Err(
                @driver.manifest_diagnostic(
                  file, value.line, 1, @driver.SJ_PROFILE,
                  "配置档「" + name + "」的目标「" + text + "」不受支持。",
                ),
              )
          }
        None => ()
      }
    }
    None => ()
  }
  if !found && name != "debug" && name != "release" {
    return Err(
      @driver.manifest_diagnostic(
        file, 1, 1, @driver.SJ_PROFILE,
        "未找到配置档「" + name + "」。",
      ),
    )
  }
  Ok({ name, opt_level, debug_info, backend, target, definitions })
}

///|
/// 解析工程配置档，并叠加命令行显式覆盖。
pub fn resolve_project_profile(
  project : SunProject,
  module : ModuleProject,
  options : @driver.Options,
) -> Result[ResolvedProfile, @pub.Diagnostic] {
  let definitions = if module.profiles.length() > 0 {
    module.profiles
  } else {
    project.profiles
  }
  let resolved = match resolve_profile_chain(
    definitions, options.profile, [], module.manifest.file,
  ) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let target = if options.target_explicit {
    options.target
  } else {
    resolved.target
  }
  let backend = if options.backend_explicit {
    options.backend
  } else {
    resolved.backend
  }
  if backend != "原生" {
    return Err(
      @driver.manifest_diagnostic(
        module.manifest.file, 1, 1, @driver.SJ_PROFILE,
        "不支持的后端「" + backend + "」；SunLot 当前仅提供原生后端。",
      ),
    )
  }
  let opt_level = if options.opt_explicit {
    options.opt_level
  } else {
    resolved.opt_level
  }
  let debug_info = if options.debug_explicit {
    options.debug_info
  } else {
    resolved.debug_info
  }
  Ok({
    name: resolved.name,
    opt_level,
    debug_info,
    backend,
    target,
    definitions,
  })
}

///|
/// 按命令行选择模块；命令行缺省时单模块工程选择自身，工作区选择全部成员。
pub fn select_modules(
  project : SunProject,
  options : @driver.Options,
) -> Result[Array[ModuleProject], @pub.Diagnostic] {
  let selected : Array[ModuleProject] = []
  if options.packages.length() == 0 {
    if options.all_packages || project.modules.length() > 1 {
      for module in project.modules {
        selected.push(module)
      }
    } else {
      selected.push(project.modules[0])
    }
    return Ok(selected)
  }
  for name in options.packages {
    let mut matched = false
    for module in project.modules {
      let directory_name = @pub.path_last_segment(module.root)
      if module.manifest.name == name || directory_name == name {
        let mut duplicate = false
        for existing in selected {
          if existing.root == module.root {
            duplicate = true
          }
        }
        if !duplicate {
          selected.push(module)
        }
        matched = true
      }
    }
    if !matched {
      return Err(
        @driver.manifest_diagnostic(
          "<命令行>", 1, 1, @driver.SJ_DEPENDENCY,
          "工程中不存在模块或成员「" + name + "」。",
        ),
      )
    }
  }
  Ok(selected)
}
