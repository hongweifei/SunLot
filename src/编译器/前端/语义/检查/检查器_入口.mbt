// SunLot 语义层 · 职责：检查器状态、入口、节点元数据挂接与基础构造。

///|
/// 参数的调用布局：标签、传入方式与默认值。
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
}

///|
/// 特质方法签名信息。
struct TraitMethodInfo {
  name : String
  type_params : Array[String]
  func_type : FuncType
  param_specs : Array[ParamSpec]
}

///|
/// 特质声明信息。
struct CheckedTraitInfo {
  id : NamedTypeId
  methods : Array[TraitMethodInfo]
  type_params : Array[String]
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
/// 检查模块列表。遇首条语义错误即停止并返回该诊断。
pub fn check_modules(modules : Array[@ast.ModuleNode]) -> CheckResult {
  try {
    let table = load_symbol_table(modules)
    let package_nodes : Map[String, @ast.PackageNode] = Map([])
    for module in modules {
      let module_name = match module.name {
        Some(name) => name
        None => abort("内部错误：模块名称在加载后缺失")
      }
      for package_node in module.packages {
        let package_name = match package_node.name {
          Some(name) => name
          None => abort("内部错误：包名称在加载后缺失")
        }
        package_nodes[module_name + "/" + package_name] = package_node
      }
    }
    let checker = Checker::make(table, package_nodes)
    checker.check_all()
    {
      success: true,
      diagnostics: [],
      functions: checker.finalized_functions(),
      types: checker.result_types,
    }
  } catch {
    SemanticError(diag) => {
      success: false,
      diagnostics: [diag],
      functions: Map([]),
      types: Map([]),
    }
  }
}

///|
/// 类型检查器状态。
struct Checker {
  table : SymbolTable
  package_nodes : Map[String, @ast.PackageNode]
  structs : Map[String, StructInfo]
  enums : Map[String, EnumInfo]
  aliases : Map[String, Type]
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
  mut loop_depth : Int
  loop_result_types : Array[Type]
  break_value_flags : Array[Bool]
  active_loop_labels : Array[String?]
  active_loop_result_indices : Array[Int]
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
fn Checker::make(
  table : SymbolTable,
  package_nodes : Map[String, @ast.PackageNode],
) -> Checker {
  {
    table: table,
    package_nodes: package_nodes,
    structs: Map([]),
    enums: Map([]),
    aliases: Map([]),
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
    loop_depth: 0,
    loop_result_types: [],
    break_value_flags: [],
    active_loop_labels: [],
    active_loop_result_indices: [],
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
}

///|
/// 合并当前节点挂接的语义元数据。
fn Checker::record_pending_metadata(
  self : Checker,
  metadata : NodeSemanticMetadata,
) -> Unit {
  self.pending_metadata = Some(merge_node_semantic_metadata(
    self.pending_metadata, metadata,
  ))
}

///|
/// 记录调用解析结果。
fn Checker::record_call_resolution(
  self : Checker,
  resolution : CallResolution,
) -> Unit {
  self.record_pending_metadata({
    ..empty_node_semantic_metadata(),
    call: Some(resolution),
  })
}

///|
/// 记录字段或方法访问解析结果。
fn Checker::record_field_resolution(
  self : Checker,
  resolution : FieldAccessResolution,
) -> Unit {
  self.record_pending_metadata({
    ..empty_node_semantic_metadata(),
    field: Some(resolution),
  })
}

///|
/// 记录枚举构造解析结果。
fn Checker::record_enum_construct_resolution(
  self : Checker,
  resolution : EnumConstructResolution,
) -> Unit {
  self.record_pending_metadata({
    ..empty_node_semantic_metadata(),
    enum_construct: Some(resolution),
  })
}

///|
/// 记录记录构造解析结果。
fn Checker::record_struct_construct_resolution(
  self : Checker,
  resolution : StructConstructResolution,
) -> Unit {
  self.record_pending_metadata({
    ..empty_node_semantic_metadata(),
    struct_construct: Some(resolution),
  })
}

///|
/// 记录模式匹配解析结果。
fn Checker::record_pattern_match_resolution(
  self : Checker,
  resolution : MatchResolution,
) -> Unit {
  self.record_pending_metadata({
    ..empty_node_semantic_metadata(),
    pattern_match: Some(resolution),
  })
}

///|
/// 记录闭包捕获结果。
fn Checker::record_closure_metadata(
  self : Checker,
  metadata : ClosureMetadata,
) -> Unit {
  self.record_pending_metadata({
    ..empty_node_semantic_metadata(),
    closure: Some(metadata),
  })
}

///|
/// 记录错误传播目标元数据。
fn Checker::record_error_flow_resolution(
  self : Checker,
  resolution : ErrorFlowResolution,
) -> Unit {
  self.record_pending_metadata({
    ..empty_node_semantic_metadata(),
    error_flow: Some(resolution),
  })
}

///|
/// 记录尝试执行错误捕获目标元数据。
fn Checker::record_try_catch_resolution(
  self : Checker,
  resolution : TryCatchResolution,
) -> Unit {
  self.record_pending_metadata({
    ..empty_node_semantic_metadata(),
    try_catch: Some(resolution),
  })
}

///|
/// 从命名类型实例提取类型标识。
fn named_type_id_of_type(ty : Type) -> NamedTypeId? {
  match ty {
    Struct(id) | StructInst(id, _) | Enum(id) | EnumInst(id, _) |
    TraitObject(id) | TraitObjectInst(id, _) | NamedError(id) |
    NamedErrorInst(id, _) => Some(id)
    _ => None
  }
}

///|
/// 查找枚举案例的规范判别子。
fn enum_variant_discriminant(info : EnumInfo, name : String) -> Int {
  let mut result = -1
  for i in 0..<info.variants.length() {
    if info.variants[i].name == name {
      result = i
    }
  }
  if result < 0 {
    abort("内部错误：枚举案例缺少判别子")
  }
  result
}

///|
/// 将实例化载荷转换为规范字段映射。
fn Checker::payload_field_mappings(
  self : Checker,
  payload : VariantPayload,
) -> Array[PayloadFieldMapping] {
  let mappings : Array[PayloadFieldMapping] = []
  match payload {
    UnitPayload => ()
    TuplePayload(types) => for i in 0..<types.length() {
      mappings.push({
        field_name: i.to_string(),
        payload_index: i,
        ty: self.subst.apply(types[i]),
        binding_name: None,
      })
    }
    RecordPayload(fields) => for i in 0..<fields.length() {
      mappings.push({
        field_name: fields[i].name,
        payload_index: i,
        ty: self.subst.apply(fields[i].ty),
        binding_name: None,
      })
    }
  }
  mappings
}

///|
/// 记录闭包对外层作用域名称的捕获。
fn Checker::note_closure_capture(
  self : Checker,
  symbol : Symbol,
  scope_index : Int,
) -> Unit {
  if self.capture_frames.length() == 0 {
    return
  }
  let symbol_key = full_key(symbol.pkg, symbol.name)
  let capture_ty = match symbol.ty {
    Some(ty) => self.subst.apply(ty)
    None => abort("内部错误：闭包捕获名称缺少类型")
  }
  let mode = match symbol.kind {
    LocalVariable(true) => ClosureCaptureMode::Shared
    _ => ClosureCaptureMode::ByValue
  }
  for frame in self.capture_frames {
    if scope_index < frame.base_scope_depth {
      let mut exists = false
      for existing in frame.captures {
        if existing.source_symbol_key == symbol_key {
          exists = true
        }
      }
      if !exists {
        frame.captures.push({
          source_symbol_key: symbol_key,
          name: symbol.name,
          display_name: symbol.display_name,
          ty: capture_ty,
          mode: mode,
          source: symbol_reference_from_symbol(symbol, true),
        })
      }
    }
  }
}

///|
/// 在局部作用域查找名称，并在匿名函数内记录对外层名称的捕获。
fn Checker::lookup_local_symbol(
  self : Checker,
  name : String,
) -> Symbol? {
  match self.scopes.lookup_with_scope_index(name) {
    Some((symbol, scope_index)) => {
      self.note_closure_capture(symbol, scope_index)
      Some(symbol)
    }
    None => None
  }
}

///|
/// 构造错误传播解析结果。
fn Checker::make_error_flow_resolution(
  self : Checker,
  effects : Array[ErrorEffect],
  target : ErrorPropagationTarget,
) -> ErrorFlowResolution {
  let types : Array[Type] = if target == ErrorConvertToPanic {
    []
  } else {
    effect_types(self, effects)
  }
  {
    effect_types: types,
    target: target,
    target_function_symbol: match self.current_function_symbol {
      "" => None
      value => Some(value)
    },
  }
}

///|
/// 全限定键：包全名与名称。
fn full_key(pkg : String, name : String) -> String {
  pkg + "::" + name
}

///|
/// 判断包是否由接口摘要合成。
fn package_is_interface_summary(package_node : @ast.PackageNode) -> Bool {
  for item in package_node.items {
    match item.kind {
      @ast.TopItemKind::Statement(stmt) => match stmt.kind {
        @ast.StmtKind::Comment(text) => if text == SUNI_INTERFACE_PACKAGE_MARKER {
          return true
        }
        _ => ()
      }
      _ => ()
    }
  }
  false
}

///|
/// 构造类型不匹配诊断。
fn type_mismatch_diag(
  meta : @ast.NodeMeta,
  expected : Type,
  actual : Type,
  context : String,
) -> @pub.Diagnostic {
  meta_diagnostic(
    meta, SE_TYPE_MISMATCH,
    "类型不匹配：" + context + "期望“" + type_text(expected) + "”，实际为“" +
    type_text(actual) + "”",
  )
}

///|
/// 分配新的类型变量。
fn Checker::fresh_var(self : Checker) -> Type {
  let id = self.next_var
  self.next_var = id + 1
  Type::TypeVar(id)
}

///|
/// 为类型参数列表分配新的类型变量实参。
fn Checker::fresh_type_args(self : Checker, count : Int) -> Array[Type] {
  let args : Array[Type] = []
  for _ in 0..<count {
    args.push(self.fresh_var())
  }
  args
}

///|
/// 建立类型参数名称到具体类型实参的映射。
fn build_type_mapping(
  type_params : Array[String],
  args : Array[Type],
) -> Map[String, Type] {
  let mapping : Map[String, Type] = Map([])
  for i in 0..<type_params.length() {
    if i < args.length() {
      mapping[type_params[i]] = args[i]
    }
  }
  mapping
}
