// SunLot 语义层 · 职责：符号表、作用域与名称解析测试。

fn node_meta(line : Int) -> @ast.NodeMeta {
  @ast.meta("示例.sun", @ast.SourceLang::SunLot, line, 1, line, 2)
}

fn mbt_meta(line : Int) -> @ast.NodeMeta {
  @ast.meta("示例.mbt", @ast.SourceLang::MoonBit, line, 1, line, 2)
}

fn empty_block(m : @ast.NodeMeta) -> @ast.Block {
  @ast.Block::{ stmts: [], tail: None, meta: m }
}

fn named_type(name : String, m : @ast.NodeMeta) -> @ast.TypeExpr {
  @ast.TypeExpr::{ kind: @ast.TypeKind::Named(name, None, []), meta: m }
}

fn unit_type(m : @ast.NodeMeta) -> @ast.TypeExpr {
  @ast.TypeExpr::{ kind: @ast.TypeKind::Unit, meta: m }
}

fn param_decl(name : String, m : @ast.NodeMeta) -> @ast.Param {
  @ast.Param::{
    name: name,
    pattern: None,
    type_expr: Some(named_type("整数", m)),
    is_mut: true,
    kind: @ast.ParamKind::Positional,
    label: None,
    default_value: None,
    meta: m,
  }
}

fn fn_item(
  name : String,
  visibility : @ast.Visibility,
  m : @ast.NodeMeta,
) -> @ast.TopItem {
  let decl = @ast.FunctionDecl::{
    autofill_labels: [],
    name: name,
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params: [],
    return_type: Some(unit_type(m)),
    body: Some(empty_block(m)),
    visibility: visibility,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    meta: m,
  }
  @ast.TopItem::{ kind: @ast.TopItemKind::Function(decl), meta: m }
}

fn struct_item(
  name : String,
  visibility : @ast.Visibility,
  m : @ast.NodeMeta,
) -> @ast.TopItem {
  let field = @ast.FieldDecl::{
    name: "姓名",
    type_expr: named_type("文本", m),
    is_mut: true,
    visibility: @ast.Visibility::Public,
    meta: m,
  }
  let decl = @ast.StructDecl::{
    name: name,
    type_params: [],
    fields: [field],
    visibility: visibility,
    derives: [],
    meta: m,
  }
  @ast.TopItem::{ kind: @ast.TopItemKind::Struct(decl), meta: m }
}

fn enum_item(
  name : String,
  visibility : @ast.Visibility,
  m : @ast.NodeMeta,
  variant_name : String,
) -> @ast.TopItem {
  let payload = @ast.EnumPayload::Record([
    @ast.FieldDecl::{
      name: "半径",
      type_expr: named_type("数值", m),
      is_mut: true,
      visibility: @ast.Visibility::Public,
      meta: m,
    },
  ])
  let variant = @ast.EnumVariantDecl::{
    name: variant_name,
    payload: payload,
    tag: None,
    meta: m,
  }
  let decl = @ast.EnumDecl::{
    name: name,
    type_params: [],
    variants: [variant],
    visibility: visibility,
    derives: [],
    is_error: false,
    meta: m,
  }
  @ast.TopItem::{ kind: @ast.TopItemKind::Enum(decl), meta: m }
}

fn trait_item(
  name : String,
  method_name : String,
  m : @ast.NodeMeta,
) -> @ast.TopItem {
  let sig = @ast.MethodSig::{
    name: method_name,
    type_params: [],
    params: [],
    return_type: Some(unit_type(m)),
    effect: None,
    meta: m,
  }
  let decl = @ast.TraitDecl::{
    name: name,
    type_params: [],
    super_traits: [],
    methods: [sig],
    visibility: @ast.Visibility::Public,
    meta: m,
  }
  @ast.TopItem::{ kind: @ast.TopItemKind::Trait(decl), meta: m }
}

fn import_item(
  path : String,
  alias : String?,
  members : Array[@ast.MemberAlias],
  m : @ast.NodeMeta,
) -> @ast.TopItem {
  let decl = @ast.ImportDecl::{
    path: path,
    package_alias: alias,
    member_aliases: members,
    kind: @ast.ImportKind::Normal,
    meta: m,
  }
  @ast.TopItem::{ kind: @ast.TopItemKind::Import(decl), meta: m }
}

fn package_node(
  name : String,
  items : Array[@ast.TopItem],
  m : @ast.NodeMeta,
) -> @ast.PackageNode {
  @ast.PackageNode::{ name: Some(name), items: items, meta: m }
}

fn module_node(
  name : String,
  packages : Array[@ast.PackageNode],
  m : @ast.NodeMeta,
) -> @ast.ModuleNode {
  @ast.ModuleNode::{ name: Some(name), packages: packages, meta: m }
}

fn table_of(modules : Array[@ast.ModuleNode]) -> SymbolTable {
  try {
    load_symbol_table(modules)
  } catch {
    SemanticError(diag) => {
      abort("预期加载成功，实际错误：" + diag.code + " " + diag.message)
    }
  }
}

fn expect_load_error(
  modules : Array[@ast.ModuleNode],
  code : String,
) -> Unit {
  let mut failed = false
  let mut message = ""
  try {
    let _ = load_symbol_table(modules)
  } catch {
    SemanticError(diag) => {
      failed = true
      message = diag.code
    }
  }
  if !failed {
    abort("预期加载错误 " + code + "，实际加载成功")
  }
  if message != code {
    abort("预期加载错误 " + code + "，实际为 " + message)
  }
}

test "统一名称映射规则" {
  assert_eq(map_type_name("人员"), "T人员")
  assert_eq(map_type_name("T人员"), "T人员")
  assert_eq(map_constructor_name("圆形"), "V圆形")
  assert_eq(map_constructor_name("V圆形"), "V圆形")
  assert_eq(map_constant_name("上限"), "K上限")
  assert_eq(map_type_param_name("元素"), "P元素")
  assert_eq(split_text("示例::主包", "::"), ["示例", "主包"])
  assert_eq(default_package_alias("moonbitlang/core/json"), "json")
}

test "作用域链定义查找与重复检测" {
  let stack = ScopeStack::new()
  let sym = make_symbol(
    "示例/包",
    "合计",
    "合计",
    SymbolKind::LocalVariable(true),
    @ast.Visibility::Public,
    node_meta(1),
    Some(Type::Int(IntType::{ signedness: IntSignedness::Signed, width: IntWidth::Bits32 })),
  )
  assert_eq(stack.define(sym), true)
  assert_eq(stack.define(sym), false)
  stack.push()
  assert_eq(stack.lookup("合计") is Some(_), true)
  assert_eq(stack.lookup_current("合计") is None, true)
  assert_eq(stack.depth(), 2)
  stack.pop()
  let found = stack.lookup("合计")
  assert_eq(found is Some(_), true)
  assert_eq(stack.lookup("不存在") is None, true)
}

test "同包与跨包名称解析及可见性" {
  let m1 = node_meta(1)
  let m2 = node_meta(2)
  let m3 = node_meta(3)
  let member = @ast.MemberAlias::{
    source_name: "显示",
    target_name: "show",
    meta: m3,
  }
  let pkg_a = package_node(
    "几何",
    [
      struct_item("人员", @ast.Visibility::PublicAll, m1),
      enum_item("形状", @ast.Visibility::PublicAll, m1, "圆形"),
      fn_item("求和", @ast.Visibility::Public, m1),
      fn_item("内部", @ast.Visibility::Private, m1),
      trait_item("可呈现", "呈现", m1),
    ],
    m1,
  )
  let pkg_b = package_node(
    "主包",
    [import_item("示例/几何", Some("几何库"), [member], m3)],
    m2,
  )
  let table = table_of([module_node("示例", [pkg_a, pkg_b], m1)])
  assert_eq(table.has_package("示例/几何"), true)
  assert_eq(table.topological_order(), ["示例/几何", "示例/主包"])
  assert_eq(table.resolve_package_alias("示例/主包", "几何库"), Some("示例/几何"))
  match table.resolve_type("示例/主包", "人员", Some("几何库")) {
    Found(symbol) => {
      assert_eq(symbol.name, "T人员")
      assert_eq(symbol.display_name, "人员")
    }
    _ => assert_eq("预期解析到 T人员", "")
  }
  match table.resolve_value("示例/主包", "求和", Some("几何库")) {
    Found(symbol) => assert_eq(symbol.name, "求和")
    _ => assert_eq("预期解析到求和", "")
  }
  match table.resolve_value("示例/主包", "内部", Some("几何库")) {
    Invisible(_) => ()
    _ => assert_eq("预期私有函数不可见", "")
  }
  match table.resolve_constructor("示例/主包", "圆形", Some("几何库")) {
    Found(ctor) => {
      assert_eq(ctor.name, "V圆形")
      assert_eq(ctor.enum_id.display_name, "形状")
    }
    _ => assert_eq("预期解析到构造子 V圆形", "")
  }
  match table.resolve_constructor("示例/几何", "圆形", None) {
    Found(ctor) => assert_eq(ctor.name, "V圆形")
    _ => assert_eq("预期同包解析到 V圆形", "")
  }
  match table.resolve_trait_method("示例/主包", "可呈现", Some("几何库"), "呈现") {
    Found(reference) => assert_eq(reference.name, "呈现")
    _ => assert_eq("预期解析到 trait 方法", "")
  }
  assert_eq(table.resolve_member_target("示例/主包", "几何库", "显示"), "show")
  assert_eq(table.resolve_member_target("示例/主包", "几何库", "姓名"), "姓名")
}

test "模块加载诊断：缺失包与循环依赖与映射冲突" {
  let m = node_meta(1)
  let missing = module_node(
    "示例",
    [package_node("主包", [import_item("示例/不存在", None, [], m)], m)],
    m,
  )
  expect_load_error([missing], SE_MODULE_ERROR)
  let a = package_node("甲", [import_item("示例/乙", None, [], m)], m)
  let b = package_node("乙", [import_item("示例/甲", None, [], m)], m)
  expect_load_error([module_node("示例", [a, b], m)], SE_CIRCULAR_IMPORT)
  let conflict = module_node(
    "示例",
    [
      package_node(
        "主包",
        [
          struct_item("人员", @ast.Visibility::PublicAll, node_meta(1)),
          struct_item("T人员", @ast.Visibility::PublicAll, mbt_meta(2)),
        ],
        m,
      ),
    ],
    m,
  )
  expect_load_error([conflict], SE_DUPLICATE_DEFINITION)
}

test "错误码分区与诊断文案规范" {
  assert_eq(SE_UNDEFINED_NAME, "SE1001")
  assert_eq(SE_DUPLICATE_DEFINITION, "SE1002")
  assert_eq(SE_BUILTIN_CONFLICT, "SE1003")
  assert_eq(SE_ALIAS_CONFLICT, "SE1004")
  assert_eq(SE_TYPE_MISMATCH, "SE2001")
  assert_eq(SE_ERROR_EFFECT, "SE2019")
  assert_eq(SE_MODULE_ERROR, "SE3001")
  assert_eq(SE_CIRCULAR_IMPORT, "SE3002")
  assert_eq(SE_VISIBILITY, "SE3003")
  let meta = node_meta(1)
  let type_diag = meta_diagnostic(meta, SE_TYPE_MISMATCH, "类型“甲”不匹配")
  assert_eq(type_diag.code, "SE2001")
  assert_eq(type_diag.message, "类型「甲」不匹配。")
  let visibility_diag = meta_diagnostic(meta, SE_MEMBER_ERROR, "名称“内部”不可见")
  assert_eq(visibility_diag.code, "SE3003")
  assert_eq(visibility_diag.message, "名称「内部」不可见。")
}
