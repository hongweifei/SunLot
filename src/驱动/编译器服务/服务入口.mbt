///|
/// 编译服务面向指令层的工程级操作：检查、构建、运行与测试组织。

///|
/// 服务操作结果：退出码、诊断、标准输出文本与用于诊断回填的源文件内容表。
pub(all) struct ServiceReport {
  exit_code : Int
  diagnostics : Array[@pub.Diagnostic]
  stdout_text : String
  contents : Map[String, String]
}

///|
fn service_report(
  exit_code : Int,
  diagnostics : Array[@pub.Diagnostic],
  stdout_text : String,
  contents : Map[String, String],
) -> ServiceReport {
  { exit_code, diagnostics, stdout_text, contents }
}

///|
fn service_diagnostic_report(
  diagnostics : Array[@pub.Diagnostic],
  contents : Map[String, String],
) -> ServiceReport {
  service_report(0, diagnostics, "", contents)
}

///|
/// 执行检查并以服务结果返回：解析全部包、语义检查、锁同步与按需中间表示转储。
pub fn check_project(options : @driver.Options) -> ServiceReport {
  let path = match options.path {
    Some(value) => value
    None => "."
  }
  let project = match @proj.load_sun_project(path) {
    Ok(value) => value
    Err(diag) => return service_diagnostic_report([diag], Map([]))
  }
  let selected = match prepare_selected(project, options) {
    Ok(value) => value
    Err(diagnostics) => return service_diagnostic_report(diagnostics, Map([]))
  }
  let selected_modules : Array[String] = []
  for (module, _) in selected {
    selected_modules.push(module.manifest.name)
  }
  let contents : Map[String, String] = Map([])
  let diagnostics : Array[@pub.Diagnostic] = []
  let bindings : Map[String, @iface.LoadedModuleBinding] = Map([])
  let analyzed_all : Array[AnalyzedPackage] = []
  for pkg in project.packages {
    if !pkg.external {
      let mut belongs = false
      for name in selected_modules {
        if name == pkg.module_name {
          belongs = true
        }
      }
      if !belongs {
        continue
      }
    }
    match analyze_project_package(project.package_roots, pkg, bindings, contents) {
      Err(items) =>
        for item in items {
          diagnostics.push(item)
        }
      Ok(item) => {
        analyzed_all.push(item)
        match @iface.load_interface_summary(item.semantic.interface_summary) {
          Ok(binding) => bindings[pkg.package_name] = binding
          Err(items) =>
            for error in items {
              diagnostics.push(error)
            }
        }
      }
    }
  }
  if diagnostics.length() > 0 {
    return service_diagnostic_report(diagnostics, contents)
  }
  match sync_lock(project, options) {
    Err(diag) => return service_diagnostic_report([diag], contents)
    Ok(_) => ()
  }
  if options.dump_ir is Some(_) {
    let all_sections : Array[String] = []
    for (module, profile) in selected {
      let effective = effective_options(options, profile)
      match ensure_supported_target(effective.target) {
        Err(diagnostics) =>
          return service_diagnostic_report(diagnostics, contents)
        Ok(_) => ()
      }
      let module_analyzed = analyzed_for_module(
        analyzed_all,
        module.manifest.name,
        module.main_package,
      )
      let module_sections : Array[String] = []
      match run_ir_pipeline(
        project,
        effective,
        module_analyzed,
        module.main_package,
        module.manifest.name,
        module_sections,
      ) {
        Err(diagnostics) =>
          return service_diagnostic_report(diagnostics, contents)
        Ok(_) => ()
      }
      append_module_dump_sections(
        all_sections,
        module.manifest.name,
        module_sections,
      )
    }
    return match finish_ir_dump(options, all_sections) {
      Ok(text) => service_report(0, [], text, Map([]))
      Err(diag) => service_diagnostic_report([diag], Map([]))
    }
  }
  service_report(0, [], "", contents)
}

///|
/// 执行构建并以服务结果返回；`check_only` 与 `dump_ir` 均保持原命令语义。
pub fn build_project(options : @driver.Options) -> ServiceReport {
  if options.check_only {
    return check_project(options)
  }
  let path = match options.path {
    Some(value) => value
    None => "."
  }
  let project = match @proj.load_sun_project(path) {
    Ok(value) => value
    Err(diag) => return service_diagnostic_report([diag], Map([]))
  }
  let selected = match prepare_selected(project, options) {
    Ok(value) => value
    Err(diagnostics) => return service_diagnostic_report(diagnostics, Map([]))
  }
  match sync_lock(project, options) {
    Ok(_) => ()
    Err(diag) => return service_diagnostic_report([diag], Map([]))
  }
  let all_sections : Array[String] = []
  for (module, profile) in selected {
    if module.main_package.length() == 0 && options.dump_ir is None {
      continue
    }
    let effective = effective_options(options, profile)
    let module_sections : Array[String] = []
    match compile_project(
      project,
      effective,
      module.main_package,
      module.manifest.name,
      module_sections,
    ) {
      Ok(_) => ()
      Err(diagnostics) => return service_diagnostic_report(diagnostics, Map([]))
    }
    append_module_dump_sections(
      all_sections,
      module.manifest.name,
      module_sections,
    )
  }
  if options.dump_ir is Some(_) {
    return match finish_ir_dump(options, all_sections) {
      Ok(text) => service_report(0, [], text, Map([]))
      Err(diag) => service_diagnostic_report([diag], Map([]))
    }
  }
  service_report(0, [], "", Map([]))
}

///|
/// 构建工程首个选中模块并执行其产物，原样传递程序参数与退出码。
pub fn run_project(
  options : @driver.Options,
  project_path : String,
  program_args : Array[String],
) -> ServiceReport {
  let project = match @proj.load_sun_project(project_path) {
    Ok(value) => value
    Err(diag) => return service_diagnostic_report([diag], Map([]))
  }
  let selected = match prepare_selected(project, options) {
    Ok(value) => value
    Err(diagnostics) => return service_diagnostic_report(diagnostics, Map([]))
  }
  if selected.length() == 0 {
    return service_diagnostic_report(
      [@driver.config_error("没有可运行的模块。")],
      Map([]),
    )
  }
  match sync_lock(project, options) {
    Ok(_) => ()
    Err(diag) => return service_diagnostic_report([diag], Map([]))
  }
  let (module, profile) = selected[0]
  let effective = effective_options(options, profile)
  let sections : Array[String] = []
  let output = match compile_project(
    project,
    effective,
    module.main_package,
    module.manifest.name,
    sections,
  ) {
    Ok(value) => value
    Err(diagnostics) => return service_diagnostic_report(diagnostics, Map([]))
  }
  if output.output_path.length() == 0 {
    return service_diagnostic_report(
      [
        @driver.config_error(
          "工程「" + project.root + "」未定义可执行包：请在根包清单中声明 pkgtype(kind: \"executable\")。",
        ),
      ],
      Map([]),
    )
  }
  let exit_code = run_host_process(output.output_path, program_args)
  service_report(exit_code, [], "", Map([]))
}
