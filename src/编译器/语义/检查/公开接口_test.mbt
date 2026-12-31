// SunLot 语义层 · 职责：公开分析入口、接口摘要过滤与导出加载往返测试。

///|
/// 构造测试用公开列表项。
fn api_public_list(names : Array[String], meta : @ast.NodeMeta) -> @ast.TopItem {
  @ast.TopItem::{ kind: @ast.TopItemKind::PublicList(names), meta: meta }
}

///|
/// 构造测试用导入项。
fn api_import_item(path : String, alias : String?, meta : @ast.NodeMeta) -> @ast.TopItem {
  @ast.TopItem::{
    kind: @ast.TopItemKind::Import(@ast.ImportDecl::{
      path: path,
      package_alias: alias,
      member_aliases: [],
      kind: @ast.ImportKind::Normal,
      meta: meta,
    }),
    meta: meta,
  }
}

///|
/// 构造测试用公开错误类型。
fn api_error_type(
  name : String,
  variants : Array[@ast.EnumVariantDecl],
  visibility : @ast.Visibility,
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  @ast.TopItem::{
    kind: @ast.TopItemKind::ErrorType(@ast.EnumDecl::{
      name: name,
      type_params: [],
      variants: variants,
      visibility: visibility,
      derives: [],
      is_error: true,
      meta: meta,
    }),
    meta: meta,
  }
}

///|
/// 构造测试用特质声明。
fn api_trait_decl(
  name : String,
  methods : Array[@ast.MethodSig],
  visibility : @ast.Visibility,
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  @ast.TopItem::{
    kind: @ast.TopItemKind::Trait(@ast.TraitDecl::{
      name: name,
      type_params: [],
      super_traits: [],
      methods: methods,
      visibility: visibility,
      meta: meta,
    }),
    meta: meta,
  }
}

///|
/// 构造测试用实现声明。
fn api_impl_decl(
  trait_name : String,
  trait_args : Array[@ast.TypeExpr],
  for_type : @ast.TypeExpr,
  methods : Array[@ast.FunctionDecl],
  meta : @ast.NodeMeta,
) -> @ast.TopItem {
  @ast.TopItem::{
    kind: @ast.TopItemKind::Impl(@ast.ImplDecl::{
      type_params: [],
      trait_type: Some(type_named_args(trait_name, trait_args, meta)),
      for_type: for_type,
      methods: methods,
      meta: meta,
    }),
    meta: meta,
  }
}

///|
/// 构造测试用包节点。
fn api_package_node(
  name : String,
  items : Array[@ast.TopItem],
  meta : @ast.NodeMeta,
) -> @ast.PackageNode {
  @ast.PackageNode::{ name: Some(name), items: items, meta: meta }
}

///|
/// 构造测试用模块节点。
fn api_module_node(
  name : String,
  packages : Array[@ast.PackageNode],
  meta : @ast.NodeMeta,
) -> @ast.ModuleNode {
  @ast.ModuleNode::{ name: Some(name), packages: packages, meta: meta }
}

///|
/// 判断接口摘要是否包含指定符号名称的函数。
fn api_has_function(summary : InterfaceSummary, symbol_name : String) -> Bool {
  let mut found = false
  for lower in summary.functions {
    if lower.symbol_name == symbol_name {
      found = true
    }
  }
  found
}

///|
/// 判断接口摘要是否包含指定符号名称的类型。
fn api_has_type(summary : InterfaceSummary, symbol_name : String) -> Bool {
  let mut found = false
  for lower in summary.types {
    if lower.symbol_name == symbol_name {
      found = true
    }
  }
  found
}

///|
/// 判断接口摘要是否包含指定符号名称的错误类型。
fn api_has_error_type(summary : InterfaceSummary, symbol_name : String) -> Bool {
  let mut found = false
  for lower in summary.error_types {
    if lower.symbol_name == symbol_name {
      found = true
    }
  }
  found
}

///|
/// 查找接口摘要中的公开函数。
fn api_find_function(
  summary : InterfaceSummary,
  symbol_name : String,
) -> InterfaceFunctionSummary? {
  let mut found : InterfaceFunctionSummary? = None
  for lower in summary.functions {
    if lower.symbol_name == symbol_name {
      found = Some(lower)
    }
  }
  found
}

///|
/// 查找接口摘要中的公开类型。
fn api_find_type(
  summary : InterfaceSummary,
  symbol_name : String,
) -> InterfaceTypeSummary? {
  let mut found : InterfaceTypeSummary? = None
  for lower in summary.types {
    if lower.symbol_name == symbol_name {
      found = Some(lower)
    }
  }
  found
}

///|
/// 判断字段摘要列表是否包含指定字段。
fn api_has_field(fields : Array[InterfaceFieldSummary], name : String) -> Bool {
  let mut found = false
  for field in fields {
    if field.name == name {
      found = true
    }
  }
  found
}

test "语义公开入口分析并过滤接口摘要" {
  let meta = sun_meta(1)
  let public_fn = fn_top(
    "公开函数",
    @ast.FunctionKind::Normal,
    [],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_int(1, meta)), meta)], meta)),
    @ast.Visibility::Public,
    None,
    meta,
  )
  let private_fn = fn_top(
    "私有函数",
    @ast.FunctionKind::Normal,
    [],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_int(2, meta)), meta)], meta)),
    @ast.Visibility::Private,
    None,
    meta,
  )
  let promoted_fn = fn_top(
    "提升函数",
    @ast.FunctionKind::Normal,
    [],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_int(3, meta)), meta)], meta)),
    @ast.Visibility::Private,
    None,
    meta,
  )
  let generic_fn = fn_decl_node(
    "恒等",
    [type_param("元素", meta)],
    [param("值", "元素", meta)],
    Some(type_named("元素", meta)),
    Some(block([stmt_return(Some(expr_var("值", meta)), meta)], meta)),
    None,
    meta,
  )
  let fallible_fn = fn_decl_node(
    "可能失败",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_int(4, meta)), meta)], meta)),
    Some(@ast.EffectSpec::RaiseTypes([type_named("错误", meta)])),
    meta,
  )
  let public_value = top_stmt(
    stmt_const(
      "公开常量",
      type_named("整数", meta),
      expr_int(9, meta),
      meta,
    ),
    meta,
  )
  let public_struct = struct_top(
    "公开记录",
    [field_decl("值", "整数", false, meta)],
    @ast.Visibility::PublicAll,
    meta,
  )
  let private_struct = struct_top(
    "私有记录",
    [field_decl("值", "整数", false, meta)],
    @ast.Visibility::Private,
    meta,
  )
  let error_type = api_error_type(
    "计算错误",
    [variant_tuple("除零", [type_named("文本", meta)], meta)],
    @ast.Visibility::Public,
    meta,
  )
  let trait_item = api_trait_decl(
    "可呈现",
    [
      @ast.MethodSig::{
        name: "呈现",
        type_params: [],
        params: [
          @ast.Param::{
            name: "自身",
            pattern: None,
            type_expr: Some(type_self(meta)),
            is_mut: false,
            kind: @ast.ParamKind::Positional,
            label: None,
            default_value: None,
            meta: meta,
          },
        ],
        return_type: Some(type_named("文本", meta)),
        effect: None,
        meta: meta,
      },
    ],
    @ast.Visibility::Public,
    meta,
  )
  let box_struct = struct_top(
    "盒子",
    [field_decl("值", "整数", false, meta)],
    @ast.Visibility::PublicAll,
    meta,
  )
  let impl_method = @ast.FunctionDecl::{
    autofill_labels: [],
    name: "呈现",
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params: [
      @ast.Param::{
        name: "自身",
        pattern: None,
        type_expr: Some(type_self(meta)),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    return_type: Some(type_named("文本", meta)),
    body: Some(block([stmt_return(Some(expr_text("盒子", meta)), meta)], meta)),
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    meta: meta,
  }
  let impl_item = api_impl_decl(
    "可呈现",
    [],
    type_named("盒子", meta),
    [impl_method],
    meta,
  )
  let module_init = @ast.TopItem::{
    kind: @ast.TopItemKind::ModuleInit(block(
      [stmt_display([expr_int(1, meta)], meta)],
      meta,
    )),
    meta: meta,
  }
  let items = [
    api_public_list(["提升函数"], meta),
    public_fn,
    private_fn,
    promoted_fn,
    generic_fn,
    fallible_fn,
    public_value,
    public_struct,
    private_struct,
    error_type,
    trait_item,
    box_struct,
    impl_item,
    module_init,
  ]
  let package_node = api_package_node("主包", items, meta)
  let builtin = builtin_type_rules()
  let result = analyze_package_parts(package_node, "示例", "主包", [], builtin)
  let output = match result {
    Ok(found) => found
    Err(diagnostics) => abort(
      "预期语义分析通过，实际错误：" + diagnostics[0].code + " " +
      diagnostics[0].message,
    )
  }
  assert_eq(output.success, true)
  assert_eq(output.diagnostics.length(), 0)
  assert_eq(output.builtin_rules.length(), builtin.length())
  assert_eq(output.type_table.length() > 0, true)
  assert_eq(output.typed_syntax_tree.package_name, "示例/主包")
  assert_eq(output.symbol_table.has_package("示例/主包"), true)
  let summary = output.interface_summary
  assert_eq(summary.module_name, "示例")
  assert_eq(summary.package_name, "主包")
  assert_eq(summary.package_path, "示例/主包")
  assert_eq(summary.interface_version, "2")
  assert_eq(summary.digest.length() > 0, true)
  assert_eq(api_has_function(summary, "公开函数"), true)
  assert_eq(api_has_function(summary, "私有函数"), false)
  assert_eq(api_has_function(summary, "提升函数"), true)
  assert_eq(api_has_function(summary, "恒等"), true)
  match api_find_function(summary, "恒等") {
    Some(generic_summary) => assert_eq(generic_summary.type_params.length(), 1)
    None => abort("接口摘要缺少泛型函数")
  }
  match api_find_function(summary, "可能失败") {
    Some(fallible_summary) => {
      assert_eq(fallible_summary.error_effects.length(), 1)
      assert_eq(type_text(fallible_summary.error_effects[0]), "错误")
    }
    None => abort("接口摘要缺少错误效应函数")
  }
  assert_eq(summary.values.length(), 1)
  assert_eq(summary.values[0].name, "公开常量")
  assert_eq(api_has_type(summary, "T公开记录"), true)
  assert_eq(api_has_type(summary, "T私有记录"), false)
  assert_eq(api_has_error_type(summary, "T计算错误"), true)
  assert_eq(summary.traits.length(), 1)
  assert_eq(summary.impls.length(), 1)
  match api_find_type(summary, "T公开记录") {
    Some(record) => assert_eq(api_has_field(record.fields, "值"), true)
    None => abort("接口摘要缺少公开记录")
  }
  let bodies = output.checked_declarations
  assert_eq(bodies.functions.length() > 0, true)
  assert_eq(bodies.module_inits.length(), 1)
  assert_eq(bodies.module_inits[0].node_ids.length() > 0, true)
  match bodies.find_node(bodies.module_inits[0].root_node_id) {
    Some(node) => assert_eq(node.block is Some(_), true)
    None => abort("缺少模块初始化根节点")
  }
  assert_eq(bodies.top_level.length() > 0, true)
  match bodies.function_body("公开函数") {
    Some(fn_body) => {
      assert_eq(fn_body.node_ids.length() > 0, true)
      match bodies.find_node(fn_body.root_node_id) {
        Some(root) => assert_eq(root.kind, "函数体")
        None => abort("缺少函数根节点")
      }
      let mut has_literal = false
      for id in fn_body.node_ids {
        match bodies.find_node(id) {
          Some(node) => if node.kind == "字面量" && type_text(node.ty) == "整数" {
            has_literal = true
          }
          None => abort("函数节点索引缺失")
        }
      }
      assert_eq(has_literal, true)
    }
    None => abort("缺少已检查函数体")
  }
}

test "跨包私有符号访问报告可见性诊断" {
  let meta = sun_meta(1)
  let private_fn = fn_top(
    "隐藏",
    @ast.FunctionKind::Normal,
    [],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(expr_int(1, meta)), meta)], meta)),
    @ast.Visibility::Private,
    None,
    meta,
  )
  let library = api_package_node("库", [private_fn], meta)
  let dependency = api_module_node("依赖", [library], meta)
  let call_hidden = fn_decl_node(
    "调用隐藏",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(block(
      [stmt_return(Some(expr_call("库::隐藏", [], meta)), meta)],
      meta,
    )),
    None,
    meta,
  )
  let current = api_package_node(
    "使用",
    [api_import_item("依赖/库", None, meta), call_hidden],
    meta,
  )
  match analyze_package_parts(
    current, "主包", "使用", [dependency], builtin_type_rules(),
  ) {
    Ok(_) => abort("预期私有符号访问失败")
    Err(diagnostics) => {
      assert_eq(diagnostics.length() > 0, true)
      assert_eq(diagnostics[0].code, SE_VISIBILITY)
    }
  }
}

fn api_qualified_type(
  name : String,
  alias : String,
  meta : @ast.NodeMeta,
) -> @ast.TypeExpr {
  @ast.TypeExpr::{
    kind: @ast.TypeKind::Named(name, Some(alias), []),
    meta: meta,
  }
}

test "接口摘要导出加载与跨包类型检查往返" {
  let meta = sun_meta(1)
  let point_struct = struct_top(
    "点",
    [
      field_decl("横", "整数", false, meta),
      field_decl("纵", "整数", false, meta),
    ],
    @ast.Visibility::PublicAll,
    meta,
  )
  let get_x = fn_top(
    "取横",
    @ast.FunctionKind::Normal,
    [param("点值", "点", meta)],
    Some(type_named("整数", meta)),
    Some(
      block(
        [stmt_return(Some(expr_member(expr_var("点值", meta), "横", meta)), meta)],
        meta,
      ),
    ),
    @ast.Visibility::Public,
    None,
    meta,
  )
  let library = api_package_node("库", [point_struct, get_x], meta)
  let first_result = analyze_package_parts(
    library, "依赖", "库", [], builtin_type_rules(),
  )
  let first_output = match first_result {
    Ok(found) => found
    Err(diagnostics) => abort(
      "依赖包分析失败：" + diagnostics[0].code + " " + diagnostics[0].message,
    )
  }
  let summary = first_output.interface_summary
  let summary_text = interface_summary_to_text(summary)
  assert_eq(summary_text.length() > 0, true)
  let parsed_summary = match interface_summary_from_text(summary_text) {
    Ok(parsed) => parsed
    Err(diagnostics) => abort(
      "接口摘要解析失败：" + diagnostics[0].code + " " + diagnostics[0].message,
    )
  }
  assert_eq(parsed_summary.package_path, "依赖/库")
  assert_eq(parsed_summary.digest, summary.digest)
  assert_eq(parsed_summary.functions.length(), summary.functions.length())
  assert_eq(parsed_summary.types.length(), summary.types.length())
  assert_eq(interface_summary_to_text(parsed_summary), summary_text)
  let binding = match load_interface_summary_text(summary_text) {
    Ok(loaded) => loaded
    Err(diagnostics) => abort(
      "接口摘要模块加载失败：" + diagnostics[0].code + " " + diagnostics[0].message,
    )
  }
  let structure_binding = match load_interface_summary(parsed_summary) {
    Ok(loaded) => loaded
    Err(diagnostics) => abort(
      "结构加载接口摘要失败：" + diagnostics[0].code + " " + diagnostics[0].message,
    )
  }
  assert_eq(structure_binding.package_path, "依赖/库")
  let loaded_modules = loaded_modules_from_interfaces([binding])
  let point_type = api_qualified_type("点", "库", meta)
  let read_x = fn_decl_node(
    "读横",
    [],
    [
      @ast.Param::{
        name: "点值",
        pattern: None,
        type_expr: Some(point_type),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("整数", meta)),
    Some(
      block(
        [stmt_return(Some(expr_member(expr_var("点值", meta), "横", meta)), meta)],
        meta,
      ),
    ),
    None,
    meta,
  )
  let call_get_x = fn_decl_node(
    "调用取横",
    [],
    [
      @ast.Param::{
        name: "点值",
        pattern: None,
        type_expr: Some(point_type),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("整数", meta)),
    Some(
      block(
        [stmt_return(Some(expr_call("库::取横", [expr_var("点值", meta)], meta)), meta)],
        meta,
      ),
    ),
    None,
    meta,
  )
  let current = api_package_node(
    "使用",
    [
      api_import_item("依赖/库", None, meta),
      read_x,
      call_get_x,
    ],
    meta,
  )
  let current_result = analyze_package_parts(
    current, "主包", "使用", loaded_modules, builtin_type_rules(),
  )
  let current_output = match current_result {
    Ok(found) => found
    Err(diagnostics) => abort(
      "跨包类型检查失败：" + diagnostics[0].code + " " + diagnostics[0].message,
    )
  }
  assert_eq(output_has_function(current_output.interface_summary, "读横"), true)
  assert_eq(output_has_function(current_output.interface_summary, "调用取横"), true)
  match current_output.checked_declarations.function_body("读横") {
    Some(fn_body) => {
      let mut found_member = false
      let mut found_local_ref = false
      for id in fn_body.node_ids {
        match current_output.checked_declarations.find_node(id) {
          Some(node) => {
            if node.kind == "成员访问" && type_text(node.ty) == "整数" &&
              node.expression is Some(_) {
              found_member = true
            }
            match node.symbol {
              Some(symbol) => if symbol.symbol_name == "点值" && symbol.local {
                found_local_ref = true
              }
              None => ()
            }
          }
          None => abort("跨包函数节点缺失")
        }
      }
      assert_eq(found_member, true)
      assert_eq(found_local_ref, true)
    }
    None => abort("缺少跨包已检查函数体")
  }
  match current_output.checked_declarations.function_body("调用取横") {
    Some(fn_body) => {
      let mut found_call_ref = false
      for id in fn_body.node_ids {
        match current_output.checked_declarations.find_node(id) {
          Some(node) => match node.symbol {
            Some(symbol) => if symbol.display_name == "取横" &&
              symbol.package_name == "依赖/库" {
              found_call_ref = true
            }
            None => ()
          }
          None => abort("跨包调用节点缺失")
        }
      }
      assert_eq(found_call_ref, true)
    }
    None => abort("缺少跨包调用函数体")
  }
  match interface_summary_from_text("bad-summary") {
    Ok(_) => abort("非法接口摘要文本应加载失败")
    Err(diagnostics) => {
      assert_eq(diagnostics.length() > 0, true)
      assert_eq(diagnostics[0].code, SE_MODULE_ERROR)
    }
  }
}

///|
/// 判断接口摘要是否包含指定函数。
fn output_has_function(summary : InterfaceSummary, name : String) -> Bool {
  let mut found = false
  for item in summary.functions {
    if item.name == name {
      found = true
    }
  }
  found
}

test "包限定特质方法调用按特质静态派发" {
  let meta = sun_meta(1)
  let call_expr = @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: expr_member(
        expr_member(expr_package_ref("库", meta), "可读特质", meta),
        "读取",
        meta,
      ),
      args: [expr_int(1, meta)],
      arg_labels: [None],
      arg_optionals: [],
      style: @ast.CallStyle::Direct,
      type_args: [],
      meta: meta,
    }),
    meta,
  )
  let reader = fn_decl_node(
    "调用读取",
    [],
    [],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(call_expr), meta)], meta)),
    None,
    meta,
  )
  let read_fn = @ast.FunctionDecl::{
    autofill_labels: [],
    name: "读取",
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params: [
      @ast.Param::{
        name: "自身",
        pattern: None,
        type_expr: Some(type_self(meta)),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    return_type: Some(type_named("整数", meta)),
    body: Some(block([stmt_return(Some(expr_int(2, meta)), meta)], meta)),
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    meta: meta,
  }
  let impl_read = api_impl_decl(
    "可读特质", [], type_named("整数", meta), [read_fn], meta,
  )
  let trait_decl = api_trait_decl(
    "可读特质",
    [
      @ast.MethodSig::{
        name: "读取",
        type_params: [],
        params: [
          @ast.Param::{
            name: "自身",
            pattern: None,
            type_expr: Some(type_self(meta)),
            is_mut: false,
            kind: @ast.ParamKind::Positional,
            label: None,
            default_value: None,
            meta: meta,
          },
        ],
        return_type: Some(type_named("整数", meta)),
        effect: None,
        meta: meta,
      },
    ],
    @ast.Visibility::Public,
    meta,
  )
  let library = api_package_node("库", [trait_decl, impl_read], meta)
  let dependency = api_module_node("依赖", [library], meta)
  let current = api_package_node(
    "使用",
    [
      @ast.TopItem::{
        kind: @ast.TopItemKind::Import(@ast.ImportDecl::{
          path: "依赖/库",
          package_alias: Some("库"),
          member_aliases: [],
          kind: @ast.ImportKind::Normal,
          meta: meta,
        }),
        meta: meta,
      },
      reader,
    ],
    meta,
  )
  let output = match analyze_package_parts(
    current, "主包", "使用", [dependency], builtin_type_rules(),
  ) {
    Ok(found) => found
    Err(diagnostics) => abort(
      "包限定特质方法调用检查失败：" + diagnostics[0].code + " " +
      diagnostics[0].message,
    )
  }
  match output.checked_declarations.function_body("调用读取") {
    Some(fn_body) => {
      let mut resolved_trait = false
      for id in fn_body.node_ids {
        match output.checked_declarations.find_node(id) {
          Some(node) => match node.call_resolution() {
            Some(resolution) => if resolution.trait_dispatch &&
              resolution.trait_method_name == Some("读取") &&
              @pub.text_starts_with(resolution.callee_symbol_key, "依赖/库::") &&
              resolution.trait_id.map(id => id.pkg) == Some("依赖/库") &&
              resolution.trait_id.map(id => id.name) == Some("T可读特质") {
              resolved_trait = true
            }
            None => ()
          }
          None => abort("包限定特质调用节点缺失")
        }
      }
      assert_eq(resolved_trait, true)
    }
    None => abort("缺少包限定特质调用函数体")
  }
}

fn expr_package_ref(alias : String, meta : @ast.NodeMeta) -> @ast.Expr {
  @ast.expr(@ast.ExprKind::PackageRef(alias), meta)
}

test "接口摘要跨包实现方法采用规范符号键并记录派发元数据" {
  let meta = sun_meta(1)
  let point_struct = struct_top(
    "点",
    [
      field_decl("横", "整数", false, meta),
      field_decl("纵", "整数", false, meta),
    ],
    @ast.Visibility::PublicAll,
    meta,
  )
  let impl_method = @ast.FunctionDecl::{
    autofill_labels: [],
    name: "取横",
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params: [
      @ast.Param::{
        name: "自身",
        pattern: None,
        type_expr: Some(type_named("点", meta)),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    return_type: Some(type_named("整数", meta)),
    body: Some(block(
      [stmt_return(Some(expr_member(expr_var("自身", meta), "横", meta)), meta)],
      meta,
    )),
    visibility: @ast.Visibility::Public,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    meta: meta,
  }
  let inherent_impl = @ast.TopItem::{
    kind: @ast.TopItemKind::Impl(@ast.ImplDecl::{
      type_params: [],
      trait_type: None,
      for_type: type_named("点", meta),
      methods: [impl_method],
      meta: meta,
    }),
    meta: meta,
  }
  let library = api_package_node("库", [point_struct, inherent_impl], meta)
  let first_output = match analyze_package_parts(
    library, "依赖", "库", [], builtin_type_rules(),
  ) {
    Ok(found) => found
    Err(diagnostics) => abort(
      "依赖包分析失败：" + diagnostics[0].code + " " + diagnostics[0].message,
    )
  }
  let binding = match load_interface_summary(first_output.interface_summary) {
    Ok(loaded) => loaded
    Err(diagnostics) => abort(
      "接口摘要模块加载失败：" + diagnostics[0].code + " " + diagnostics[0].message,
    )
  }
  let loaded_modules = loaded_modules_from_interfaces([binding])
  let point_type = api_qualified_type("点", "库", meta)
  let method_call_expr = @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: expr_member(expr_var("点值", meta), "取横", meta),
      args: [],
      arg_labels: [],
      arg_optionals: [],
      style: @ast.CallStyle::Direct,
      type_args: [],
      meta: meta,
    }),
    meta,
  )
  let static_call_expr = @ast.expr(
    @ast.ExprKind::Call(@ast.CallExpr::{
      callee: expr_member(
        expr_member(expr_package_ref("库", meta), "点", meta),
        "取横",
        meta,
      ),
      args: [expr_var("点值", meta)],
      arg_labels: [None],
      arg_optionals: [],
      style: @ast.CallStyle::Direct,
      type_args: [],
      meta: meta,
    }),
    meta,
  )
  let method_caller = fn_decl_node(
    "调用取横",
    [],
    [
      @ast.Param::{
        name: "点值",
        pattern: None,
        type_expr: Some(point_type),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(method_call_expr), meta)], meta)),
    None,
    meta,
  )
  let static_caller = fn_decl_node(
    "静态调用取横",
    [],
    [
      @ast.Param::{
        name: "点值",
        pattern: None,
        type_expr: Some(point_type),
        is_mut: false,
        kind: @ast.ParamKind::Positional,
        label: None,
        default_value: None,
        meta: meta,
      },
    ],
    Some(type_named("整数", meta)),
    Some(block([stmt_return(Some(static_call_expr), meta)], meta)),
    None,
    meta,
  )
  let current = api_package_node(
    "使用",
    [
      api_import_item("依赖/库", Some("库"), meta),
      method_caller,
      static_caller,
    ],
    meta,
  )
  let output = match analyze_package_parts(
    current, "主包", "使用", loaded_modules, builtin_type_rules(),
  ) {
    Ok(found) => found
    Err(diagnostics) => abort(
      "跨包实现方法检查失败：" + diagnostics[0].code + " " +
      diagnostics[0].message,
    )
  }
  let expected_key = "依赖/库::#impl:点::取横"
  let mut checked_method = false
  for id in match output.checked_declarations.function_body("调用取横") {
    Some(body) => body.node_ids
    None => abort("缺少调用取横函数体")
  } {
    match output.checked_declarations.find_node(id) {
      Some(node) => match node.call_resolution() {
        Some(resolution) => {
          assert_eq(resolution.callee_symbol_key, expected_key)
          assert_eq(resolution.impl_target, Some(expected_key))
          assert_eq(resolution.trait_dispatch, false)
          assert_eq(resolution.trait_method_name, Some("取横"))
          checked_method = true
        }
        None => ()
      }
      None => abort("调用取横节点缺失")
    }
  }
  assert_true(checked_method)
  let mut checked_method_target = false
  for id in match output.checked_declarations.function_body("调用取横") {
    Some(body) => body.node_ids
    None => abort("缺少调用取横函数体")
  } {
    match output.checked_declarations.find_node(id) {
      Some(node) => match node.field_resolution() {
        Some(resolution) if resolution.owner_kind == FieldOwnerMethod &&
          resolution.field_name == "取横" &&
          resolution.method_target == Some(expected_key) =>
          match resolution.owner_type_id {
            Some(owner) => if owner.display_name == "点" {
              checked_method_target = true
            }
            None => ()
          }
        _ => ()
      }
      None => ()
    }
  }
  assert_true(checked_method_target)
  let mut checked_static = false
  for id in match output.checked_declarations.function_body("静态调用取横") {
    Some(body) => body.node_ids
    None => abort("缺少静态调用取横函数体")
  } {
    match output.checked_declarations.find_node(id) {
      Some(node) => match node.call_resolution() {
        Some(resolution) if resolution.impl_target == Some(expected_key) &&
          resolution.callee_symbol_key == expected_key &&
          resolution.trait_dispatch == false &&
          resolution.trait_method_name == Some("取横") =>
          checked_static = true
        _ => ()
      }
      None => ()
    }
  }
  assert_true(checked_static)
}
