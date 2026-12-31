// SunLot 语义层 · 职责：语义输入、接口摘要、类型化语法树、已检查结果与测试声明公开数据结构。

///|
/// 接口摘要合成包标记名称，作为跳过外部接口声明体检查的包标记。
pub const SUNI_INTERFACE_PACKAGE_MARKER : String = "[[SUNLOT_SUNI_INTERFACE_PACKAGE]]"

///|
/// 语义分析输入：包节点、模块与包名、已加载模块表及内建规则表。
pub(all) struct PackageAnalysisInput {
  package_node : @ast.PackageNode
  module_name : String
  package_name : String
  loaded_modules : Array[@ast.ModuleNode]
  builtin_rules : Array[BuiltinTypeRule]
  /// 包目录相对模块根的逻辑路径，用作源位置文本的文件前缀。
  file_prefix : String
}

///|
/// 构造语义分析输入。
pub fn package_analysis_input(
  package_node : @ast.PackageNode,
  module_name : String,
  package_name : String,
  loaded_modules : Array[@ast.ModuleNode],
  builtin_rules : Array[BuiltinTypeRule],
) -> PackageAnalysisInput {
  {
    package_node: package_node,
    module_name: module_name,
    package_name: package_name,
    loaded_modules: loaded_modules,
    builtin_rules: builtin_rules,
    file_prefix: "",
  }
}

///|
/// 接口摘要中的函数签名。
pub(all) struct InterfaceFunctionSummary {
  name : String
  symbol_name : String
  type_params : Array[String]
  param_types : Array[Type]
  param_labels : Array[String?]
  param_kinds : Array[String]
  return_type : Type
  error_effects : Array[Type]
  signature : String
  intrinsic : String?
  extern_name : @ast.ExternName?
}

///|
/// 接口摘要中的值或固定名称签名。
pub(all) struct InterfaceValueSummary {
  name : String
  symbol_name : String
  kind : String
  ty : Type
  mutable : Bool
  visibility : @ast.Visibility
  signature : String
}

///|
/// 接口摘要中的字段信息。
pub(all) struct InterfaceFieldSummary {
  name : String
  ty : Type
  mutable : Bool
  visibility : @ast.Visibility
  type_text : String
}

///|
/// 接口摘要中的枚举构造子载荷。
pub(all) enum InterfacePayloadSummary {
  PayloadUnit
  PayloadTuple(Array[Type])
  PayloadRecord(Array[InterfaceFieldSummary])
}

///|
/// 接口摘要中的枚举构造子或错误案例。
pub(all) struct InterfaceVariantSummary {
  name : String
  symbol_name : String
  payload : InterfacePayloadSummary
  signature : String
}

///|
/// 接口摘要中的公开类型。
pub(all) struct InterfaceTypeSummary {
  name : String
  symbol_name : String
  kind : String
  type_params : Array[String]
  derives : Array[String]
  visibility : @ast.Visibility
  fields : Array[InterfaceFieldSummary]
  variants : Array[InterfaceVariantSummary]
  base_type : Type?
  alias_target : Type?
  signature : String
}

///|
/// 接口摘要中的特质方法签名。
pub(all) struct InterfaceMethodSummary {
  name : String
  type_params : Array[String]
  param_types : Array[Type]
  param_labels : Array[String?]
  param_kinds : Array[String]
  return_type : Type
  error_effects : Array[Type]
  signature : String
  intrinsic : String?
  extern_name : @ast.ExternName?
}

///|
/// 接口摘要中的公开特质。
pub(all) struct InterfaceTraitSummary {
  name : String
  symbol_name : String
  type_params : Array[String]
  methods : Array[InterfaceMethodSummary]
  visibility : @ast.Visibility
  signature : String
}

///|
/// 接口摘要中的特质实现或固有实现。
pub(all) struct InterfaceImplSummary {
  trait_name : String?
  trait_package : String?
  type_params : Array[String]
  trait_arguments : Array[Type]
  for_type : Type
  methods : Array[InterfaceMethodSummary]
  signature : String
}

///|
/// `.suni` 接口摘要的稳定数据模型。
pub(all) struct InterfaceSummary {
  module_name : String
  package_name : String
  package_path : String
  interface_version : String
  dependencies : Array[String]
  functions : Array[InterfaceFunctionSummary]
  values : Array[InterfaceValueSummary]
  types : Array[InterfaceTypeSummary]
  error_types : Array[InterfaceTypeSummary]
  traits : Array[InterfaceTraitSummary]
  impls : Array[InterfaceImplSummary]
  digest : String
}

///|
/// 类型化语法树中的声明摘要。
pub(all) struct TypedDeclarationSummary {
  node_id : String
  name : String
  symbol_name : String
  kind : String
  type_text : String
  visibility : @ast.Visibility
  public : Bool
  type_params : Array[String]
  error_effects : Array[Type]
  meta : @ast.NodeMeta
}

///|
/// 类型化语法树输出。
pub(all) struct TypedSyntaxTree {
  package_name : String
  package_node : @ast.PackageNode
  declarations : Array[TypedDeclarationSummary]
  functions : Map[String, FuncType]
  globals : Map[String, Type]
  types : Map[String, NamedTypeId]
  structs : Map[String, StructInfo]
  enums : Map[String, EnumInfo]
}

///|
/// 类型化节点中的符号引用。
pub(all) struct SymbolReference {
  package_name : String
  symbol_name : String
  display_name : String
  kind : String
  ty : Type?
  local : Bool
}

///|
/// 完整已检查的类型化节点。
pub(all) struct CheckedTypedNode {
  node_id : Int
  parent_id : Int?
  kind : String
  ty : Type
  effects : Array[Type]
  symbol : SymbolReference?
  expression : @ast.Expr?
  statement : @ast.Stmt?
  block : @ast.Block?
  semantic : NodeSemanticMetadata?
  meta : @ast.NodeMeta
}

///|
/// 已检查函数体。
pub(all) struct CheckedFunctionBody {
  pkg : String
  name : String
  symbol_name : String
  signature : FuncType
  root_node_id : Int
  node_ids : Array[Int]
  meta : @ast.NodeMeta
}

///|
/// 已检查顶层语句或顶层声明初值。
pub(all) struct CheckedTopLevelResult {
  pkg : String
  kind : String
  name : String
  root_node_id : Int?
  node_ids : Array[Int]
  ty : Type?
  effects : Array[Type]
  meta : @ast.NodeMeta
}

///|
/// 已检查模块初始化语句组。
pub(all) struct CheckedModuleInit {
  pkg : String
  root_node_id : Int
  node_ids : Array[Int]
  ty : Type
  effects : Array[Type]
  meta : @ast.NodeMeta
}

///|
/// 完整已检查声明体集合。
pub(all) struct CheckedDeclarations {
  nodes : Array[CheckedTypedNode]
  functions : Array[CheckedFunctionBody]
  top_level : Array[CheckedTopLevelResult]
  module_inits : Array[CheckedModuleInit]
  refinements : Map[String, RefinementMetadata]
}

///|
/// 语义分析完整输出。
pub(all) struct SemanticOutput {
  success : Bool
  typed_syntax_tree : TypedSyntaxTree
  checked_declarations : CheckedDeclarations
  test_declarations : Array[TestDeclarationSummary]
  symbol_table : SymbolTable
  type_table : Map[String, Type]
  builtin_rules : Array[BuiltinTypeRule]
  interface_summary : InterfaceSummary
  dependencies : Array[String]
  initialization_order : Array[String]
  diagnostics : Array[@pub.Diagnostic]
}

///|
/// 按节点标识查找已检查类型化节点。
pub fn CheckedDeclarations::find_node(
  self : CheckedDeclarations,
  node_id : Int,
) -> CheckedTypedNode? {
  let mut found : CheckedTypedNode? = None
  for item in self.nodes {
    if item.node_id == node_id {
      found = Some(item)
    }
  }
  found
}

///|
/// 取得指定父节点的直接子节点。
pub fn CheckedDeclarations::children_of(
  self : CheckedDeclarations,
  parent_id : Int?,
) -> Array[CheckedTypedNode] {
  let result : Array[CheckedTypedNode] = []
  for item in self.nodes {
    if item.parent_id == parent_id {
      result.push(item)
    }
  }
  result
}

///|
/// 取得全部根节点。
pub fn CheckedDeclarations::root_nodes(
  self : CheckedDeclarations,
) -> Array[CheckedTypedNode] {
  self.children_of(None)
}

///|
/// 按符号名称查找已检查函数体。
pub fn CheckedDeclarations::function_body(
  self : CheckedDeclarations,
  symbol_name : String,
) -> CheckedFunctionBody? {
  let mut found : CheckedFunctionBody? = None
  for item in self.functions {
    if item.symbol_name == symbol_name || item.name == symbol_name {
      found = Some(item)
    }
  }
  found
}

///|
/// 测试声明标记。
#derive(Eq, Debug)
pub(all) enum TestMarker {
  NormalTest
  IgnoreTest
  ExpectFailureTest
}

///|
/// 测试声明输入：由前端统一语法树测试声明归一化后传入语义层检查。
pub(all) struct TestDeclarationInput {
  name : String
  marker : TestMarker
  filter_names : Array[String]
  body : @ast.Block
  meta : @ast.NodeMeta
}

///|
/// 测试声明检查结果与过滤名记录。
pub(all) struct TestDeclarationSummary {
  pkg : String
  name : String
  marker : TestMarker
  filter_names : Array[String]
  body_type : Type
  effects : Array[Type]
  root_node_id : Int
  node_ids : Array[Int]
  meta : @ast.NodeMeta
}

///|
/// 构造未标记的测试声明输入。
pub fn test_declaration_input(
  name : String,
  body : @ast.Block,
  meta : @ast.NodeMeta,
) -> TestDeclarationInput {
  {
    name: name,
    marker: NormalTest,
    filter_names: [],
    body: body,
    meta: meta,
  }
}

///|
/// 构造带标记与过滤名的测试声明输入。
pub fn test_declaration_input_marked(
  name : String,
  marker : TestMarker,
  filter_names : Array[String],
  body : @ast.Block,
  meta : @ast.NodeMeta,
) -> TestDeclarationInput {
  {
    name: name,
    marker: marker,
    filter_names: filter_names,
    body: body,
    meta: meta,
  }
}

///|
/// 内建名到参数与返回类型规则的映射条目。
#derive(Eq, Debug)
pub(all) struct BuiltinTypeRule {
  name : String
  source : String
  params : String
  result : String
  purpose : String
  // 错误效应标记：为真表示可能触发运行期错误或程序中止。
  error_effect : Bool
  // 可常量性标记：为真表示参数为编译期常量时可常量折叠。
  constant : Bool
}
