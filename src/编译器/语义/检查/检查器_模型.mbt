///|
/// 检查器模型：检查信息结构、检查结果与检查器状态构造。

struct ParamSpec {
  label : String?
  kind : @ast.ParamKind
  default_value : @ast.Expr?
}

///|
/// 从声明参数列表提取调用布局。
fn param_specs_of(params : Array[@ast.Param]) -> Array[ParamSpec] {
  let result : Array[ParamSpec] = []
  for param in params {
    result.push({
      label: @ast.param_label(param),
      kind: param.kind,
      default_value: param.default_value,
    })
  }
  result
}

///|
/// 函数检查信息。
struct FunctionInfo {
  pkg : String
  name : String
  func_type : FuncType
  param_types : Array[Type]
  param_specs : Array[ParamSpec]
  type_param_names : Array[String]
  type_param_constraints : Map[String, Array[NamedTypeId]]
  raise_polymorphic : Bool
  mut inferred_errors : Array[Type]
  intrinsic : String?
  extern_name : @ast.ExternName?
}

///|
/// 特质方法签名信息。
struct TraitMethodInfo {
  name : String
  type_params : Array[String]
  func_type : FuncType
  param_specs : Array[ParamSpec]
  intrinsic : String?
  extern_name : @ast.ExternName?
}

///|
/// 特质声明信息。
struct CheckedTraitInfo {
  id : NamedTypeId
  methods : Array[TraitMethodInfo]
  type_params : Array[String]
  super_traits : Array[NamedTypeId]
}

///|
/// 已核对实现声明信息，作为公开接口摘要输出。
struct CheckedImplInfo {
  pkg : String
  trait_id : NamedTypeId?
  type_params : Array[String]
  trait_args : Array[Type]
  for_type : Type
  methods : Array[TraitMethodInfo]
}

///|
/// 顶层名称与固定名称检查信息。
struct GlobalInfo {
  ty : Type
  mutable : Bool
}

///|
/// 错误效应条目：错误类型与产生位置。
struct ErrorEffect {
  ty : Type
  pos : @ast.NodeMeta
}

///|
/// 表达式检查结果：类型与错误效应集合。
struct ExprInfo {
  ty : Type
  effects : Array[ErrorEffect]
}

///|
/// 模式匹配构造子解析结果。
enum ResolvedCtor {
  UserCtor(ConstructorRef)
  PreludeCtor(BuiltinConstructor)
}

///|
/// 模块检查结果。
pub(all) struct CheckResult {
  success : Bool
  diagnostics : Array[@pub.Diagnostic]
  functions : Map[String, FuncType]
  types : Map[String, NamedTypeId]
}

///|
/// 特质实现方法登记信息：记录方法调用的分派目标。
struct ImplMethodInfo {
  trait_id : NamedTypeId?
  trait_arguments : Array[Type]
  symbol_key : String
  func_type : FuncType
  param_specs : Array[ParamSpec]
  type_params : Array[String]
}

///|
/// 闭包捕获栈帧：记录当前匿名函数的外层作用域边界与捕获列表。
struct ClosureCaptureFrame {
  base_scope_depth : Int
  captures : Array[ClosureCapture]
}

///|
/// 类型检查器状态。
struct Checker {
  table : SymbolTable
  package_nodes : Map[String, @ast.PackageNode]
  structs : Map[String, StructInfo]
  /// 仅布局用的源码结构体表：内建映射类型（`Array`、`ArrayView` 等）的名称仍由内建规则解析，
  /// 这里只保存其源码声明，供记录字面量与字段访问求字段布局。
  source_struct_layouts : Map[String, StructInfo]
  /// 源码包节点表：内建映射类型的字段布局取自这里，不参与符号登记。
  source_package_nodes : Map[String, @ast.PackageNode]
  /// 当前包所属模块名，用于生成与 `moonc` 一致的源位置文本。
  module_name : String
  /// 当前包目录相对模块根的逻辑路径，用于生成源位置文本的文件前缀。
  file_prefix : String
  enums : Map[String, EnumInfo]
  aliases : Map[String, Type]
  alias_params : Map[String, Array[String]]
  traits : Map[String, CheckedTraitInfo]
  impl_methods : Map[String, ImplMethodInfo]
  checked_impls : Array[CheckedImplInfo]
  trait_impls : Map[String, Bool]
  functions : Map[String, FunctionInfo]
  globals : Map[String, GlobalInfo]
  refined_types : Map[String, Type]
  refinements : Map[String, RefinementMetadata]
  refined_asts : Map[String, @ast.RefinedTypeDecl]
  refined_visiting : Map[String, Bool]
  refined_node_ids : Array[Int]
  refined_const_decls : Map[String, @ast.Expr]
  inferring_returns : Bool
  inferred_return_candidates : Array[(Type, Bool)]
  mut inference_unresolved : Map[String, Bool]
  result_functions : Map[String, FuncType]
  result_types : Map[String, NamedTypeId]
  mut current_pkg : String
  mut current_return : Type
  mut current_return_allowed : Array[Type]
  mut current_function_name : String
  mut current_function_symbol : String
  mut current_type_params : Map[String, Bool]
  mut current_self_type : Type?
  mut pending_type_args : Array[Type]?
  /// 当前调用实参的可选标签标记；仅在一次调用检查内有效。
  mut pending_arg_optionals : Array[Bool]?
  mut loop_depth : Int
  loop_result_types : Array[Type]
  break_value_flags : Array[Bool]
  active_loop_labels : Array[String?]
  active_loop_result_indices : Array[Int]
  active_loop_state_types : Array[Array[Type]]
  mut scopes : ScopeStack
  typed_nodes : Array[CheckedTypedNode]
  mut current_parent : Int?
  mut next_node_id : Int
  mut pending_metadata : NodeSemanticMetadata?
  mut pattern_case_collector : Array[PatternCaseResolution]?
  capture_frames : Array[ClosureCaptureFrame]
  checked_functions : Array[CheckedFunctionBody]
  checked_top_levels : Array[CheckedTopLevelResult]
  checked_module_inits : Array[CheckedModuleInit]
  subst : Subst
  mut next_var : Int
}

///|
///|
/// 在未显式导入 core/debug 时提供 prelude 中的 Debug 与 Repr 声明。
fn Checker::ensure_prelude_debug(self : Checker) -> Unit {
  let pkg = "moonbitlang/core/debug"
  if self.table.packages.get(pkg) is Some(_) {
    return
  }
  let meta = @ast.meta("<prelude>", @ast.SourceLang::MoonBit, 1, 1, 1, 1)
  let scope : PackageScope = {
    full_name: pkg,
    module_name: "moonbitlang/core",
    imports: Map([]),
    member_aliases: Map([]),
    symbols: Map([]),
    constructors: Map([]),
    constructor_groups: Map([]),
    enum_variants: Map([]),
    traits: Map([]),
  }
  let repr_id : NamedTypeId = {
    pkg,
    name: "Repr",
    display_name: "Repr",
  }
  let debug_id : NamedTypeId = {
    pkg,
    name: "Debug",
    display_name: "Debug",
  }
  scope.symbols["Repr"] = make_symbol(
    pkg, "Repr", "Repr", EnumType, @ast.Visibility::Public, meta, None,
  )
  scope.symbols["Debug"] = make_symbol(
    pkg, "Debug", "Debug", TraitType, @ast.Visibility::Public, meta, None,
  )
  self.table.packages[pkg] = scope
  self.enums[repr_id.key()] = {
    id: repr_id,
    variants: [],
    visibility: @ast.Visibility::Public,
    is_error: false,
    type_params: [],
    derives: [],
    meta,
  }
  let trait_method : TraitMethodInfo = {
    name: "to_repr",
    type_params: [],
    func_type: {
      params: [GenericParam("自身类型")],
      ret: Enum(repr_id),
      errors: [],
    },
    param_specs: [{
      label: None,
      kind: @ast.ParamKind::Positional,
      default_value: None,
    }],
    intrinsic: None,
    extern_name: None,
  }
  self.traits[debug_id.key()] = {
    id: debug_id,
    methods: [trait_method],
    type_params: [],
    super_traits: [],
  }
}

fn Checker::make(
  table : SymbolTable,
  package_nodes : Map[String, @ast.PackageNode],
  source_package_nodes? : Map[String, @ast.PackageNode] = Map([]),
  module_name? : String = "",
  file_prefix? : String = "",
) -> Checker {
  let checker : Checker = {
    table: table,
    package_nodes: package_nodes,
    structs: Map([]),
    source_struct_layouts: Map([]),
    source_package_nodes: source_package_nodes,
    module_name: module_name,
    file_prefix: file_prefix,
    enums: Map([]),
    aliases: Map([]),
    alias_params: Map([]),
    traits: Map([]),
    impl_methods: Map([]),
    checked_impls: [],
    trait_impls: Map([]),
    functions: Map([]),
    globals: Map([]),
    refined_types: Map([]),
    refinements: Map([]),
    refined_asts: Map([]),
    refined_visiting: Map([]),
    refined_node_ids: [],
    refined_const_decls: Map([]),
    inferring_returns: false,
    inferred_return_candidates: [],
    inference_unresolved: Map([]),
    result_functions: Map([]),
    result_types: Map([]),
    current_pkg: "",
    current_return: Unit,
    current_return_allowed: [],
    current_function_name: "",
    current_function_symbol: "",
    current_type_params: Map([]),
    current_self_type: None,
    pending_type_args: None,
    pending_arg_optionals: None,
    loop_depth: 0,
    loop_result_types: [],
    break_value_flags: [],
    active_loop_labels: [],
    active_loop_result_indices: [],
    active_loop_state_types: [],
    scopes: ScopeStack::new(),
    typed_nodes: [],
    current_parent: None,
    next_node_id: 0,
    pending_metadata: None,
    pattern_case_collector: None,
    capture_frames: [],
    checked_functions: [],
    checked_top_levels: [],
    checked_module_inits: [],
    subst: Subst::new(),
    next_var: 0,
  }
  checker.ensure_prelude_debug()
  checker
}
