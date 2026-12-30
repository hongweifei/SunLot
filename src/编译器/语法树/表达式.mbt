///|
/// 表达式节点。
#derive(Debug, Eq)
pub(all) struct Expr {
  kind : ExprKind
  meta : NodeMeta
}

///|
/// 表达式的种类。
#derive(Debug, Eq)
pub(all) enum ExprKind {
  Literal(Literal)
  StringInterp(StringInterpExpr)
  Var(String)
  PackageRef(String)
  Binary(BinaryExpr)
  Unary(UnaryExpr)
  Call(CallExpr)
  Member(MemberExpr)
  Index(IndexExpr)
  Slice(SliceExpr)
  ArrayLiteral(ArrayLiteral)
  MapLiteral(MapLiteral)
  StructLiteral(StructLiteral)
  MatchExpr(MatchExpr)
  IfExpr(IfExpr)
  BlockExpr(Block)
  Closure(ClosureExpr)
  Tuple(Array[Expr])
  Range(RangeExpr)
  Propagate(PropagateExpr)
  TryExpr(TryExpr)
  IsExpr(IsExpr)
  Constraint(ConstraintExpr)
  EnumLiteral(EnumLiteralExpr)
  FunctionRef(Expr)
  Conversion(ConversionExpr)
  ListComprehension(ListComprehensionExpr)
  ArraySpreadLiteral(ArraySpreadLiteral)
  RegexLiteral(String)
  RegexMatch(RegexMatchExpr)
  LexMatch(LexMatchExpr)
  IterLiteral(Array[Expr])
  FoldLoop(FoldLoopExpr)
  ForLoop(ForLoopExpr)
}

///|
/// 状态循环的绑定变量。
#derive(Debug, Eq)
pub(all) struct LoopBinding {
  name : String
  type_expr : TypeExpr?
  init : Expr
  meta : NodeMeta
}

///|
/// 状态循环的步进更新。
#derive(Debug, Eq)
pub(all) struct LoopStep {
  name : String
  value : Expr
  meta : NodeMeta
}

///|
/// 状态循环表达式：绑定初始化、可选条件、步进更新、循环体与无跳出分支。
#derive(Debug, Eq)
pub(all) struct ForLoopExpr {
  bindings : Array[LoopBinding]
  condition : Expr?
  steps : Array[LoopStep]
  body : Block
  else_block : Block?
  label : String?
  meta : NodeMeta
}

///|
#derive(Debug, Eq)
pub(all) struct ListComprehensionExpr {
  patterns : Array[Pattern]
  source : Expr
  filter : Expr?
  body : Expr
  meta : NodeMeta
}

///|
#derive(Debug, Eq)
pub(all) enum ArraySpreadElem {
  Item(Expr)
  Spread(Expr)
}

///|
#derive(Debug, Eq)
pub(all) struct ArraySpreadLiteral {
  elements : Array[ArraySpreadElem]
  is_fixed : Bool
  meta : NodeMeta
}

///|
#derive(Debug, Eq)
pub(all) struct RegexBinding {
  label : String
  binder : String?
  group_index : Int
  meta : NodeMeta
}

///|
#derive(Debug, Eq)
pub(all) struct RegexMatchExpr {
  expr : Expr
  pattern : String
  bindings : Array[RegexBinding]
  meta : NodeMeta
}

///|
/// 词法扫描中的正则捕获绑定。
#derive(Debug, Eq)
pub(all) struct RegexCaptureBinding {
  name : String
  pattern : String
  group_index : Int
  meta : NodeMeta
}

///|
/// 词法扫描匹配分支。
#derive(Debug, Eq)
pub(all) struct LexMatchCase {
  pattern : String?
  after_name : String?
  captures : Array[RegexCaptureBinding]
  body : Expr
  meta : NodeMeta
}

///|
/// 词法扫描匹配表达式：按最长前缀选择分支。
#derive(Debug, Eq)
pub(all) struct LexMatchExpr {
  subject : Expr
  cases : Array[LexMatchCase]
  streaming : Bool
  meta : NodeMeta
}

///|
#derive(Debug, Eq)
pub(all) struct LoopAccumulator {
  name : String
  init : Expr
  meta : NodeMeta
}

///|
#derive(Debug, Eq)
pub(all) struct FoldLoopExpr {
  pattern : Pattern
  source : Expr
  accumulators : Array[LoopAccumulator]
  steps : Array[LoopStep]
  body : Block
  else_block : Block?
  indexed : Bool
  meta : NodeMeta
}

///|
pub fn expr(kind : ExprKind, meta : NodeMeta) -> Expr {
  { kind: kind, meta: meta }
}

///|
/// 二元表达式。
#derive(Debug, Eq)
pub(all) struct BinaryExpr {
  op : BinaryOp
  left : Expr
  right : Expr
  meta : NodeMeta
}

///|
/// 一元表达式。
#derive(Debug, Eq)
pub(all) struct UnaryExpr {
  op : UnaryOp
  operand : Expr
  meta : NodeMeta
}

///|
/// 调用句式：区分普通调用与中文四类句式。
#derive(Debug, Eq)
pub(all) enum CallStyle {
  Direct
  Patient
  Evaluation
  Instrument
  VerbObject
  Method
  Constructor
}

///|
/// 调用表达式。
#derive(Debug, Eq)
pub(all) struct CallExpr {
  callee : Expr
  args : Array[Expr]
  /// 与 args 一一对应的标签；位置实参为 None。
  arg_labels : Array[String?]
  /// 与 args 一一对应的可选标签标记：`标签?` 表示实参按 `Some(...)` 传入。
  arg_optionals : Array[Bool]
  style : CallStyle
  type_args : Array[TypeExpr]
  meta : NodeMeta
}

///|
/// 成员访问表达式。
#derive(Debug, Eq)
pub(all) struct MemberExpr {
  object : Expr
  member_name : String
  meta : NodeMeta
}

///|
/// 索引表达式。
#derive(Debug, Eq)
pub(all) struct IndexExpr {
  object : Expr
  index : Expr
  meta : NodeMeta
}

///|
/// 数组或字节数组切片表达式：起始与结束下标均可省略，采用左闭右开下标。
#derive(Debug, Eq)
pub(all) struct SliceExpr {
  object : Expr
  start_index : Expr?
  end_index : Expr?
  meta : NodeMeta
}

///|
/// 数组字面量。
#derive(Debug, Eq)
pub(all) struct ArrayLiteral {
  elements : Array[Expr]
  is_fixed : Bool
  meta : NodeMeta
}

///|
/// 映射字面量。
#derive(Debug, Eq)
pub(all) struct MapLiteral {
  entries : Array[MapEntry]
  meta : NodeMeta
}

///|
/// 映射字面量中的一项。
#derive(Debug, Eq)
pub(all) struct MapEntry {
  key : Expr
  value : Expr
  meta : NodeMeta
}

///|
/// 结构体字面量。
#derive(Debug, Eq)
pub(all) struct StructLiteral {
  type_name : String?
  package_alias : String?
  fields : Array[FieldInit]
  spread : Expr?
  meta : NodeMeta
}

///|
/// 文本插值表达式：由字面文本片段与表达式片段组成。
#derive(Debug, Eq)
pub(all) struct StringInterpExpr {
  parts : Array[StringPart]
  /// 模板写入的接收者：`接收者 <+ "..."` 中的接收者表达式；
  /// 非模板写入的普通文本插值保持 None。
  receiver : Expr?
  meta : NodeMeta
}

///|
/// 文本插值片段。
#derive(Debug, Eq)
pub(all) enum StringPart {
  Text(String)
  Expr(Expr)
  /// 模板写入片段 `\{cb => 调用}`：把当前 Logger 交给该回调表达式。
  Callback(Expr)
}

/// 结构体字面量中的字段初始化。
#derive(Debug, Eq)
pub(all) struct FieldInit {
  name : String
  value : Expr
  meta : NodeMeta
}

///|
/// 条件表达式：在表达式位置使用条件分支时承载条件与两个语句块。
#derive(Debug, Eq)
pub(all) struct IfExpr {
  condition : Expr
  then_block : Block
  else_block : Block?
  meta : NodeMeta
}

///|
/// 匹配表达式。
#derive(Debug, Eq)
pub(all) struct MatchExpr {
  scrutinee : Expr
  arms : Array[MatchArm]
  meta : NodeMeta
}

///|
/// 匹配表达式的分支。
#derive(Debug, Eq)
pub(all) struct MatchArm {
  pattern : Pattern
  guard_expr : Expr?
  body : Expr
  meta : NodeMeta
}

///|
/// 闭包表达式。
#derive(Debug, Eq)
pub(all) struct ClosureExpr {
  params : Array[Param]
  return_type : TypeExpr?
  body : Block
  is_async : Bool
  effect : EffectSpec?
  meta : NodeMeta
}

///|
/// 范围表达式。
#derive(Debug, Eq)
pub(all) struct RangeExpr {
  start : Expr?
  end : Expr?
  kind : RangeKind
  meta : NodeMeta
}

///|
/// 错误传播表达式。
#derive(Debug, Eq)
pub(all) struct PropagateExpr {
  expr : Expr
  mode : PropagateMode
  meta : NodeMeta
}

///|
/// 错误值捕获表达式。
#derive(Debug, Eq)
pub(all) struct TryExpr {
  body : Expr
  catches : Array[CatchExprArm]
  no_error_name : String?
  no_error_expr : Expr?
  meta : NodeMeta
}

///|
/// 错误捕获分支。
#derive(Debug, Eq)
pub(all) struct CatchExprArm {
  pattern : Pattern
  body : Expr
  meta : NodeMeta
}

///|
/// 类型测试表达式：`表达式 is 模式`。
#derive(Debug, Eq)
pub(all) struct IsExpr {
  expr : Expr
  pattern : Pattern
  meta : NodeMeta
}

///|
/// 类型约束表达式：`表达式 : 类型`。
#derive(Debug, Eq)
pub(all) struct ConstraintExpr {
  expr : Expr
  type_expr : TypeExpr
  meta : NodeMeta
}

///|
/// 枚举字面量：类型名可选，构造子名与字段初始化列表。
#derive(Debug, Eq)
pub(all) struct EnumLiteralExpr {
  type_name : String?
  package_alias : String?
  constructor : String
  fields : Array[FieldInit]
  meta : NodeMeta
}

///|
/// 显式类型转换表达式：值转换或位模式转换。
#derive(Debug, Eq)
pub(all) struct ConversionExpr {
  expr : Expr
  type_name : String
  bit_pattern : Bool
  meta : NodeMeta
}
