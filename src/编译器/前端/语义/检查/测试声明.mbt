// SunLot 语义层 · 职责：测试声明归一化、检查与测试声明分析入口。

///|
/// 判断测试名称是否非空且包含至少一个非空白字符。
fn api_test_name_valid(name : String) -> Bool {
  if name.length() == 0 {
    false
  } else {
    let mut has_non_whitespace = false
    for ch in name.to_array() {
      if !ch.is_whitespace() {
        has_non_whitespace = true
      }
    }
    has_non_whitespace
  }
}

///|
/// 合并测试名称与显式过滤名，去重并保留测试名称。
fn api_test_filter_names(
  name : String,
  supplied : Array[String],
) -> Array[String] {
  let result : Array[String] = [name]
  for item in supplied {
    if item.length() > 0 {
      let mut exists = false
      for existing in result {
        if existing == item {
          exists = true
        }
      }
      if !exists {
        result.push(item)
      }
    }
  }
  result
}

///|
/// 从包语法树收集测试声明输入。
fn api_tests_from_package(
  package_node : @ast.PackageNode,
) -> Array[TestDeclarationInput] raise SemanticError {
  let result : Array[TestDeclarationInput] = []
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Test(decl) => {
        if decl.filter.ignored && decl.filter.expects_failure {
          raise SemanticError(
            meta_diagnostic(
              decl.meta, SE_DECLARATION,
              "测试声明“" + decl.name + "”不能同时标记忽略与期望失败",
            ),
          )
        }
        let marker = if decl.filter.ignored {
          TestMarker::IgnoreTest
        } else if decl.filter.expects_failure {
          ExpectFailureTest
        } else {
          NormalTest
        }
        result.push({
          name: decl.name,
          marker: marker,
          filter_names: [],
          body: decl.body,
          meta: decl.meta,
        })
      }
      _ => ()
    }
  }
  result
}

///|
/// 在已完成包检查的检查器上检查测试声明集合。
fn api_check_test_declarations(
  checker : Checker,
  full_pkg : String,
  tests : Array[TestDeclarationInput],
) -> Array[TestDeclarationSummary] raise SemanticError {
  let summaries : Array[TestDeclarationSummary] = []
  let seen_names : Map[String, Bool] = Map([])
  let saved_pkg = checker.current_pkg
  let saved_scopes = checker.scopes
  let saved_loop_depth = checker.loop_depth
  let saved_return = checker.current_return
  let saved_return_allowed = checker.current_return_allowed
  let saved_function_name = checker.current_function_name
  let saved_type_params = checker.current_type_params
  let saved_self_type = checker.current_self_type
  let saved_parent = checker.current_parent
  for item in tests {
    if !api_test_name_valid(item.name) {
      raise SemanticError(
        meta_diagnostic(
          item.meta, SE_DECLARATION,
          "测试声明名称不能为空，且必须包含至少一个非空白字符",
        ),
      )
    }
    match seen_names.get(item.name) {
      Some(_) => raise SemanticError(
        meta_diagnostic(
          item.meta, SE_DUPLICATE_DEFINITION,
          "同一包内测试名称“" + item.name + "”重复声明",
        ),
      )
      None => seen_names[item.name] = true
    }
    checker.current_pkg = full_pkg
    checker.scopes = ScopeStack::new()
    checker.loop_depth = 0
    checker.current_type_params = Map([])
    checker.current_self_type = None
    checker.current_return = Unit
    checker.current_return_allowed = [Unit, Result(Unit, Text)]
    checker.current_function_name = "测试“" + item.name + "”"
    checker.current_parent = None
    let root_node_id = checker.alloc_node_id()
    let start = checker.typed_nodes.length()
    checker.current_parent = Some(root_node_id)
    let body_info = checker.check_block(item.body, None)
    let body_ty = checker.subst.apply(body_info.ty)
    let mut accepted = match body_ty {
      Unit | Bottom => true
      _ => false
    }
    if !accepted {
      accepted = checker.subst.unify(
        body_ty,
        Result(Unit, Text),
      )
    }
    if !accepted {
      raise SemanticError(
        meta_diagnostic(
          item.body.meta, SE_TYPE_MISMATCH,
          "测试声明“" + item.name +
          "”的语句组返回值必须为空或成败值，实际为“" +
          type_text(checker.subst.apply(body_ty)) + "”",
        ),
      )
    }
    checker.record_typed_node(
      root_node_id,
      None,
      "测试体",
      checker.subst.apply(body_ty),
      body_info.effects,
      None,
      None,
      None,
      None,
      None,
      item.meta,
    )
    checker.current_parent = None
    let node_ids : Array[Int] = []
    for i in start..<checker.typed_nodes.length() {
      node_ids.push(checker.typed_nodes[i].node_id)
    }
    summaries.push({
      pkg: full_pkg,
      name: item.name,
      marker: item.marker,
      filter_names: api_test_filter_names(item.name, item.filter_names),
      body_type: checker.subst.apply(body_ty),
      effects: effect_types(checker, body_info.effects),
      root_node_id: root_node_id,
      node_ids: node_ids,
      meta: item.meta,
    })
  }
  checker.current_pkg = saved_pkg
  checker.scopes = saved_scopes
  checker.loop_depth = saved_loop_depth
  checker.current_return = saved_return
  checker.current_return_allowed = saved_return_allowed
  checker.current_function_name = saved_function_name
  checker.current_type_params = saved_type_params
  checker.current_self_type = saved_self_type
  checker.current_parent = saved_parent
  summaries
}

///|
/// 以位置参数形式分析单个包并检查测试声明集合。
pub fn analyze_package_parts_with_tests(
  package_node : @ast.PackageNode,
  module_name : String,
  package_name : String,
  loaded_modules : Array[@ast.ModuleNode],
  builtin_rules : Array[BuiltinTypeRule],
  tests : Array[TestDeclarationInput],
) -> Result[SemanticOutput, Array[@pub.Diagnostic]] {
  analyze_package_internal(
    package_analysis_input(
      package_node,
      module_name,
      package_name,
      loaded_modules,
      builtin_rules,
    ),
    tests,
  )
}
