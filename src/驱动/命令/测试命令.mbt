///|
/// `sun test`：发现测试声明、按测试名构建独立测试入口、逐个执行并生成测试清单 JSON。

///|
/// 发现的一条测试记录。
priv struct TestCaseRecord {
  package_name : String
  name : String
  matched : Bool
  ignored : Bool
  expect_fail : Bool
  source_file : String
  source_line : Int32
  source_column : Int32
  end_line : Int32
  end_column : Int32
}

///|
/// 判断测试名是否匹配过滤条件；空过滤匹配全部。
fn test_name_matches(test_name : String, filter : String?) -> Bool {
  match filter {
    None => true
    Some(text) => test_name.contains(text)
  }
}

///|
/// 从语义输出的测试声明摘要收集测试记录，保留过滤未匹配条目用于清单统计。
fn collect_test_records(
  package_name : String,
  semantic : @sem.SemanticOutput,
  filter : String?,
  output : Array[TestCaseRecord],
) -> Unit {
  for decl in semantic.test_declarations {
    let ignored = match decl.marker {
      @sem.TestMarker::IgnoreTest => true
      _ => false
    }
    let expect_fail = match decl.marker {
      @sem.TestMarker::ExpectFailureTest => true
      _ => false
    }
    output.push({
      package_name,
      name: decl.name,
      matched: test_name_matches(decl.name, filter),
      ignored,
      expect_fail,
      source_file: decl.meta.file,
      source_line: decl.meta.span.start.line,
      source_column: decl.meta.span.start.column,
      end_line: decl.meta.span.end.line,
      end_column: decl.meta.span.end.column,
    })
  }
}

///|
/// 构造只包含指定测试声明且去掉期望失败标记的语义输出，使测试体正常结束表示退出码为 0。
fn semantic_for_single_test(
  semantic : @sem.SemanticOutput,
  runtime_declarations : Array[@ast.TopItem],
  test_name : String,
) -> @sem.SemanticOutput {
  let package_node = semantic.typed_syntax_tree.package_node
  let items : Array[@ast.TopItem] = []
  for item in runtime_declarations {
    items.push(item)
  }
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Test(decl) =>
        if decl.name == test_name {
          let normalized : @ast.TestDecl = {
            ..decl,
            filter: { ignored: false, expects_failure: false },
          }
          items.push({
            kind: @ast.TopItemKind::Test(normalized),
            meta: item.meta,
          })
        }
      _ => items.push(item)
    }
  }
  {
    ..semantic,
    typed_syntax_tree: {
      ..semantic.typed_syntax_tree,
      package_node: { ..package_node, items },
    },
  }
}

///|
/// 计算单个测试可执行文件路径。
fn test_executable_path(
  project : @proj.SunProject,
  options : @driver.Options,
  package_name : String,
  index : Int,
) -> String {
  let profile = build_profile_name(options)
  let target = @pub.target_text(options.target)
  let extension = target_executable_extension(options.target)
  let base = @pub.path_join(
    @pub.path_join(@pub.path_join(project.root, "_build"), target),
    profile,
  )
  let file_name = @driver.safe_file_stem(package_name) + "_" + index.to_string() +
    "_test" + extension
  @pub.path_join(@pub.path_join(base, "test"), file_name)
}

///|
/// 编译单个测试记录为只执行该测试入口的可执行文件。
fn compile_single_test(
  project : @proj.SunProject,
  analyzed : @pipe.AnalyzedPackage,
  record : TestCaseRecord,
  runtime_module : @ir.Module,
  runtime_declarations : Array[@ast.TopItem],
  options : @driver.Options,
  target_params : @lower.TargetParams,
  index : Int,
) -> Result[String, Array[@pub.Diagnostic]] {
  let filtered = semantic_for_single_test(
    analyzed.semantic,
    runtime_declarations,
    record.name,
  )
  let lowered = match @lower.降级测试(
    filtered,
    target_params,
    @lower.default_lower_options(),
    [],
  ) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let merged = @ir.合并模块(runtime_module, lowered)
  let bytes = match @pipe.compile_ir_to_bytes(merged, options.target, options.opt_level) {
    Ok(value) => value
    Err(diagnostics) => return Err(diagnostics)
  }
  let path = test_executable_path(project, options, record.package_name, index)
  match @driver.write_binary_file(path, bytes) {
    Err(diag) => Err([diag])
    Ok(_) => Ok(path)
  }
}

///|
/// 序列化测试清单 JSON 文本。
fn render_test_manifest(
  records : Array[TestCaseRecord],
  executables : Array[String],
  exit_codes : Array[Int?],
  target : String,
  package_name : String,
  filters : Array[String],
  matched_count : Int,
  passed : Int,
  failed : Int,
  ignored_count : Int,
  total_exit : Int,
) -> String {
  let builder = StringBuilder()
  builder.write_string("{\n")
  builder.write_string("  \"schemaVersion\": \"1\",\n")
  builder.write_string("  \"target\": \"" + @pub.json_escape_text(target) + "\",\n")
  builder.write_string("  \"package\": \"" + @pub.json_escape_text(package_name) + "\",\n")
  builder.write_string("  \"filters\": [")
  for index, filter in filters {
    if index > 0 {
      builder.write_string(", ")
    }
    builder.write_string("\"" + @pub.json_escape_text(filter) + "\"")
  }
  builder.write_string("],\n")
  builder.write_string("  \"tests\": [\n")
  for index, record in records {
    if index > 0 {
      builder.write_string(",\n")
    }
    let exit_json = match exit_codes[index] {
      Some(value) => value.to_string()
      None => "null"
    }
    builder.write_string(
      "    {\"name\": \"" + @pub.json_escape_text(record.name) +
      "\", \"package\": \"" + @pub.json_escape_text(record.package_name) +
      "\", \"source\": {\"file\": \"" + @pub.json_escape_text(record.source_file) +
      "\", \"line\": " + record.source_line.to_string() +
      ", \"column\": " + record.source_column.to_string() +
      ", \"endLine\": " + record.end_line.to_string() +
      ", \"endColumn\": " + record.end_column.to_string() +
      "}, \"matched\": " + (if record.matched { "true" } else { "false" }) +
      ", \"ignored\": " + (if record.ignored { "true" } else { "false" }) +
      ", \"expectFail\": " + (if record.expect_fail { "true" } else { "false" }) +
      ", \"runEntry\": {\"order\": " + index.to_string() +
      ", \"symbol\": \"" + @pub.json_escape_text("测试入口:" + record.name) +
      "\", \"target\": \"" + @pub.json_escape_text(target) +
      "\", \"executable\": \"" + @pub.json_escape_text(executables[index]) +
      "\", \"arguments\": [\"--test\", \"" + @pub.json_escape_text(record.name) +
      "\"]}, \"exitCode\": " + exit_json + "}",
    )
  }
  builder.write_string("\n  ],\n")
  let filtered_count = records.length() - matched_count
  builder.write_string(
    "  \"summary\": {\"total\": " + records.length().to_string() +
    ", \"matched\": " + matched_count.to_string() +
    ", \"passed\": " + passed.to_string() +
    ", \"failed\": " + failed.to_string() +
    ", \"ignored\": " + ignored_count.to_string() +
    ", \"filtered\": " + filtered_count.to_string() +
    ", \"exitCode\": " + total_exit.to_string() + "}\n}\n",
  )
  builder.to_string()
}

///|
/// 执行 `test`：发现并编译匹配测试，逐个运行、汇总并写出测试清单。
pub fn handle_test(options : @driver.Options) -> CommandOutcome {
  let project = match @proj.load_current_project() {
    Ok(value) => value
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  let selected = match prepare_selected(project, options) {
    Ok(value) => value
    Err(diagnostics) => return finalize_outcome(
      { exit_code: 0, diagnostics, stdout_text: "" }, Map([]),
    )
  }
  let test_options = if selected.length() > 0 {
    effective_options(options, selected[0].1)
  } else {
    options
  }
  match sync_lock(project, test_options) {
    Ok(_) => ()
    Err(diag) => return finalize_outcome(failure_outcome(diag), Map([]))
  }
  match @pipe.ensure_supported_target(test_options.target) {
    Err(diagnostics) =>
      return finalize_outcome(
        { exit_code: 0, diagnostics, stdout_text: "" },
        Map([]),
      )
    Ok(_) => ()
  }
  let contents : Map[String, String] = Map([])
  let bindings : Map[String, @iface.LoadedModuleBinding] = Map([])
  let analyzed_all : Array[@pipe.AnalyzedPackage] = []
  let diagnostics : Array[@pub.Diagnostic] = []
  for pkg in project.packages {
    match @pipe.analyze_project_package(project.root, pkg, bindings, contents) {
      Err(items) =>
        for item in items {
          diagnostics.push(item)
        }
      Ok(item) => {
        match @iface.load_interface_summary(item.semantic.interface_summary) {
          Ok(binding) => bindings[pkg.package_name] = binding
          Err(items) =>
            for error in items {
              diagnostics.push(error)
            }
        }
        analyzed_all.push(item)
      }
    }
  }
  if diagnostics.length() > 0 {
    return finalize_outcome(
      { exit_code: 0, diagnostics, stdout_text: "" },
      contents,
    )
  }
  let selected_modules : Array[String] = []
  for (module, _) in selected {
    selected_modules.push(module.manifest.name)
  }
  let records : Array[TestCaseRecord] = []
  for item in analyzed_all {
    let mut belongs = false
    for name in selected_modules {
      if name == item.spec.module_name {
        belongs = true
      }
    }
    if !belongs {
      continue
    }
    collect_test_records(
      item.spec.package_name,
      item.semantic,
      test_options.test_filter,
      records,
    )
  }
  let matched_records : Array[TestCaseRecord] = []
  for record in records {
    if record.matched {
      matched_records.push(record)
    }
  }
  let mut has_active = false
  for record in matched_records {
    if !record.ignored {
      has_active = true
    }
  }
  let mut runtime_module : @ir.Module? = None
  let mut runtime_declarations : Array[@ast.TopItem] = []
  if has_active {
    let target_params = @pipe.target_params_for(
      test_options.target,
      test_options.debug_info || build_profile_name(options) == "debug",
    )
    let (module, declarations) = match @pipe.compile_runtime_for_target(
      test_options.target,
      target_params,
    ) {
      Ok(value) => value
      Err(items) =>
        return finalize_outcome(
          { exit_code: 0, diagnostics: items, stdout_text: "" },
          contents,
        )
    }
    runtime_module = Some(module)
    runtime_declarations = declarations
  }
  let executables : Array[String] = []
  let exit_codes : Array[Int?] = []
  for index, record in records {
    executables.push(
      test_executable_path(project, options, record.package_name, index),
    )
    exit_codes.push(None)
  }
  let output_builder = StringBuilder()
  let mut passed = 0
  let mut failed = 0
  let mut ignored_count = 0
  for index, record in records {
    if !record.matched {
      continue
    }
    if record.ignored {
      ignored_count = ignored_count + 1
      output_builder.write_string("忽略：" + record.name + "\n")
      continue
    }
    let analyzed = match find_analyzed_package(analyzed_all, record.package_name) {
      Some(value) => value
      None => {
        failed = failed + 1
        output_builder.write_string("失败：" + record.name + "（未找到测试所属包）\n")
        continue
      }
    }
    let runtime_mod = match runtime_module {
      Some(value) => value
      None => abort("测试运行时模块缺失")
    }
    let target_params = @pipe.target_params_for(
      test_options.target,
      test_options.debug_info || build_profile_name(options) == "debug",
    )
    let compiled_path = match compile_single_test(
      project,
      analyzed,
      record,
      runtime_mod,
      runtime_declarations,
      options,
      target_params,
      index,
    ) {
      Ok(path) => path
      Err(items) =>
        return finalize_outcome(
          {
            exit_code: 0,
            diagnostics: items,
            stdout_text: output_builder.to_string(),
          },
          contents,
        )
    }
    executables[index] = compiled_path
    let exit_code = @pipe.run_host_process(compiled_path, ["--test", record.name])
    exit_codes[index] = Some(exit_code)
    let ok = if record.expect_fail {
      exit_code != 0
    } else {
      exit_code == 0
    }
    if ok {
      passed = passed + 1
      output_builder.write_string("通过：" + record.name + "\n")
    } else {
      failed = failed + 1
      output_builder.write_string("失败：" + record.name + "\n")
    }
  }
  let matched_count = matched_records.length()
  let filtered_count = records.length() - matched_count
  let exit_code = if failed > 0 { 1 } else { 0 }
  output_builder.write_string(
    "测试汇总：总计 " + records.length().to_string() +
    "，匹配 " + matched_count.to_string() +
    "，通过 " + passed.to_string() +
    "，失败 " + failed.to_string() +
    "，忽略 " + ignored_count.to_string() +
    "，过滤 " + filtered_count.to_string() +
    "，退出码 " + exit_code.to_string() + "。\n",
  )
  let filters = match test_options.test_filter {
    Some(value) => [value]
    None => []
  }
  let package_label = if project.packages.length() == 1 {
    project.packages[0].package_name
  } else {
    project.module_name
  }
  let manifest_text = render_test_manifest(
    records,
    executables,
    exit_codes,
    @pub.target_text(test_options.target),
    package_label,
    filters,
    matched_count,
    passed,
    failed,
    ignored_count,
    exit_code,
  )
  let manifest_path = @pub.path_join(
    @pub.path_join(
      @pub.path_join(@pub.path_join(project.root, "_build"), @pub.target_text(test_options.target)),
      build_profile_name(options),
    ),
    "test_manifest.json",
  )
  match @driver.write_text_file(manifest_path, manifest_text) {
    Err(diag) => return finalize_outcome(failure_outcome(diag), contents)
    Ok(_) => ()
  }
  finalize_outcome(
    {
      exit_code,
      diagnostics: [],
      stdout_text: output_builder.to_string(),
    },
    contents,
  )
}
