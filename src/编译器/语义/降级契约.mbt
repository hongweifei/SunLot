// SunLot 语义模型 · 职责：向降级层暴露统一语法树模型类型与声明式降级输入契约。

///|
/// 降级层消费的语法树模型符号：仅作为语义模型的一部分转出，不暴露检查器或前端适配包。
pub using @ast {
  type ArrayLiteral,
  type ArraySpreadElem,
  type ArraySpreadLiteral,
  type AssignOp,
  type AssignStmt,
  type BinaryExpr,
  type BinaryOp,
  type Block,
  type CallExpr,
  type CallStyle,
  type ClosureExpr,
  type EffectSpec,
  type EnumDecl,
  type EnumLiteralExpr,
  type EnumPayload,
  type EnumVariantDecl,
  type Expr,
  type ExprKind,
  type FieldDecl,
  type FieldPattern,
  type FoldLoopExpr,
  type ForLoopExpr,
  type FunctionDecl,
  type ExternName,
  type FunctionKind,
  type IfExpr,
  type ImportDecl,
  type ImportKind,
  type IndexExpr,
  type LexMatchCase,
  type LexMatchExpr,
  type ListComprehensionExpr,
  type Literal,
  type LoopBinding,
  type LoopStmt,
  type LoopStmtKind,
  type MapLiteral,
  type MapPatternElem,
  type MatchExpr,
  type MemberExpr,
  type MethodSig,
  type ModuleNode,
  type NodeMeta,
  type PackageNode,
  type Param,
  type ParamKind,
  type Pattern,
  type PatternKind,
  type RangeExpr,
  type RangeKind,
  type RegexMatchExpr,
  type RefinedTypeDecl,
  type SliceExpr,
  type SourceLang,
  type Stmt,
  type StmtKind,
  type StringPart,
  type StructDecl,
  type StructLiteral,
  type TestDecl,
  type TopItem,
  type TopItemKind,
  type TypeExpr,
  type TypeKind,
  type UnaryExpr,
  type UnaryOp,
  type Visibility,
  meta,
  param_label,
}

///|
/// 链接签名的字面量默认值。
pub(all) enum LinkedDefaultValue {
  Unit
  Bool(Bool)
  Int(Int64)
  Float(Double)
  Text(String)
}

///|
/// 外部源码包值的链接签名。
pub(all) struct LinkedValueSignature {
  ty : Type
  mutable : Bool
}

///|
/// 外部源码包函数的链接签名：参数与返回类型、是否带错误效应。
pub(all) struct LinkedFunctionSignature {
  params : Array[Type]
  ret : Type
  fallible : Bool
  errors : Array[Type]
  param_labels : Array[String?]
  param_kinds : Array[String]
  param_defaults : Array[LinkedDefaultValue?]
  // 默认参数的源码表达式；接口摘要或 .mbti 不携带表达式时对应位置为空。
  param_default_exprs : Array[@ast.Expr?]
}

///|
/// 降级输入契约：语义分析产物、额外声明、链接签名与测试选择。
pub(all) struct LoweringInput {
  semantic : SemanticOutput
  runtime_declarations : Array[@ast.TopItem]
  selected_test : String?
  linked_signatures : Map[String, LinkedFunctionSignature]
  linked_values : Map[String, LinkedValueSignature]
  generic_sources : Map[String, @ast.TopItem]
  imported_types : Map[String, @ast.TopItem]
  /// 当前编译阶段外部函数链接项实际需要的源码符号全名集合。
  required_link_symbols : Map[String, Bool]
  /// 同一模块中其他已检查源码包的声明元数据，供跨包泛型单态化查询。
  shared_checked_declarations : Array[CheckedDeclarations]
  /// 各包的导入别名表（包路径 → 别名 → 目标包）。单态化切到声明包后，
  /// 包引用要按声明包的别名表解析。
  all_package_aliases : Map[String, Map[String, String]]
}

///|
/// 设置各包的导入别名表。
pub fn LoweringInput::with_all_package_aliases(
  self : LoweringInput,
  all_package_aliases : Map[String, Map[String, String]],
) -> LoweringInput {
  { ..self, all_package_aliases }
}

///|
/// 从语义输出构造默认降级输入。
pub fn lowering_input(semantic : SemanticOutput) -> LoweringInput {
  {
    semantic,
    runtime_declarations: [],
    selected_test: None,
    linked_signatures: Map([]),
    linked_values: Map([]),
    all_package_aliases: Map([]),
    generic_sources: Map([]),
    imported_types: Map([]),
    required_link_symbols: Map([]),
    shared_checked_declarations: [],
  }
}

///|
/// 附加以运行库声明为代表的额外顶层声明。
pub fn LoweringInput::with_runtime_declarations(
  self : LoweringInput,
  declarations : Array[@ast.TopItem],
) -> LoweringInput {
  { ..self, runtime_declarations: declarations }
}

///|
/// 指定仅降级单个测试声明并规范化为普通测试。
pub fn LoweringInput::with_selected_test(
  self : LoweringInput,
  name : String,
) -> LoweringInput {
  { ..self, selected_test: Some(name) }
}

///|
/// 附加外部源码包函数链接签名。
pub fn LoweringInput::with_linked_signatures(
  self : LoweringInput,
  signatures : Map[String, LinkedFunctionSignature],
) -> LoweringInput {
  { ..self, linked_signatures: signatures }
}

///|
/// 附加外部源码包值链接签名。
pub fn LoweringInput::with_linked_values(
  self : LoweringInput,
  values : Map[String, LinkedValueSignature],
) -> LoweringInput {
  { ..self, linked_values: values }
}

///|
/// 附加供单态化使用的泛型源码仓库。
pub fn LoweringInput::with_generic_sources(
  self : LoweringInput,
  sources : Map[String, @ast.TopItem],
) -> LoweringInput {
  { ..self, generic_sources: sources }
}

///|
/// 附加导入类型源码仓库。
pub fn LoweringInput::with_imported_types(
  self : LoweringInput,
  types : Map[String, @ast.TopItem],
) -> LoweringInput {
  { ..self, imported_types: types }
}

///|
/// 附加上下文实际请求链接的源码符号集合，用于按需将可具体化源码方法
/// 生成到源码符号名下供跨包链接。
pub fn LoweringInput::with_required_link_symbols(
  self : LoweringInput,
  symbols : Map[String, Bool],
) -> LoweringInput {
  { ..self, required_link_symbols: symbols }
}

///|
/// 附加同一模块中其他已检查源码包的声明元数据，供单态化查询调用点类型。
pub fn LoweringInput::with_shared_checked_declarations(
  self : LoweringInput,
  declarations : Array[CheckedDeclarations],
) -> LoweringInput {
  { ..self, shared_checked_declarations: declarations }
}

///|
/// 判断节点是否来自中文表层。
pub fn meta_is_sunlot(meta : @ast.NodeMeta) -> Bool {
  meta.lang == @ast.SunLot
}

///|
/// 判断名称是否为编译器内部的中文表层调用。
pub fn sun_internal_call(name : String) -> Bool {
  name == "__中文要么" ||
  name == "__中文属于" ||
  name == "__中文类型判断" ||
  name == "__中文不是"
}

///|
/// 判断名称是否为中文表层的容器内置函数。这些内置按雅言规则接受文本、表、
/// 映射与记录并返回动态值；降级与常量求值共用同一名称集合。
pub fn sun_container_builtin(name : String) -> Bool {
  name == "长度" ||
  name == "项" ||
  name == "取映射" ||
  name == "映射含键" ||
  name == "类型"
}
