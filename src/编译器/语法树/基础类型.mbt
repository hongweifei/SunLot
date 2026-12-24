///|
/// 来源语言标记：同一棵统一语法树中的每个节点都记录自己来自哪种语法面。
#derive(Debug, Eq)
pub(all) enum SourceLang {
  SunLot
  MoonBit
}

///|
/// 节点元信息：源文件、源位置区段与来源语言。
#derive(Debug, Eq)
pub(all) struct NodeMeta {
  file : String
  span : @pub.Span
  lang : SourceLang
}

///|
pub fn meta(
  file : String,
  lang : SourceLang,
  start_line : Int,
  start_column : Int,
  end_line : Int,
  end_column : Int,
) -> NodeMeta {
  {
    file: file,
    lang: lang,
    span: @pub.span(start_line, start_column, end_line, end_column),
  }
}

///|
/// 以起止位置构造节点元信息。
pub fn meta_of(
  file : String,
  lang : SourceLang,
  start : @pub.SourcePos,
  end : @pub.SourcePos,
) -> NodeMeta {
  { file: file, lang: lang, span: { start: start, end: end } }
}

///|
/// 合并两个节点元信息，范围取最小起点到最大终点；要求二者来源相同。
pub fn merge_meta(left : NodeMeta, right : NodeMeta) -> NodeMeta {
  let start = if (left.span.start.line < right.span.start.line) ||
    ((left.span.start.line == right.span.start.line) &&
    (left.span.start.column <= right.span.start.column)) {
    left.span.start
  } else {
    right.span.start
  }
  let end = if (left.span.end.line > right.span.end.line) ||
    ((left.span.end.line == right.span.end.line) &&
    (left.span.end.column >= right.span.end.column)) {
    left.span.end
  } else {
    right.span.end
  }
  { file: left.file, lang: left.lang, span: { start: start, end: end } }
}

///|
/// 字面量。
#derive(Debug, Eq)
pub(all) enum Literal {
  Unit
  Bool(Bool)
  Int(Int)
  UInt(Int)
  Byte(Int)
  Int64(Int64)
  UInt64(UInt64)
  Float(Double)
  Char(Char)
  String(String)
  Bytes(String)
}

///|
/// 二元运算符。
#derive(Debug, Eq)
pub(all) enum BinaryOp {
  Add
  Sub
  Mul
  Div
  Mod
  Eq
  Ne
  Lt
  Le
  Gt
  Ge
  And
  Or
  BitAnd
  BitOr
  BitXor
  Shl
  Shr
}

///|
/// 一元运算符。
#derive(Debug, Eq)
pub(all) enum UnaryOp {
  Neg
  Pos
  Not
  BitNot
}

///|
/// 赋值运算符。
#derive(Debug, Eq)
pub(all) enum AssignOp {
  Assign
  AddAssign
  SubAssign
  MulAssign
  DivAssign
  ModAssign
  BitAndAssign
  BitOrAssign
  BitXorAssign
  ShlAssign
  ShrAssign
}

///|
/// 范围包含性：半开区间或闭区间。
#derive(Debug, Eq)
pub(all) enum RangeKind {
  Exclusive
  Inclusive
  ReverseExclusive
  ReverseInclusive
}

///|
/// 错误传播方式：普通传播或出错即停止程序。
#derive(Debug, Eq)
pub(all) enum PropagateMode {
  Propagate
  Panic
}

///|
/// 可见性修饰。
#derive(Debug, Eq)
pub(all) enum Visibility {
  Private
  Public
  PublicAll
  PublicOpen
}

///|
/// 函数错误效应标注。
#derive(Debug, Eq)
pub(all) enum EffectSpec {
  NoRaise
  RaiseAny
  RaisePolymorphic
  RaiseTypes(Array[TypeExpr])
}

///|
/// 类型表达式。
#derive(Debug, Eq)
pub(all) struct TypeExpr {
  kind : TypeKind
  meta : NodeMeta
}

///|
/// 类型表达式的种类。命名类型的第二个字段为可选的包别名。
#derive(Debug, Eq)
pub(all) enum TypeKind {
  Named(String, String?, Array[TypeExpr])
  Tuple(Array[TypeExpr])
  Function(Array[TypeExpr], TypeExpr?, EffectSpec?)
  Array(TypeExpr)
  FixedArray(TypeExpr)
  Map(TypeExpr, TypeExpr)
  Option(TypeExpr)
  Result(TypeExpr, TypeExpr)
  Ref(TypeExpr)
  Unit
  Infer
  SelfType
}

///|
/// 模式。
#derive(Debug, Eq)
pub(all) struct Pattern {
  kind : PatternKind
  meta : NodeMeta
}

///|
/// 模式种类。
#derive(Debug, Eq)
pub(all) enum PatternKind {
  Wildcard
  Var(String)
  Literal(Literal)
  Constructor(String, String?, Array[Pattern])
  ConstructorFields(String, String?, Array[FieldPattern])
  ConstructorFieldsOpen(String, String?, Array[FieldPattern])
  RecordTyped(String, Array[FieldPattern])
  Tuple(Array[Pattern])
  Array(Array[Pattern], Bool)
  ArrayRest(Array[Pattern], Array[Pattern], String?)
  Record(Array[FieldPattern], Bool)
  Map(Array[MapPatternElem], Bool)
  Range(Expr?, Expr?, RangeKind)
  Or(Pattern, Pattern)
  As(Pattern, String)
  Typed(Pattern, TypeExpr)
  With(Pattern, Array[PatternWithBinding])
}

///|
/// 模式附带绑定：在模式匹配成功时计算表达式并绑定名称。
#derive(Debug, Eq)
pub(all) struct PatternWithBinding {
  name : String
  value : Expr
  meta : NodeMeta
}

///|
/// 记录模式中的字段模式。
#derive(Debug, Eq)
pub(all) struct FieldPattern {
  name : String
  pattern : Pattern?
  is_pun : Bool
  meta : NodeMeta
}

///|
/// 映射模式中的键值模式。
#derive(Debug, Eq)
pub(all) struct MapPatternElem {
  key : Literal
  pattern : Pattern
  meta : NodeMeta
}

///|
/// 类型参数及其 trait 约束。
#derive(Debug, Eq)
pub(all) struct TypeParam {
  name : String
  constraints : Array[TypeExpr]
  meta : NodeMeta
}

///|
/// 参数传入方式。
#derive(Debug, Eq)
pub(all) enum ParamKind {
  Positional
  Labelled
  Default
  Optional
}

///|
/// 函数参数。
#derive(Debug, Eq)
pub(all) struct Param {
  name : String
  pattern : Pattern?
  type_expr : TypeExpr?
  is_mut : Bool
  kind : ParamKind
  label : String?
  default_value : Expr?
  meta : NodeMeta
}

///|
/// 参数是否接受调用方省略实参。
pub fn param_allow_omit(param : Param) -> Bool {
  match param.kind {
    Default | Optional => true
    _ => false
  }
}

///|
/// 参数在调用点使用的标签。
pub fn param_label(param : Param) -> String? {
  match param.kind {
    Positional => None
    _ => match param.label {
      Some(label) => Some(label)
      None => Some(param.name)
    }
  }
}
