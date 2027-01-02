fn LowerCtx::lower_entry_function(
  self : LowerCtx,
  stmts : Array[@sem.Stmt],
) -> @ir.FunctionId {
  let mut name = "程序入口"
  if self.module.find_function(name).is_valid() {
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

fn LowerCtx::lower_test_function(self : LowerCtx, decl : @sem.TestDecl) -> String {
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
  items : Array[@sem.TopItem],
  filters : Array[String],
) -> Array[@sem.Stmt] {
  let entry : Array[@sem.Stmt] = []
  for item in items {
    match item.kind {
      @sem.TopItemKind::Test(decl) => {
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

///|
/// 解析 `using` 声明指向的包路径；声明里保存的是别名或包路径。
fn LowerCtx::resolve_using_target(
  self : LowerCtx,
  package_alias : String?,
  path : String,
) -> String? {
  let alias = match package_alias {
    Some(found) => found
    None => path
  }
  match self.lookup_package_alias(alias) {
    Some(found) => Some(found)
    None => if path.contains("/") {
      Some(path)
    } else {
      None
    }
  }
}

///|
/// 为 `using` 再导出的值符号生成本包转发函数：消费包按再导出键请求实现时，
/// 本包模块提供同名符号，函数体转发到声明包符号（链接阶段改写为真实调用）。
fn LowerCtx::lower_value_reexports(
  self : LowerCtx,
  items : Array[@sem.TopItem],
) -> Array[@sem.Stmt] {
  let init_calls : Array[@sem.Stmt] = []
  for item in items {
    match item.kind {
      @sem.TopItemKind::Using(decl) =>
        match self.resolve_using_target(decl.package_alias, decl.path) {
        Some(target) => {
          for name in decl.values {
            let canonical = target + "::" + name
            if self.find_sig(name) is None {
              match self.linked_signatures.get(canonical) {
                Some(linked) =>
                  self.lower_value_reexport_wrapper(name, canonical, linked, item.meta)
                None => ()
              }
            }
            if self.find_sig(name) is None && self.globals.get(name) is None {
              match self.linked_values.get(canonical) {
                Some(value_decl) =>
                  match self.lower_value_reexport_global(
                    name, canonical, value_decl, item.meta,
                  ) {
                    Some(init_stmt) => init_calls.push(init_stmt)
                    None => ()
                  }
                None => ()
              }
            }
          }
        }
        None => ()
      }
      _ => ()
    }
  }
  init_calls
}

///|
/// 为再导出的值生成本包别名全局与初始化函数，返回入口处的初始化调用。
fn LowerCtx::lower_value_reexport_global(
  self : LowerCtx,
  name : String,
  canonical : String,
  value_decl : @sem.LinkedValueSignature,
  meta : @sem.NodeMeta,
) -> @sem.Stmt? {
  let ty = self.semantic_ty_to_ir(value_decl.ty)
  let global : @ir.Global = {
    name,
    ty,
    // 别名全局由本包初始化函数写入；对消费包只读。
    mutable: true,
    root: @ir.is_managed(ty),
    has_init: false,
    init_int: 0L,
    line: 0,
    col: 0,
  }
  ignore(self.module.add_global(global))
  self.globals[name] = ty
  let init_name = self.fresh("__再导出_" + name)
  let b = new_func_builder(init_name, "sunlot_" + init_name, @ir.CInternal)
  b.set_return_type(@ir.TUnit)
  let (value, value_ty) = self.lower_linked_value(b, canonical, value_decl, meta)
  let coerced = lower_coerce(self, b, value, value_ty, ty, meta)
  if coerced.to_int() >= 0 {
    b.emit(instr_set_global(self.module.find_global(name), coerced))
  }
  b.emit(instr_return_unit())
  let index = self.module.add_function(b.finish())
  let callee : @sem.Expr = { kind: @sem.ExprKind::Var(init_name), meta }
  let call : @sem.CallExpr = {
    callee,
    args: [],
    arg_labels: [],
    arg_optionals: [],
    style: @sem.CallStyle::Direct,
    type_args: [],
    meta,
  }
  let expr : @sem.Expr = { kind: @sem.ExprKind::Call(call), meta }
  let init_sig : LowerSig = {
    name: init_name,
    index,
    params: [],
    ret: @ir.TUnit,
    fallible: false,
    errors: [],
    is_external: false,
    external_index: -1,
    is_syscall: false,
    param_specs: [],
  }
  self.funcs[init_name] = init_sig
  Some({ kind: @sem.StmtKind::Evaluate(expr), meta })
}

///|
/// 生成单个再导出值的转发函数；函数名保持再导出名，供跨包按再导出键链接。
fn LowerCtx::lower_value_reexport_wrapper(
  self : LowerCtx,
  name : String,
  canonical : String,
  linked : @sem.LinkedFunctionSignature,
  meta : @sem.NodeMeta,
) -> Unit {
  let ret_ir = self.semantic_ty_to_ir(linked.ret)
  let error_ids = self.semantic_error_type_ids(linked.errors)
  let ir_ret = if linked.fallible {
    @ir.TErrorResult(ret_ir, error_ids)
  } else {
    ret_ir
  }
  let params : Array[Ty] = []
  for param_ty in linked.params {
    params.push(self.semantic_ty_to_ir(param_ty))
  }
  let stub = { ..new_function(name, "sunlot_" + name, @ir.CInternal), ret_ty: ir_ret, error_types: error_ids }
  for i in 0..<params.length() {
    stub.params.push({ name: "参数" + i.to_string(), slot: i, ty: params[i] })
  }
  let index = self.module.add_function(stub)
  let b = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
  b.set_return_type(ir_ret)
  let values : Array[@ir.ValueId] = []
  let tys : Array[Ty] = []
  for i in 0..<params.length() {
    let slot = b.add_param("参数" + i.to_string(), params[i])
    let value = b.new_value(params[i])
    b.emit(instr_slot_read(value, slot))
    values.push(value)
    tys.push(params[i])
  }
  let (result, result_ty) = self.call_linked_values(
    b, canonical, linked, values, tys, ret_ir, meta,
  )
  if ty_equal(ir_ret, @ir.TUnit) {
    b.emit(instr_return_unit())
  } else {
    let out = lower_coerce(self, b, result, result_ty, ir_ret, meta)
    b.emit(instr_return(out))
  }
  let finished = { ..b.finish(), error_types: error_ids }
  self.module.replace_function(index, finished)
}

///|
/// 构造降级实际处理的顶层声明序列：运行库声明在前，测试选择按契约规范化。
fn lowering_package_items(input : @sem.LoweringInput) -> Array[@sem.TopItem] {
  let package_node = input.semantic.typed_syntax_tree.package_node
  let items : Array[@sem.TopItem] = []
  for item in input.runtime_declarations {
    items.push(item)
  }
  for item in package_node.items {
    match input.selected_test {
      Some(name) => match item.kind {
        @sem.TopItemKind::Test(decl) =>
          if decl.name == name {
            let normalized : @sem.TestDecl = {
              ..decl,
              filter: { ignored: false, expects_failure: false },
            }
            items.push({
              kind: @sem.TopItemKind::Test(normalized),
              meta: item.meta,
            })
          }
        _ => items.push(item)
      }
      None => items.push(item)
    }
  }
  items
}

fn lower_semantic_output(
  input : @sem.LoweringInput,
  target_params : TargetParams,
  options : LowerOptions,
  for_test : Bool,
  filters : Array[String],
) -> Result[Module, Array[@pub.Diagnostic]] {
  let semantic_output = input.semantic
  let layout = @ir.target_layout_from_params(
    target_params.pointer_width,
    target_params.stack_align,
  )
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
  let module = new_module_with_layout(module_name, layout)
  let current_package = if semantic_output.interface_summary.package_path.length() > 0 {
    semantic_output.interface_summary.package_path
  } else {
    semantic_output.typed_syntax_tree.package_name
  }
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
  // 各包的导入别名表：单态化切到声明包后，包引用要按声明包的别名表解析。
  // 调用方显式传入的优先，其余从本次语义输出的包作用域补齐。
  let all_package_aliases : Map[String, Map[String, String]] =
    input.all_package_aliases
  for pkg in semantic_output.symbol_table.packages.keys() {
    if all_package_aliases.get(pkg) is None {
      match semantic_output.symbol_table.package_scope(pkg) {
        Some(scope) => {
          let aliases : Map[String, String] = Map([])
          for alias in scope.imports.keys() {
            if scope.imports.get(alias) is Some(target) {
              aliases[alias] = target
            }
          }
          all_package_aliases[pkg] = aliases
        }
        None => ()
      }
    }
  }
  let ctx = new_lower_ctx(module, package_node.meta.file, package_aliases, package_member_aliases)
  ctx.arch = target_params.arch
  ctx.current_package_path = current_package
  ctx.all_package_aliases = all_package_aliases
  ctx.assertions_enabled = options.assertions_enabled
  ctx.instrument_frames = options.instrument_frames
  ctx.honor_intrinsic = options.honor_intrinsic
  ctx.exit_code_limit = target_params.exit_code_limit
  for item in input.runtime_declarations {
    match item.kind {
      @sem.TopItemKind::Function(decl) => ctx.runtime_names[decl.name] = true
      _ => ()
    }
  }
  for key in input.linked_signatures.keys() {
    if input.linked_signatures.get(key) is Some(value) {
      ctx.linked_signatures[key] = value
    }
  }
  for key in input.linked_values.keys() {
    if input.linked_values.get(key) is Some(value) {
      ctx.linked_values[key] = value
    }
  }
  for key in input.generic_sources.keys() {
    if input.generic_sources.get(key) is Some(value) {
      ctx.generic_sources[key] = value
    }
  }
  // 特质缺省方法体按 `特质名::方法名` 登记，供具体类型未覆写时单态化。
  for key in ctx.generic_sources.keys() {
    match ctx.generic_sources.get(key) {
      Some(item) => match item.kind {
        @sem.TopItemKind::Impl(impl_decl) => {
          let is_default = match impl_decl.for_type.kind {
            @sem.TypeKind::Named(name, None, []) => name == "Self"
            _ => false
          }
          if is_default {
            let trait_name = match impl_decl.trait_type {
              Some(type_expr) => match type_expr.kind {
                @sem.TypeKind::Named(name, _, _) => name
                _ => ""
              }
              None => ""
            }
            if trait_name.length() > 0 {
              for method in impl_decl.methods {
                ctx.trait_default_sources[trait_name + "::" + method.name] = key
              }
            }
          }
        }
        _ => ()
      }
      None => ()
    }
  }
  for key in input.imported_types.keys() {
    if input.imported_types.get(key) is Some(value) {
      // 本包自身类型由 collect_types 建立布局，不能再作为导入类型重复建布局。
      if ctx.current_package_path.length() > 0 &&
        @pub.text_starts_with(key, ctx.current_package_path + "::") {
        continue
      }
      ctx.imported_types[key] = value
    }
  }
  for pkg, scope in semantic_output.symbol_table.packages {
    for local_name, symbol in scope.symbols {
      let is_type = match symbol.kind {
        @sem.SymbolKind::StructType | @sem.SymbolKind::EnumType |
        @sem.SymbolKind::ErrorType | @sem.SymbolKind::TypeAlias |
        @sem.SymbolKind::RefinedType => true
        _ => false
      }
      if is_type {
        let local_key = pkg + "::" + local_name
        let canonical = symbol.pkg + "::" + symbol.name
        if local_key != canonical &&
          ctx.imported_types.get(canonical) is Some(_) {
          ctx.type_reexports[local_key] = canonical
        }
      } else {
        // `pub using` 再导出的值符号：本地键指向声明包符号，链接时按声明包键请求实现。
        // 同一本地键在不同作用域可能先登记为自身（再导出包持有），此处以声明包为准。
        let is_value = match symbol.kind {
          @sem.SymbolKind::Function | @sem.SymbolKind::GlobalVariable(_) |
          @sem.SymbolKind::Constant => true
          _ => false
        }
        if is_value {
          let local_key = pkg + "::" + local_name
          let canonical = symbol.pkg + "::" + symbol.name
          if local_key != canonical && symbol.pkg.length() > 0 {
            ctx.value_reexports[local_key] = canonical
          }
        }
      }
    }
  }
  for key in input.required_link_symbols.keys() {
    if input.required_link_symbols.get(key) is Some(value) {
      ctx.required_link_symbols[key] = value
    }
  }
  let items = lowering_package_items(input)
  ctx.populate_trait_names(semantic_output)
  ctx.collect_types(items)
  ctx.populate_checked_types(semantic_output)
  ctx.populate_shared_checked_declarations(input.shared_checked_declarations)
  // 抽象核心类型（StringBuilder/Hasher/Iter…）的字段布局从接口摘要的 `types`
  // （含 `fields`）登记。字段读取按 `struct_name_of` 的返回名查找，该名在
  // `struct_ids` 未登记该类型时回落到布局全名，因此短名与全名两个键都要登记。
  for summary in semantic_output.interface_summary.types {
    let full_name = semantic_output.interface_summary.package_path + "::" +
      summary.symbol_name
    if summary.fields.length() == 0 ||
      ctx.struct_fields.get(full_name) is Some(_) {
      continue
    }
    let names : Array[String] = []
    let tys : Array[Ty] = []
    for f in summary.fields {
      names.push(f.name)
      tys.push(ctx.semantic_ty_to_ir(f.ty))
    }
    if ctx.struct_fields.get(summary.symbol_name) is None {
      ctx.struct_fields[summary.symbol_name] = names
      ctx.struct_field_types[summary.symbol_name] = tys
    }
    if ctx.struct_fields.get(summary.name) is None {
      ctx.struct_fields[summary.name] = names
      ctx.struct_field_types[summary.name] = tys
    }
    ctx.struct_fields[full_name] = names
    ctx.struct_field_types[full_name] = tys
  }
  let entry_stmts = ctx.collect_globals_and_entry(items)
  let normal_funcs = ctx.collect_functions(items)
  for stmt in ctx.lower_value_reexports(items) {
    entry_stmts.push(stmt)
  }
  for (decl, sig) in ctx.collect_refined_types(items) {
    ctx.lower_refined_function(decl, sig)
  }
  for decl in normal_funcs {
    match ctx.find_sig(decl.name) {
      Some(sig) => ctx.lower_function_impl(decl, sig)
      None => ()
    }
  }
  if for_test {
    for test_stmt in ctx.collect_test_entry_stmts(items, filters) {
      entry_stmts.push(test_stmt)
    }
  }
  let entry_index = ctx.lower_entry_function(entry_stmts)
  let finished_module : Module = ctx.module.with_entry(entry_index)
  if ctx.diagnostics.length() > 0 {
    return Err(ctx.diagnostics)
  }
  let validation = @verify.校验(finished_module)
  if !validation.通过 {
    return Err(validation.诊断列表)
  }
  Ok(finished_module)
}

/// 降级输入契约转成自研中间表示模块。
pub fn 降级(
  input : @sem.LoweringInput,
  target_params : TargetParams,
  options : LowerOptions,
) -> Result[Module, Array[@pub.Diagnostic]] {
  lower_semantic_output(input, target_params, options, false, [])
}

/// 测试目标降级：除普通函数外，把匹配的测试声明降级为测试入口函数并接入程序入口。
pub fn 降级测试(
  input : @sem.LoweringInput,
  target_params : TargetParams,
  options : LowerOptions,
  filters : Array[String],
) -> Result[Module, Array[@pub.Diagnostic]] {
  lower_semantic_output(input, target_params, options, true, filters)
}

///|
/// 外部源码包函数的外部函数链接项名称前缀。
fn 外部函数链接项名称(key : String) -> String {
  "__外部链接:" + key
}

///|
/// 判断类型是否为泛型占位错误结果。
fn is_generic_error_result(ty : Ty) -> Bool {
  match ty {
    @ir.TErrorResult(@ir.TRawPtr, errors) => errors.length() == 0
    _ => false
  }
}

///|
/// 把函数内的泛型占位错误结果替换为调用点确定的错误结果类型。
fn specialize_error_result_function(
  func : @ir.Function,
  target_ty : Ty,
) -> @ir.Function {
  let remap = fn(ty : Ty) -> Ty {
    if is_generic_error_result(ty) {
      target_ty
    } else {
      ty
    }
  }
  let params : Array[@ir.Param] = []
  for param in func.params {
    params.push({ ..param, ty: remap(param.ty) })
  }
  let slots : Array[@ir.Slot] = []
  for slot in func.slots {
    slots.push({ ..slot, ty: remap(slot.ty), root: @ir.is_managed(remap(slot.ty)) })
  }
  let values : Array[Ty] = []
  for ty in func.values {
    values.push(remap(ty))
  }
  {
    ..func,
    params,
    slots,
    values,
    ret_ty: target_ty,
  }
}

///|
/// 把外部函数链接项改写为对已编译源码包函数的真实调用。
fn link_external_stub(
  module : Module,
  stub_index : Int,
) -> Result[Unit, @pub.Diagnostic] {
  let stub = module.functions[stub_index]
  let prefix = "__外部链接:"
  if !@pub.text_starts_with(stub.name, prefix) {
    return Err(lower_diag("<链接>", 1, 1, "无法解析外部函数链接项名称「" + stub.name + "」。"))
  }
  let chars = stub.name.to_array()
  let instance_key = String::from_array(chars[prefix.length():chars.length()])
  let key = link_stub_target_key(instance_key)
  let actual_index = module.find_function(key)
  if !actual_index.is_valid() {
    return Err(
      lower_diag("<链接>", 1, 1, "外部函数「" + key + "」没有对应的源码编译实现。"),
    )
  }
  let mut actual = module.functions[actual_index.to_int()]
  let target_is_result = match stub.ret_ty {
    @ir.TErrorResult(_, _) => true
    _ => false
  }
  if target_is_result && is_generic_error_result(actual.ret_ty) {
    actual = specialize_error_result_function(actual, stub.ret_ty)
    module.replace_function(actual_index, actual)
  }
  if !ty_equal(actual.ret_ty, stub.ret_ty) {
    return Err(
      lower_diag(
        "<链接>",
        1,
        1,
        "外部函数「" + key + "」的返回类型与调用点不一致。",
      ),
    )
  }
  let values : Array[Ty] = []
  let instrs : Array[@ir.Instr] = []
  let args : Array[@ir.ValueId] = []
  for param in stub.params {
    let value = values.length()
    values.push(param.ty)
    instrs.push(@ir.instr_slot_read(value, param.slot))
    args.push(value)
  }
  let result = if ty_equal(stub.ret_ty, @ir.TUnit) {
    -1
  } else {
    let value = values.length()
    values.push(actual.ret_ty)
    value
  }
  let is_fallible = match stub.ret_ty {
    @ir.TErrorResult(_, _) => true
    _ => false
  }
  if is_fallible {
    instrs.push(@ir.instr_call_fallible(actual_index, args, result))
  } else {
    instrs.push(@ir.instr_call(actual_index, args, result))
  }
  if ty_equal(stub.ret_ty, @ir.TUnit) {
    instrs.push(@ir.instr_return_unit())
  } else {
    instrs.push(@ir.instr_return(result))
  }
  let linked = {
    ..stub,
    values,
    blocks: [{ id: 0, label: "入口", params: [], instrs }],
    safepoints: [],
    cleanups: [],
    error_types: actual.error_types,
    frame_size: 0,
  }
  module.replace_function(@ir.FunctionId::from_int(stub_index), linked)
  Ok(())
}

///|
/// 从外部函数链接项键中剥离调用点实例签名，得到源码符号名。
fn link_stub_target_key(key : String) -> String {
  let chars = key.to_array()
  for index, ch in chars {
    if ch == '@' {
      return String::from_array(chars[0:index])
    }
  }
  key
}

///|
/// 取外部函数链接项键中的包路径。
fn link_key_package(key : String) -> String {
  let target = link_stub_target_key(key)
  let chars = target.to_array()
  let mut split_index = -1
  for index, ch in chars {
    if ch == ':' && split_index < 0 {
      split_index = index
    }
  }
  if split_index <= 0 {
    target
  } else {
    String::from_array(chars[0:split_index])
  }
}

///|
/// 列出外部函数链接项实际请求且当前模块尚未提供的源码符号名。
pub fn 缺失链接符号(module : Module) -> Array[String] {
  let symbols : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let prefix = "__外部链接:"
  for func in module.functions {
    if @pub.text_starts_with(func.name, prefix) {
      let chars = func.name.to_array()
      let instance_key = String::from_array(chars[prefix.length():chars.length()])
      let key = link_stub_target_key(instance_key)
      if module.find_function(key) < 0 && seen.get(key) is None {
        seen[key] = true
        symbols.push(key)
      }
    }
  }
  symbols
}

///|
/// 把缺失链接符号列表转换为按当前包筛选所需源码符号的集合，供降级按需生成。
pub fn 缺失链接包(module : Module) -> Array[String] {
  let packages : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let prefix = "__外部链接:"
  let value_prefix = "__外部取值:"
  for func in module.functions {
    if @pub.text_starts_with(func.name, prefix) {
      let chars = func.name.to_array()
      let instance_key = String::from_array(chars[prefix.length():chars.length()])
      let key = link_stub_target_key(instance_key)
      if module.find_function(key) < 0 {
        let package_path = link_key_package(instance_key)
        if seen.get(package_path) is None {
          seen[package_path] = true
          packages.push(package_path)
        }
      }
    } else if @pub.text_starts_with(func.name, value_prefix) {
      let chars = func.name.to_array()
      let key = String::from_array(chars[value_prefix.length():chars.length()])
      if module.find_global(key) < 0 {
        let package_path = link_key_package(key)
        if seen.get(package_path) is None {
          seen[package_path] = true
          packages.push(package_path)
        }
      }
    }
  }
  packages
}

///|
/// 把取值外部函数链接项改写为读取已编译源码包全局值。
fn link_external_value_stub(
  module : Module,
  stub_index : Int,
) -> Result[Unit, @pub.Diagnostic] {
  let stub = module.functions[stub_index]
  let prefix = "__外部取值:"
  if !@pub.text_starts_with(stub.name, prefix) {
    return Err(lower_diag("<链接>", 1, 1, "无法解析外部取值链接项名称「" + stub.name + "」。"))
  }
  let chars = stub.name.to_array()
  let key = String::from_array(chars[prefix.length():chars.length()])
  let global_index = module.find_global(key)
  if global_index < 0 {
    return Err(
      lower_diag("<链接>", 1, 1, "外部值「" + key + "」没有对应的源码编译全局。"),
    )
  }
  let values : Array[Ty] = []
  let instrs : Array[@ir.Instr] = []
  if ty_equal(stub.ret_ty, @ir.TUnit) {
    instrs.push(@ir.instr_return_unit())
  } else {
    let value = values.length()
    values.push(stub.ret_ty)
    instrs.push(@ir.instr_get_global(value, global_index))
    instrs.push(@ir.instr_return(value))
  }
  let linked = {
    ..stub,
    values,
    blocks: [{ id: 0, label: "入口", params: [], instrs }],
    safepoints: [],
    cleanups: [],
    frame_size: 0,
  }
  module.replace_function(@ir.FunctionId::from_int(stub_index), linked)
  Ok(())
}

///|
/// 合并后链接全部外部源码包函数与取值外部函数链接项；缺少实现时返回显式诊断。
pub fn 链接外部调用(
  module : Module,
) -> Result[Module, Array[@pub.Diagnostic]] {
  let diagnostics : Array[@pub.Diagnostic] = []
  for index, func in module.functions {
    if @pub.text_starts_with(func.name, "__外部取值:") {
      match link_external_value_stub(module, index) {
        Ok(_) => ()
        Err(diag) => diagnostics.push(diag)
      }
    } else if @pub.text_starts_with(func.name, "__外部链接:") {
      match link_external_stub(module, index) {
        Ok(_) => ()
        Err(diag) => diagnostics.push(diag)
      }
    }
  }
  if diagnostics.length() > 0 {
    Err(diagnostics)
  } else {
    Ok(module)
  }
}
