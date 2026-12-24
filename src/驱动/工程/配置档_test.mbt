///|
test "配置档目标拒绝未支持的 wasm32" {
  let profile : ProfileDefinition = {
    name: "wasm",
    inherit: None,
    opt_level: None,
    debug_info: None,
    backend: None,
    target: Some("wasm32"),
    line: 4,
  }
  let manifest : ModuleManifest = {
    file: "sun.mod",
    name: "甲工程",
    version: "0.1.0",
    license: "Apache-2.0",
    description: "配置档目标校验",
    source_dir: "src",
    dependencies: [],
    profiles: [profile],
  }
  let module : ModuleProject = {
    root: ".",
    manifest,
    packages: [],
    dependencies: [],
    profiles: [profile],
    main_package: "甲工程",
    moon_dependencies: [],
    moon_manifest: None,
  }
  let project : SunProject = {
    root: ".",
    module_name: "甲工程",
    version: "0.1.0",
    license: "Apache-2.0",
    description: "配置档目标校验",
    source_dir: "src",
    packages: [],
    main_package: "甲工程",
    local_dependencies: [],
    modules: [module],
    workspace: None,
    profiles: [],
    lock_path: "",
    package_roots: empty_project_roots("."),
    moon_modules: [],
    moon_workspace: None,
  }
  let options = match @driver.parse_command_line(["build", "--profile", "wasm"]).options {
    Some(value) => value
    None => abort("预期命令行解析成功")
  }
  match resolve_project_profile(project, module, options) {
    Ok(_) => abort("目标 wasm32 应被配置档拒绝")
    Err(diag) => {
      assert_eq(diag.code, @driver.SJ_PROFILE)
      assert_true(diag.message.contains("wasm32"))
      assert_true(diag.message.contains("不受支持"))
      assert_eq(@driver.exit_code_of_diagnostics([diag]), 3)
    }
  }
}
