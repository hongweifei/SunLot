// SunLot 语义层 · 职责：降级对接语义元数据结构与访问器。

///|
/// 闭包捕获方式。
#derive(Eq, Debug)
pub(all) enum ClosureCaptureMode {
  ByValue
  Shared
}

///|
/// 闭包捕获列表条目：记录源符号、解析类型与捕获方式。
pub(all) struct ClosureCapture {
  source_symbol_key : String
  name : String
  display_name : String
  ty : Type
  mode : ClosureCaptureMode
  source : SymbolReference
}

///|
/// 匿名函数闭包捕获信息。
pub(all) struct ClosureMetadata {
  captures : Array[ClosureCapture]
}

///|
/// 调用解析结果：被调符号、内建标记、泛型类型实参与 trait 分派目标。
#derive(Eq, Debug)
pub(all) struct CallResolution {
  callee_symbol_key : String
  callee_display_name : String
  is_builtin : Bool
  type_arguments : Array[Type]
  trait_dispatch : Bool
  trait_id : NamedTypeId?
  trait_method_name : String?
  impl_target : String?
}

///|
/// 字段或方法访问的宿主种类。
#derive(Eq, Debug)
pub(all) enum FieldOwnerKind {
  FieldOwnerRecord
  FieldOwnerEnum
  FieldOwnerError
  FieldOwnerRef
  FieldOwnerBuiltin
  FieldOwnerMethod
}

///|
/// 字段访问与方法目标的规范描述，独立于运行时字段偏移。
#derive(Eq, Debug)
pub(all) struct FieldAccessResolution {
  owner_type_id : NamedTypeId?
  owner_kind : FieldOwnerKind
  field_name : String
  field_type : Type?
  mutable : Bool
  method_target : String?
}

///|
/// 枚举案例载荷字段到规范下标、类型与可选绑定名的映射。
#derive(Eq, Debug)
pub(all) struct PayloadFieldMapping {
  field_name : String
  payload_index : Int
  ty : Type
  binding_name : String?
}

///|
/// 枚举构造解析结果：类型标识、案例、判别子与载荷字段映射。
#derive(Eq, Debug)
pub(all) struct EnumConstructResolution {
  enum_type_id : NamedTypeId
  variant_name : String
  variant_display_name : String
  variant_symbol_key : String
  discriminant : Int
  type_arguments : Array[Type]
  payload_fields : Array[PayloadFieldMapping]
}

///|
/// 记录构造解析结果：类型标识、类型实参与字段映射。
#derive(Eq, Debug)
pub(all) struct StructConstructResolution {
  struct_type_id : NamedTypeId
  type_arguments : Array[Type]
  fields : Array[PayloadFieldMapping]
}

///|
/// 单个模式案例的解析结果。
#derive(Eq, Debug)
pub(all) struct PatternCaseResolution {
  enum_type_id : NamedTypeId?
  variant_name : String?
  variant_display_name : String?
  variant_symbol_key : String?
  discriminant : Int?
  payload_fields : Array[PayloadFieldMapping]
}

///|
/// 模式匹配分支的解析结果。
#derive(Eq, Debug)
pub(all) struct MatchArmResolution {
  arm_index : Int
  cases : Array[PatternCaseResolution]
}

///|
/// 模式匹配整体解析结果：匹配对象类型与各分支案例解析。
#derive(Eq, Debug)
pub(all) struct MatchResolution {
  scrutinee_type : Type
  arms : Array[MatchArmResolution]
}

///|
/// 细化类型校验方式。
#derive(Eq, Debug)
pub(all) enum RefinementCheckMode {
  CompileTime
  Runtime
}

///|
/// 细化类型校验元数据。
#derive(Eq, Debug)
pub(all) struct RefinementMetadata {
  refined_type_id : NamedTypeId
  base_type : Type
  predicate_symbol_key : String
  predicate_name : String
  parameter_types : Array[Type]
  mode : RefinementCheckMode
}

///|
/// 错误传播目标。
#derive(Eq, Debug)
pub(all) enum ErrorPropagationTarget {
  ErrorPropagateToCaller
  ErrorConvertToPanic
}

///|
/// 错误效应集合与传播目标解析结果。
#derive(Eq, Debug)
pub(all) struct ErrorFlowResolution {
  effect_types : Array[Type]
  target : ErrorPropagationTarget
  target_function_symbol : String?
}

///|
/// 尝试执行错误捕获解析结果：规范被捕获错误类型与未捕获传播集合。
#derive(Eq, Debug)
pub(all) struct TryCatchResolution {
  captured_error_type : Type
  uncaught_error_types : Array[Type]
  exhaustive : Bool
  arms : Array[MatchArmResolution]
}

///|
/// 挂接在已检查类型化节点上的降级语义元数据。
pub(all) struct NodeSemanticMetadata {
  call : CallResolution?
  field : FieldAccessResolution?
  enum_construct : EnumConstructResolution?
  struct_construct : StructConstructResolution?
  pattern_match : MatchResolution?
  closure : ClosureMetadata?
  refinement : RefinementMetadata?
  error_flow : ErrorFlowResolution?
  try_catch : TryCatchResolution?
}

///|
/// 构造空的节点语义元数据。
pub fn empty_node_semantic_metadata() -> NodeSemanticMetadata {
  {
    call: None,
    field: None,
    enum_construct: None,
    struct_construct: None,
    pattern_match: None,
    closure: None,
    refinement: None,
    error_flow: None,
    try_catch: None,
  }
}

///|
/// 判断节点语义元数据的字段是否全部为空。
pub fn node_semantic_metadata_is_empty(meta : NodeSemanticMetadata) -> Bool {
  match (meta.call, meta.field, meta.enum_construct, meta.struct_construct,
    meta.pattern_match, meta.closure, meta.refinement, meta.error_flow,
    meta.try_catch) {
    (None, None, None, None, None, None, None, None, None) => true
    _ => false
  }
}

///|
/// 合并两份节点语义元数据，后提供的非空字段覆盖前一份字段。
pub fn merge_node_semantic_metadata(
  existing : NodeSemanticMetadata?,
  extra : NodeSemanticMetadata,
) -> NodeSemanticMetadata {
  match existing {
    None => extra
    Some(old) => {
      let merged = NodeSemanticMetadata::{
        call: match extra.call { Some(value) => Some(value); None => old.call },
        field: match extra.field { Some(value) => Some(value); None => old.field },
        enum_construct: match extra.enum_construct {
          Some(value) => Some(value)
          None => old.enum_construct
        },
        struct_construct: match extra.struct_construct {
          Some(value) => Some(value)
          None => old.struct_construct
        },
        pattern_match: match extra.pattern_match {
          Some(value) => Some(value)
          None => old.pattern_match
        },
        closure: match extra.closure { Some(value) => Some(value); None => old.closure },
        refinement: match extra.refinement {
          Some(value) => Some(value)
          None => old.refinement
        },
        error_flow: match extra.error_flow {
          Some(value) => Some(value)
          None => old.error_flow
        },
        try_catch: match extra.try_catch {
          Some(value) => Some(value)
          None => old.try_catch
        },
      }
      merged
    }
  }
}

///|
/// 取得节点附带的完整降级语义元数据。
pub fn CheckedTypedNode::semantic_metadata(
  self : CheckedTypedNode,
) -> NodeSemanticMetadata? {
  self.semantic
}

///|
/// 取得节点的调用解析结果。
pub fn CheckedTypedNode::call_resolution(
  self : CheckedTypedNode,
) -> CallResolution? {
  match self.semantic {
    Some(metadata) => metadata.call
    None => None
  }
}

///|
/// 取得节点的字段或方法访问解析结果。
pub fn CheckedTypedNode::field_resolution(
  self : CheckedTypedNode,
) -> FieldAccessResolution? {
  match self.semantic {
    Some(metadata) => metadata.field
    None => None
  }
}

///|
/// 取得节点的枚举构造解析结果。
pub fn CheckedTypedNode::enum_construct_resolution(
  self : CheckedTypedNode,
) -> EnumConstructResolution? {
  match self.semantic {
    Some(metadata) => metadata.enum_construct
    None => None
  }
}

///|
/// 取得节点的记录构造解析结果。
pub fn CheckedTypedNode::struct_construct_resolution(
  self : CheckedTypedNode,
) -> StructConstructResolution? {
  match self.semantic {
    Some(metadata) => metadata.struct_construct
    None => None
  }
}

///|
/// 取得节点的模式匹配解析结果。
pub fn CheckedTypedNode::pattern_match_resolution(
  self : CheckedTypedNode,
) -> MatchResolution? {
  match self.semantic {
    Some(metadata) => metadata.pattern_match
    None => None
  }
}

///|
/// 取得节点的闭包捕获元数据。
pub fn CheckedTypedNode::closure_metadata(
  self : CheckedTypedNode,
) -> ClosureMetadata? {
  match self.semantic {
    Some(metadata) => metadata.closure
    None => None
  }
}

///|
/// 取得节点的细化类型校验元数据。
pub fn CheckedTypedNode::refinement_metadata(
  self : CheckedTypedNode,
) -> RefinementMetadata? {
  match self.semantic {
    Some(metadata) => metadata.refinement
    None => None
  }
}

///|
/// 取得节点的错误传播目标元数据。
pub fn CheckedTypedNode::error_flow_resolution(
  self : CheckedTypedNode,
) -> ErrorFlowResolution? {
  match self.semantic {
    Some(metadata) => metadata.error_flow
    None => None
  }
}

///|
/// 取得节点的尝试执行捕获目标元数据。
pub fn CheckedTypedNode::try_catch_resolution(
  self : CheckedTypedNode,
) -> TryCatchResolution? {
  match self.semantic {
    Some(metadata) => metadata.try_catch
    None => None
  }
}

///|
/// 按命名类型全键查询细化类型校验元数据。
pub fn CheckedDeclarations::refinement(
  self : CheckedDeclarations,
  type_key : String,
) -> RefinementMetadata? {
  self.refinements.get(type_key)
}
