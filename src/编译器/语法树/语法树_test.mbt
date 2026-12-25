///|
test "节点元信息构造与跨度合并" {
  let m = meta("甲.sun", SourceLang::SunLot, 1, 2, 1, 6)
  assert_eq(m.file, "甲.sun")
  assert_eq(m.lang, SourceLang::SunLot)
  assert_eq(m.span.start.line, 1)
  assert_eq(m.span.start.column, 2)
  assert_eq(m.span.end.line, 1)
  assert_eq(m.span.end.column, 6)
  let start = @pub.position(2, 1)
  let end = @pub.position(2, 8)
  let from_pos = meta_of("乙.mbt", SourceLang::MoonBit, start, end)
  assert_eq(from_pos.file, "乙.mbt")
  assert_eq(from_pos.lang, SourceLang::MoonBit)
  assert_eq(from_pos.span.start.line, 2)
  assert_eq(from_pos.span.end.column, 8)
  let merged = merge_meta(m, meta("甲.sun", SourceLang::SunLot, 1, 4, 2, 3))
  assert_eq(merged.span.start.column, 2)
  assert_eq(merged.span.end.line, 2)
  assert_eq(merged.span.end.column, 3)
  let reverse = merge_meta(meta("甲.sun", SourceLang::SunLot, 3, 5, 3, 9), m)
  assert_eq(reverse.span.start.line, 1)
  assert_eq(reverse.span.end.line, 3)
  assert_eq(reverse.span.end.column, 9)
}

test "表达式与语句节点构造器" {
  let m = meta("构造.sun", SourceLang::SunLot, 1, 1, 1, 4)
  let literal : Expr = expr(ExprKind::Literal(Literal::Int(42)), m)
  assert_eq(literal.kind, ExprKind::Literal(Literal::Int(42)))
  assert_eq(literal.meta.span.end.column, 4)
  let variable : Expr = expr(ExprKind::Var("甲"), m)
  let call : Expr = expr(
    ExprKind::Call(CallExpr::{
      callee: variable,
      args: [literal],
      arg_labels: [],
      arg_optionals: [],
      style: CallStyle::Patient,
      type_args: [],
      meta: m,
    }),
    m,
  )
  match call.kind {
    ExprKind::Call(inner) => {
      assert_eq(inner.style, CallStyle::Patient)
      assert_eq(inner.args.length(), 1)
    }
    _ => assert_true(false)
  }
  let display : Stmt = stmt(StmtKind::Display([literal, call]), m)
  assert_eq(display.meta.file, "构造.sun")
  match display.kind {
    StmtKind::Display(values) => assert_eq(values.length(), 2)
    _ => assert_true(false)
  }
  let comment : Stmt = stmt(StmtKind::Comment("说明。"), m)
  match comment.kind {
    StmtKind::Comment(text) => assert_eq(text, "说明。")
    _ => assert_true(false)
  }
  let bad : ExprKind = ExprKind::Literal(Literal::String("文本"))
  let rebuilt : Expr = expr(bad, m)
  assert_eq(rebuilt.meta.lang, SourceLang::SunLot)
}
