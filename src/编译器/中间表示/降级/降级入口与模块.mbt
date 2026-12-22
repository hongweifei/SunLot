fn LowerCtx::lower_entry_function(
  self : LowerCtx,
  stmts : Array[@ast.Stmt],
) -> Int {
  let mut name = "程序入口"
  if self.module.find_function(name) >= 0 {
    name = self.fresh("程序入口")
  }
  let b = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  b.set_return_type(ty_i32())
  let env : Array[LowerVar] = []
  self.lower_stmts_inner(b, env, stmts, [], 0)
  if !b.current_terminated() {
    let zero = b.new_value(ty_i32())
    b.emit(instr_const_int(zero, 0L))
    b.emit(instr_return(zero))
  }
  let idx = self.module.add_function(b.finish())
  let _ = idx
  idx
}


fn lower_test_manifest(
  semantic_output : @sem.SemanticOutput,
  target : String,
  package_name : String,
  filters : Array[String],
  executable : String,
) -> TestManifest {
  let entries : Array[TestManifestEntry] = []
  let mut order = 0
  let mut matched_count = 0
  let mut ignored_count = 0
  for test_decl in semantic_output.test_declarations {
    let matched = if filters.length() == 0 {
      true
    } else {
      let mut hit = false
      for filter in filters {
        if test_decl.name.contains(filter) {
          hit = true
        }
      }
      hit
    }
    let ignored = test_decl.marker == @sem.TestMarker::IgnoreTest
    let expect_fail = test_decl.marker == @sem.TestMarker::ExpectFailureTest
    if matched { matched_count = matched_count + 1 }
    if ignored { ignored_count = ignored_count + 1 }
    entries.push({
      name: test_decl.name,
      package_name,
      source: {
        file: test_decl.meta.file,
        line: test_decl.meta.span.start.line,
        column: test_decl.meta.span.start.column,
        end_line: test_decl.meta.span.end.line,
        end_column: test_decl.meta.span.end.column,
      },
      matched,
      ignored,
      expect_fail,
      run_entry: {
        order,
        symbol: "测试入口:" + test_decl.name,
        target,
        executable,
        arguments: ["--test", test_decl.name],
      },
      exit_code: None,
    })
    order = order + 1
  }
  let total = entries.length()
  {
    schema_version: "1",
    target,
    package_name,
    filters,
    tests: entries,
    summary: {
      total,
      matched: matched_count,
      passed: 0,
      failed: 0,
      ignored: ignored_count,
      filtered: total - matched_count,
      exit_code: 0,
    },
  }
}

/// 从语义输出生成内存中的TestManifest结构。
pub fn 生成测试清单(
  semantic_output : @sem.SemanticOutput,
  target : String,
  package_name : String,
  filters : Array[String],
  executable : String,
) -> TestManifest {
  lower_test_manifest(semantic_output, target, package_name, filters, executable)
}

fn json_escape(text : String) -> String {
  let out = StringBuilder::new()
  for ch in text.to_array() {
    if ch == '"' {
      out.write_string("\\\"")
    } else if ch == '\\' {
      out.write_string("\\\\")
    } else if ch == '\n' {
      out.write_string("\\n")
    } else if ch == '\r' {
      out.write_string("\\r")
    } else if ch == '\t' {
      out.write_string("\\t")
    } else {
      out.write_char(ch)
    }
  }
  out.to_string()
}

fn json_string(text : String) -> String {
  "\"" + json_escape(text) + "\""
}

fn json_string_array(values : Array[String]) -> String {
  let out = StringBuilder::new()
  out.write_char('[')
  for i in 0..<values.length() {
    if i > 0 { out.write_string(", ") }
    out.write_string(json_string(values[i]))
  }
  out.write_char(']')
  out.to_string()
}

/// 将TestManifest序列化为文档约定的 JSON 文本。
pub fn test_manifest_to_json(manifest : TestManifest) -> String {
  let out = StringBuilder::new()
  out.write_string("{\n")
  out.write_string("  \"schemaVersion\": " + json_string(manifest.schema_version) + ",\n")
  out.write_string("  \"target\": " + json_string(manifest.target) + ",\n")
  out.write_string("  \"package\": " + json_string(manifest.package_name) + ",\n")
  out.write_string("  \"filters\": " + json_string_array(manifest.filters) + ",\n")
  out.write_string("  \"tests\": [")
  for i in 0..<manifest.tests.length() {
    let test_item = manifest.tests[i]
    if i > 0 { out.write_string(",") }
    out.write_string("\n    {")
    out.write_string("\"name\": " + json_string(test_item.name) + ", ")
    out.write_string("\"package\": " + json_string(test_item.package_name) + ", ")
    out.write_string(
      "\"source\": {\"file\": " + json_string(test_item.source.file) +
      ", \"line\": " + test_item.source.line.to_string() +
      ", \"column\": " + test_item.source.column.to_string() +
      ", \"endLine\": " + test_item.source.end_line.to_string() +
      ", \"endColumn\": " + test_item.source.end_column.to_string() + "}, ",
    )
    out.write_string("\"matched\": " + (if test_item.matched { "true" } else { "false" }) + ", ")
    out.write_string("\"ignored\": " + (if test_item.ignored { "true" } else { "false" }) + ", ")
    out.write_string("\"expectFail\": " + (if test_item.expect_fail { "true" } else { "false" }) + ", ")
    out.write_string(
      "\"runEntry\": {\"order\": " + test_item.run_entry.order.to_string() +
      ", \"symbol\": " + json_string(test_item.run_entry.symbol) +
      ", \"target\": " + json_string(test_item.run_entry.target) +
      ", \"executable\": " + json_string(test_item.run_entry.executable) +
      ", \"arguments\": " + json_string_array(test_item.run_entry.arguments) + "}, ",
    )
    out.write_string("\"exitCode\": null}")
  }
  if manifest.tests.length() > 0 {
    out.write_string("\n  ")
  }
  out.write_string("],\n")
  out.write_string(
    "  \"summary\": {\"total\": " + manifest.summary.total.to_string() +
    ", \"matched\": " + manifest.summary.matched.to_string() +
    ", \"passed\": " + manifest.summary.passed.to_string() +
    ", \"failed\": " + manifest.summary.failed.to_string() +
    ", \"ignored\": " + manifest.summary.ignored.to_string() +
    ", \"filtered\": " + manifest.summary.filtered.to_string() +
    ", \"exitCode\": " + manifest.summary.exit_code.to_string() + "}\n",
  )
  out.write_string("}")
  out.to_string()
}

fn LowerCtx::lower_test_function(self : LowerCtx, decl : @ast.TestDecl) -> String {
  let fn_name = "测试入口:" + decl.name
  let tb = new_func_builder(fn_name, "sunlot_测试入口_" + decl.name, @ir.CInternal)
  tb.set_return_type(@ir.TUnit)
  let env : Array[LowerVar] = []
  self.lower_stmts_inner(tb, env, decl.body.stmts, [], 0)
  if !tb.current_terminated() {
    match decl.body.tail {
      Some(tail) => {
        let _ = self.lower_expr(tb, env, tail, None)
      }
      None => ()
    }
    if decl.filter.expects_failure {
      let one = tb.new_value(ty_i32())
      tb.emit(instr_const_int(one, 1L))
      let _ = self.runtime_call(tb, "退出", [one], @ir.TUnit, decl.meta)
    }
    tb.emit(instr_return_unit())
  }
  let idx = self.module.add_function(tb.finish())
  self.funcs[fn_name] = {
    name: fn_name,
    index: idx,
    params: [],
    ret: @ir.TUnit,
    fallible: false,
    errors: [],
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: [],
  }
  fn_name
}

fn LowerCtx::collect_test_entry_stmts(
  self : LowerCtx,
  items : Array[@ast.TopItem],
  filters : Array[String],
) -> Array[@ast.Stmt] {
  let entry : Array[@ast.Stmt] = []
  for item in items {
    match item.kind {
      @ast.TopItemKind::Test(decl) => {
        if decl.filter.ignored {
          continue
        }
        let mut matched = filters.length() == 0
        for filter in filters {
          if decl.name.contains(filter) {
            matched = true
          }
        }
        if !matched {
          continue
        }
        let fn_name = self.lower_test_function(decl)
        entry.push(entry_call_stmt(fn_name, decl.meta))
      }
      _ => ()
    }
  }
  entry
}

fn lower_semantic_output(
  semantic_output : @sem.SemanticOutput,
  target_params : TargetParams,
  options : LowerOptions,
  for_test : Bool,
  filters : Array[String],
) -> Result[Module, Array[@pub.Diagnostic]] {
  let _ = target_params
  let _ = options
  if !semantic_output.success {
    let diags = semantic_output.diagnostics
    if diags.length() > 0 {
      return Err(diags)
    }
    return Err([lower_diag("<降级>", 1, 1, "语义分析未成功，无法进入降级。")])
  }
  let package_node = semantic_output.typed_syntax_tree.package_node
  let module_name = if package_node.name is Some(n) && n.length() > 0 {
    n
  } else if semantic_output.typed_syntax_tree.package_name.length() > 0 {
    semantic_output.typed_syntax_tree.package_name
  } else {
    "主模块"
  }
  let module = new_module(module_name)
  let current_package = semantic_output.typed_syntax_tree.package_name
  let package_aliases : Map[String, String] = Map([])
  let package_member_aliases : Map[String, String] = Map([])
  match semantic_output.symbol_table.package_scope(current_package) {
    Some(scope) => {
      for alias in scope.imports.keys() {
        if scope.imports.get(alias) is Some(target) {
          package_aliases[alias] = target
        }
      }
      for key in scope.member_aliases.keys() {
        if scope.member_aliases.get(key) is Some(target) {
          package_member_aliases[key] = target
        }
      }
    }
    None => ()
  }
  let ctx = new_lower_ctx(module, package_node.meta.file, package_aliases, package_member_aliases)
  ctx.collect_types(package_node.items)
  ctx.populate_checked_types(semantic_output)
  let entry_stmts = ctx.collect_globals_and_entry(package_node.items)
  let normal_funcs = ctx.collect_functions(package_node.items)
  for decl in normal_funcs {
    match ctx.find_sig(decl.name) {
      Some(sig) => ctx.lower_function_impl(decl, sig)
      None => ()
    }
  }
  if for_test {
    for test_stmt in ctx.collect_test_entry_stmts(package_node.items, filters) {
      entry_stmts.push(test_stmt)
    }
  }
  let entry_index = ctx.lower_entry_function(entry_stmts)
  let finished_module : Module = { ..ctx.module, entry_func: entry_index }
  if ctx.diagnostics.length() > 0 {
    return Err(ctx.diagnostics)
  }
  let validation = @verify.校验(finished_module)
  if !validation.通过 {
    return Err(validation.诊断列表)
  }
  Ok(finished_module)
}

/// 语义输出降级为自研中间表示模块。
pub fn 降级(
  semantic_output : @sem.SemanticOutput,
  target_params : TargetParams,
  options : LowerOptions,
) -> Result[Module, Array[@pub.Diagnostic]] {
  lower_semantic_output(semantic_output, target_params, options, false, [])
}

/// 测试目标降级：除普通函数外，把匹配的测试声明降级为测试入口函数并接入程序入口。
pub fn 降级测试(
  semantic_output : @sem.SemanticOutput,
  target_params : TargetParams,
  options : LowerOptions,
  filters : Array[String],
) -> Result[Module, Array[@pub.Diagnostic]] {
  lower_semantic_output(semantic_output, target_params, options, true, filters)
}
