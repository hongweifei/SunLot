/// 生态源码依赖图单元测试：空接口核心依赖与传递非核心依赖的确定性源码覆盖。

fn graph_test_binding(
  package_path : String,
  has_symbols : Bool,
) -> @iface.LoadedModuleBinding {
  let (module_name, _) = @driver.split_package_name(package_path)
  let package_name = @pub.path_last_segment(package_path)
  let values : Array[@sem.InterfaceValueSummary] = []
  if has_symbols {
    values.push({
      name: "标记",
      symbol_name: "标记",
      kind: "常量",
      ty: @sem.Type::Text,
      mutable: false,
      visibility: @ast.Visibility::Public,
      signature: "标记",
    })
  }
  let summary : @sem.InterfaceSummary = {
    module_name,
    package_name,
    package_path,
    interface_version: "2",
    dependencies: [],
    functions: [],
    values,
    types: [],
    error_types: [],
    traits: [],
    impls: [],
    digest: "fnv1a64-0",
  }
  match @iface.load_interface_summary(summary) {
    Ok(value) => value
    Err(diagnostics) => abort("构造测试接口绑定失败：" + diagnostics[0].message)
  }
}

///|
fn graph_test_node(
  path : String,
  has_source : Bool,
  dependencies : Array[String],
  binding : @iface.LoadedModuleBinding?,
) -> EcosystemDependencyNode {
  let files : Array[String] = []
  if has_source {
    files.push(path + "/lib.mbt")
  }
  let interface_file : String? = match binding {
    Some(_) => Some(path + "/pkg.generated.mbti")
    None => None
  }
  {
    path,
    info: {
      import_path: path,
      directory: path,
      interface_file,
      files,
      dependencies,
      imports: [],
      binding,
    },
  }
}

///|
test "生态源码编译集：缺失符号的核心依赖与传递非核心依赖纳入源码编译" {
  let nodes : Map[String, EcosystemDependencyNode] = Map([])
  let debug = graph_test_node(
    "moonbitlang/core/debug",
    true,
    [
      "moonbitlang/core/builtin",
      "moonbitlang/core/empty",
      "moonbitlang/core/full",
    ],
    Some(graph_test_binding("moonbitlang/core/debug", true)),
  )
  let empty = graph_test_node(
    "moonbitlang/core/empty",
    true,
    [],
    Some(graph_test_binding("moonbitlang/core/empty", false)),
  )
  let full = graph_test_node(
    "moonbitlang/core/full",
    true,
    [],
    Some(graph_test_binding("moonbitlang/core/full", true)),
  )
  let builtin = graph_test_node(
    "moonbitlang/core/builtin",
    true,
    [],
    Some(graph_test_binding("moonbitlang/core/builtin", true)),
  )
  let no_interface = graph_test_node(
    "moonbitlang/core/noiface",
    true,
    [],
    None,
  )
  for node in [debug, empty, full, builtin, no_interface] {
    nodes[node.path] = node
  }
  assert_true(
    dependency_requires_source(nodes, "moonbitlang/core/debug", "moonbitlang/core/empty", Map([])),
  )
  assert_true(
    dependency_requires_source(nodes, "moonbitlang/core/debug", "moonbitlang/core/noiface", Map([])),
  )
  assert_true(
    !dependency_requires_source(nodes, "moonbitlang/core/debug", "moonbitlang/core/full", Map([])),
  )
  // 直接依赖包把泛型函数再导出自某包时，该包必须进入源码编译集。
  let reexports : Map[String, Array[String]] = Map([
    ("moonbitlang/core/debug", ["moonbitlang/core/full"]),
  ])
  assert_true(
    dependency_requires_source(
      nodes, "moonbitlang/core/debug", "moonbitlang/core/full", reexports,
    ),
  )
  let direct : Map[String, Bool] = Map([
    ("moonbitlang/core/debug", true),
  ])
  let compiled = ecosystem_source_compile_set(
    nodes,
    ["moonbitlang/core/debug"],
    Map([]),
    direct,
    Map([]),
  )
  assert_true(compiled.get("moonbitlang/core/debug") is Some(_))
  assert_true(compiled.get("moonbitlang/core/empty") is Some(_))
  assert_true(compiled.get("moonbitlang/core/full") is None)
  assert_true(compiled.get("moonbitlang/core/builtin") is None)

  let app = graph_test_node(
    "moonbitlang/itest/app",
    true,
    ["moonbitlang/itest/lib"],
    Some(graph_test_binding("moonbitlang/itest/app", true)),
  )
  let lib = graph_test_node(
    "moonbitlang/itest/lib",
    true,
    [],
    Some(graph_test_binding("moonbitlang/itest/lib", true)),
  )
  let app_nodes : Map[String, EcosystemDependencyNode] = Map([])
  app_nodes[app.path] = app
  app_nodes[lib.path] = lib
  let transitive = ecosystem_source_compile_set(
    app_nodes,
    ["moonbitlang/itest/app"],
    Map([]),
    Map([("moonbitlang/itest/app", true)]),
    Map([]),
  )
  assert_true(transitive.get("moonbitlang/itest/app") is Some(_))
  assert_true(transitive.get("moonbitlang/itest/lib") is Some(_))
}

///|
test "生态源码：识别 #doc(hidden) 公开函数而忽略私有声明" {
  let hidden = "#doc(hidden)\npub fn try_fast(value : UInt64) -> Double {\n"
  assert_true(source_text_has_hidden_public_function(hidden))
  let annotated =
    "#doc(hidden)\n#deprecated\n/// 文档\npub fn try_fast(value : UInt64) -> Double {\n"
  assert_true(source_text_has_hidden_public_function(annotated))
  let public_without_marker = "pub fn try_fast(value : UInt64) -> Double {\n"
  assert_true(!source_text_has_hidden_public_function(public_without_marker))
  let private_after_marker = "#doc(hidden)\nfn try_fast(value : UInt64) -> Double {\n"
  assert_true(!source_text_has_hidden_public_function(private_after_marker))
  let value_after_marker = "#doc(hidden)\npub let flag : Bool = true\n"
  assert_true(!source_text_has_hidden_public_function(value_after_marker))
}

///|
test "生态源码依赖图：自依赖不影响拓扑顺序且依赖先于消费者" {
  let nodes : Map[String, EcosystemDependencyNode] = Map([])
  let builtin = graph_test_node(
    "moonbitlang/core/builtin",
    true,
    ["moonbitlang/core/builtin"],
    None,
  )
  let simd = graph_test_node(
    "moonbitlang/core/simd",
    true,
    ["moonbitlang/core/builtin"],
    None,
  )
  let json = graph_test_node(
    "moonbitlang/core/json",
    true,
    ["moonbitlang/core/simd"],
    None,
  )
  for node in [builtin, simd, json] {
    nodes[node.path] = node
  }
  let ordered = order_ecosystem_dependency_nodes(nodes)
  let mut builtin_index = -1
  let mut simd_index = -1
  let mut json_index = -1
  for index, node in ordered {
    if node.path == "moonbitlang/core/builtin" {
      builtin_index = index
    } else if node.path == "moonbitlang/core/simd" {
      simd_index = index
    } else if node.path == "moonbitlang/core/json" {
      json_index = index
    }
  }
  assert_true(
    builtin_index >= 0 && builtin_index < simd_index &&
      simd_index < json_index,
  )
}
