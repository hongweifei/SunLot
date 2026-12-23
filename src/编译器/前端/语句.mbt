///|
/// 语句块。
#derive(Debug, Eq)
pub(all) struct Block {
  stmts : Array[Stmt]
  tail : Expr?
  meta : NodeMeta
}

///|
/// 语句节点。
#derive(Debug, Eq)
pub(all) struct Stmt {
  kind : StmtKind
  meta : NodeMeta
}

///|
/// 语句种类。
#derive(Debug, Eq)
pub(all) enum StmtKind {
  VarDecl(VarDecl)
  ConstDecl(ConstDecl)
  Assign(AssignStmt)
  Append(AppendStmt)
  ExprStmt(Expr)
  Comment(String)
  If(IfStmt)
  Loop(LoopStmt)
  Match(MatchStmt)
  Display(Array[Expr])
  Assert(Expr)
  Evaluate(Expr)
  Sequence(Array[Stmt])
  Return(Expr?)
  Break
  BreakValue(Expr)
  Continue
  ContinueValue(Array[Expr])
  LabeledBreak(String, Expr?)
  LabeledContinue(String, Array[Expr])
  ErrorPropagate(Expr)
  Raise(Expr)
  TryCatch(TryCatchStmt)
  Cleanup(CleanupStmt)
  Block(Block)
  LocalFunction(FunctionDecl)
}

///|
pub fn stmt(kind : StmtKind, meta : NodeMeta) -> Stmt {
  { kind: kind, meta: meta }
}

///|
/// 变量定义。
#derive(Debug, Eq)
pub(all) struct VarDecl {
  name : String
  pattern : Pattern?
  type_expr : TypeExpr?
  value : Expr?
  is_mut : Bool
  visibility : Visibility
  meta : NodeMeta
}

///|
/// 常量定义。
#derive(Debug, Eq)
pub(all) struct ConstDecl {
  name : String
  type_expr : TypeExpr?
  value : Expr
  visibility : Visibility
  meta : NodeMeta
}

///|
/// 赋值语句。
#derive(Debug, Eq)
pub(all) struct AssignStmt {
  target : Expr
  op : AssignOp
  value : Expr
  meta : NodeMeta
}

///|
/// 追加语句：向表末尾追加元素或向文本末尾追加文本。
#derive(Debug, Eq)
pub(all) struct AppendStmt {
  target : Expr
  value : Expr
  meta : NodeMeta
}

///|
/// 条件语句。
#derive(Debug, Eq)
pub(all) struct IfStmt {
  condition : Expr
  then_block : Block
  else_block : Block?
  meta : NodeMeta
}

///|
/// 循环语句。
#derive(Debug, Eq)
pub(all) struct LoopStmt {
  kind : LoopStmtKind
  label : String?
  meta : NodeMeta
}

///|
/// 循环语句的种类。
#derive(Debug, Eq)
pub(all) enum LoopStmtKind {
  While(Expr, Block)
  ForIn(Pattern, Expr, Block)
  ForInPair(Pattern, Pattern, Expr, Block)
  ForRange(Pattern, Expr, Expr, RangeKind, Block)
  Forever(Block)
}

///|
/// 模式匹配语句。
#derive(Debug, Eq)
pub(all) struct MatchStmt {
  scrutinee : Expr
  arms : Array[MatchStmtArm]
  meta : NodeMeta
}

///|
/// 模式匹配语句的分支。
#derive(Debug, Eq)
pub(all) struct MatchStmtArm {
  pattern : Pattern
  guard_expr : Expr?
  body : Block
  meta : NodeMeta
}

///|
/// 错误值捕获语句：尝试执行与如果出错。
#derive(Debug, Eq)
pub(all) struct TryCatchStmt {
  body : Expr
  catches : Array[CatchArm]
  no_error_name : String?
  no_error_block : Block?
  meta : NodeMeta
}

///|
/// 错误捕获分支。
#derive(Debug, Eq)
pub(all) struct CatchArm {
  pattern : Pattern
  body : Block
  meta : NodeMeta
}

///|
/// 清理语句。
#derive(Debug, Eq)
pub(all) struct CleanupStmt {
  kind : CleanupKind
  body : Block
  meta : NodeMeta
}

///|
/// 清理语句的种类。
#derive(Debug, Eq)
pub(all) enum CleanupKind {
  Defer
  ErrDefer
  Cleanup
}
