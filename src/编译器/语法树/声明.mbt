///|
/// 引入声明的种类。
#derive(Debug, Eq)
pub(all) enum ImportKind {
  Normal
  Test
  WbTest
}

///|
/// 引入语句中的成员别名。
#derive(Debug, Eq)
pub(all) struct MemberAlias {
  source_name : String
  target_name : String
  meta : NodeMeta
}

///|
/// 引入声明。
#derive(Debug, Eq)
pub(all) struct ImportDecl {
  path : String
  package_alias : String?
  member_aliases : Array[MemberAlias]
  kind : ImportKind
  meta : NodeMeta
}

///|
/// 函数声明的种类。
#derive(Debug, Eq)
pub(all) enum FunctionKind {
  Normal
  Main
  Init
  Extern
}

///|
/// 外部函数名：动态库名与导入符号名分别保存；空库名表示使用目标默认库。
#derive(Debug, Eq)
pub(all) struct ExternName {
  library : String
  symbol : String
}

///|
/// 函数声明。
#derive(Debug, Eq)
pub(all) struct FunctionDecl {
  name : String
  kind : FunctionKind
  type_params : Array[TypeParam]
  params : Array[Param]
  return_type : TypeExpr?
  body : Block?
  visibility : Visibility
  is_async : Bool
  effect : EffectSpec?
  extern_platform : String?
  extern_name : ExternName?
  intrinsic : String?
  /// `#callsite(autofill(...))` 标注的自动填充标签名：调用点省略这些标签时由编译器补实参。
  autofill_labels : Array[String]
  meta : NodeMeta
}

///|
/// 结构体字段声明。
#derive(Debug, Eq)
pub(all) struct FieldDecl {
  name : String
  type_expr : TypeExpr
  is_mut : Bool
  visibility : Visibility
  meta : NodeMeta
}

///|
/// 结构体声明。
#derive(Debug, Eq)
pub(all) struct StructDecl {
  name : String
  type_params : Array[TypeParam]
  fields : Array[FieldDecl]
  visibility : Visibility
  derives : Array[String]
  meta : NodeMeta
}

///|
/// 枚举构造子载荷。
#derive(Debug, Eq)
pub(all) enum EnumPayload {
  Unit
  Tuple(Array[TypeExpr])
  Record(Array[FieldDecl])
}

///|
/// 枚举构造子声明。
#derive(Debug, Eq)
pub(all) struct EnumVariantDecl {
  name : String
  payload : EnumPayload
  /// 显式枚举序号（`A = 0`）的原始文本；无显式序号时为 None。
  tag : String?
  meta : NodeMeta
}

///|
/// 枚举声明。
#derive(Debug, Eq)
pub(all) struct EnumDecl {
  name : String
  type_params : Array[TypeParam]
  variants : Array[EnumVariantDecl]
  visibility : Visibility
  derives : Array[String]
  is_error : Bool
  meta : NodeMeta
}

///|
/// trait 方法签名。
#derive(Debug, Eq)
pub(all) struct MethodSig {
  name : String
  type_params : Array[TypeParam]
  params : Array[Param]
  return_type : TypeExpr?
  effect : EffectSpec?
  meta : NodeMeta
}

///|
/// trait 声明。
#derive(Debug, Eq)
pub(all) struct TraitDecl {
  name : String
  type_params : Array[TypeParam]
  super_traits : Array[TypeExpr]
  methods : Array[MethodSig]
  visibility : Visibility
  meta : NodeMeta
}

///|
/// impl 声明。
#derive(Debug, Eq)
pub(all) struct ImplDecl {
  type_params : Array[TypeParam]
  trait_type : TypeExpr?
  for_type : TypeExpr
  methods : Array[FunctionDecl]
  meta : NodeMeta
}

///|
/// 类型别名声明。
#derive(Debug, Eq)
pub(all) struct TypeAliasDecl {
  name : String
  type_params : Array[TypeParam]
  target : TypeExpr
  visibility : Visibility
  meta : NodeMeta
}

///|
/// 测试声明过滤信息：忽略标记与期望失败标记。
#derive(Debug, Eq)
pub(all) struct TestFilter {
  ignored : Bool
  expects_failure : Bool
}

///|
/// 测试声明：测试名称、过滤信息、测试体与源位置。
#derive(Debug, Eq)
pub(all) struct TestDecl {
  name : String
  filter : TestFilter
  body : Block
  meta : NodeMeta
}

///|
/// 细化类型声明。
#derive(Debug, Eq)
pub(all) struct RefinedTypeDecl {
  name : String
  type_params : Array[TypeParam]
  base_type : TypeExpr
  value_name : String
  compile_time : Bool
  body : Block
  meta : NodeMeta
}

///|
/// 顶层项节点。
#derive(Debug, Eq)
pub(all) struct TopItem {
  kind : TopItemKind
  meta : NodeMeta
}

///|
/// 再导出声明：把导入包中的值、类型或特质以本包名义公开。
#derive(Debug, Eq)
pub(all) struct UsingDecl {
  path : String
  package_alias : String?
  values : Array[String]
  types : Array[String]
  traits : Array[String]
  visibility : Visibility
  meta : NodeMeta
}

///|
/// 顶层项种类。
#derive(Debug, Eq)
pub(all) enum TopItemKind {
  Using(UsingDecl)
  Import(ImportDecl)
  Function(FunctionDecl)
  Struct(StructDecl)
  Enum(EnumDecl)
  ErrorType(EnumDecl)
  Trait(TraitDecl)
  Impl(ImplDecl)
  TypeAlias(TypeAliasDecl)
  VarDecl(VarDecl)
  ConstDecl(ConstDecl)
  Statement(Stmt)
  PublicList(Array[String])
  ModuleInit(Block)
  RefinedType(RefinedTypeDecl)
  Test(TestDecl)
}

///|
/// 单个源文件解析得到的包节点。
#derive(Debug, Eq)
pub(all) struct PackageNode {
  name : String?
  items : Array[TopItem]
  meta : NodeMeta
}

///|
/// 模块节点：把多个包节点归入一个模块。
#derive(Debug, Eq)
pub(all) struct ModuleNode {
  name : String?
  packages : Array[PackageNode]
  meta : NodeMeta
}
