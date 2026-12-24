// SunLot 语义层 · 职责：固定名称的编译期常量约束、循环引用检测与模块初始化禁用构造。

///|
/// 固定名称初值允许的纯表达式检查。
/// 返回诊断说明与位置；允许字面量、其他固定名称、标量运算、比较、逻辑、
/// 显式转换、枚举字面量以及不含可变容器的记录与元组字面量。
fn constant_expr_problem(expr : @ast.Expr) -> (String, @ast.NodeMeta)? {
  match expr.kind {
    @ast.ExprKind::Literal(_) => None
    @ast.ExprKind::Var(_) => None
    @ast.ExprKind::Unary(un) => constant_expr_problem(un.operand)
    @ast.ExprKind::Binary(bin) =>
      match constant_expr_problem(bin.left) {
        Some(problem) => Some(problem)
        None => constant_expr_problem(bin.right)
      }
    @ast.ExprKind::Conversion(conversion) => constant_expr_problem(conversion.expr)
    @ast.ExprKind::Tuple(items) => constant_items_problem(items)
    @ast.ExprKind::EnumLiteral(lit) => constant_fields_problem(lit.fields)
    @ast.ExprKind::StructLiteral(lit) => {
      match lit.spread {
        Some(spread) => Some(("固定名称初值不能使用记录展开。", spread.meta))
        None => constant_fields_problem(lit.fields)
      }
    }
    @ast.ExprKind::StringInterp(_) =>
      Some(("固定名称初值不能使用文本插值，只能使用字符串字面量。", expr.meta))
    @ast.ExprKind::Call(_) =>
      Some(("固定名称初值不能调用函数或构造子。", expr.meta))
    @ast.ExprKind::ArrayLiteral(_) =>
      Some(("固定名称初值不能分配表。", expr.meta))
    @ast.ExprKind::MapLiteral(_) =>
      Some(("固定名称初值不能分配映射。", expr.meta))
    @ast.ExprKind::Member(_) =>
      Some(("固定名称初值不能读取成员或字段。", expr.meta))
    @ast.ExprKind::Index(_) =>
      Some(("固定名称初值不能按下标取值。", expr.meta))
    @ast.ExprKind::Slice(_) =>
      Some(("固定名称初值不能生成切片或视图。", expr.meta))
    @ast.ExprKind::IfExpr(_) | @ast.ExprKind::MatchExpr(_) | @ast.ExprKind::BlockExpr(_) =>
      Some(("固定名称初值不能包含分支或语句组求值。", expr.meta))
    @ast.ExprKind::Closure(_) | @ast.ExprKind::FunctionRef(_) =>
      Some(("固定名称初值不能产生函数值或闭包。", expr.meta))
    @ast.ExprKind::Propagate(_) | @ast.ExprKind::TryExpr(_) =>
      Some(("固定名称初值不能包含错误传播或错误处理。", expr.meta))
    @ast.ExprKind::Range(_) | @ast.ExprKind::ListComprehension(_)
    | @ast.ExprKind::ArraySpreadLiteral(_) | @ast.ExprKind::IterLiteral(_)
    | @ast.ExprKind::FoldLoop(_) | @ast.ExprKind::ForLoop(_)
    | @ast.ExprKind::RegexLiteral(_) | @ast.ExprKind::RegexMatch(_)
    | @ast.ExprKind::LexMatch(_) =>
      Some(("固定名称初值不能包含循环、迭代或正则构造。", expr.meta))
    @ast.ExprKind::IsExpr(_) | @ast.ExprKind::Constraint(_)
    | @ast.ExprKind::PackageRef(_) =>
      Some(("固定名称初值不能包含该表达式构造。", expr.meta))
  }
}

fn constant_fields_problem(fields : Array[@ast.FieldInit]) -> (String, @ast.NodeMeta)? {
  for field in fields {
    match constant_expr_problem(field.value) {
      Some(problem) => return Some(problem)
      None => ()
    }
  }
  None
}

fn constant_items_problem(items : Array[@ast.Expr]) -> (String, @ast.NodeMeta)? {
  for item in items {
    match constant_expr_problem(item) {
      Some(problem) => return Some(problem)
      None => ()
    }
  }
  None
}

///|
/// 收集表达式中引用的同包顶层固定名称。
fn constant_references(expr : @ast.Expr, out : Map[String, Unit]) -> Unit {
  match expr.kind {
    @ast.ExprKind::Var(name) => out[name] = ()
    @ast.ExprKind::Unary(un) => constant_references(un.operand, out)
    @ast.ExprKind::Binary(bin) => {
      constant_references(bin.left, out)
      constant_references(bin.right, out)
    }
    @ast.ExprKind::Conversion(conversion) => constant_references(conversion.expr, out)
    @ast.ExprKind::Tuple(items) => {
      for item in items {
        constant_references(item, out)
      }
    }
    @ast.ExprKind::EnumLiteral(lit) => {
      for field in lit.fields {
        constant_references(field.value, out)
      }
    }
    @ast.ExprKind::StructLiteral(lit) => {
      for field in lit.fields {
        constant_references(field.value, out)
      }
      match lit.spread {
        Some(spread) => constant_references(spread, out)
        None => ()
      }
    }
    _ => ()
  }
}

///|
/// 以深度优先遍历检测固定名称之间的循环引用。
fn constant_cycle_check(
  name : String,
  declarations : Map[String, @ast.ConstDecl],
  visiting : Map[String, Unit],
  visited : Map[String, Unit],
) -> (String, @ast.NodeMeta)? {
  if visited.get(name) is Some(_) {
    return None
  }
  if visiting.get(name) is Some(_) {
    let decl = declarations[name]
    return Some(("固定名称“" + name + "”存在循环引用。", decl.meta))
  }
  let decl = match declarations.get(name) {
    Some(found) => found
    None => return None
  }
  visiting[name] = ()
  let refs : Map[String, Unit] = Map([])
  constant_references(decl.value, refs)
  for referenced in refs.keys() {
    if declarations.get(referenced) is Some(_) {
      match constant_cycle_check(referenced, declarations, visiting, visited) {
        Some(problem) => return Some(problem)
        None => ()
      }
    }
  }
  visiting.remove(name)
  visited[name] = ()
  None
}

///|
/// 校验一个顶层固定名称的初值并检测循环引用。
fn Checker::validate_global_const(
  self : Checker,
  decl : @ast.ConstDecl,
  declarations : Map[String, @ast.ConstDecl],
) -> Unit raise SemanticError {
  match constant_expr_problem(decl.value) {
    Some((message, meta)) =>
      raise SemanticError(meta_diagnostic(meta, SE_SIGNATURE_ANNOTATION, message))
    None => ()
  }
  match constant_cycle_check(decl.name, declarations, Map([]), Map([])) {
    Some((message, meta)) =>
      raise SemanticError(meta_diagnostic(meta, SE_DECLARATION, message))
    None => ()
  }
}

///|
/// 校验局部固定名称初值；局部初值只能引用已登记的固定名称。
fn Checker::validate_local_const(self : Checker, decl : @ast.ConstDecl) -> Unit raise SemanticError {
  let _ = self
  match constant_expr_problem(decl.value) {
    Some((message, meta)) =>
      raise SemanticError(meta_diagnostic(meta, SE_SIGNATURE_ANNOTATION, message))
    None => ()
  }
}

///|
/// 模块初始化中禁止的语句与未处理错误。
fn module_init_forbidden(stmt : @ast.Stmt) -> (String, @ast.NodeMeta)? {
  match stmt.kind {
    @ast.StmtKind::Return(_) => Some(("模块初始化不得使用「返回」。", stmt.meta))
    @ast.StmtKind::Break | @ast.StmtKind::BreakValue(_) =>
      Some(("模块初始化不得使用「跳出」。", stmt.meta))
    @ast.StmtKind::Continue | @ast.StmtKind::ContinueValue(_) =>
      Some(("模块初始化不得使用「继续」。", stmt.meta))
    @ast.StmtKind::LabeledBreak(_, _) | @ast.StmtKind::LabeledContinue(_, _) =>
      Some(("模块初始化不得使用带标签的循环控制。", stmt.meta))
    @ast.StmtKind::Raise(_) => Some(("模块初始化不得使用「报错」。", stmt.meta))
    @ast.StmtKind::ErrorPropagate(_) =>
      Some(("模块初始化不得传播错误，必须使用「尝试执行」处理。", stmt.meta))
    @ast.StmtKind::Cleanup(_) => Some(("模块初始化不得使用「离开时」等清理语句。", stmt.meta))
    @ast.StmtKind::If(if_stmt) => {
      match module_init_block_forbidden(if_stmt.then_block) {
        Some(problem) => Some(problem)
        None => match if_stmt.else_block {
          Some(block) => module_init_block_forbidden(block)
          None => None
        }
      }
    }
    @ast.StmtKind::Loop(loop_stmt) => {
      match loop_stmt.kind {
        @ast.LoopStmtKind::While(_, block) => module_init_block_forbidden(block)
        @ast.LoopStmtKind::ForIn(_, _, block) => module_init_block_forbidden(block)
        @ast.LoopStmtKind::ForInPair(_, _, _, block) => module_init_block_forbidden(block)
        @ast.LoopStmtKind::ForRange(_, _, _, _, block) => module_init_block_forbidden(block)
        @ast.LoopStmtKind::Forever(block) => module_init_block_forbidden(block)
      }
    }
    @ast.StmtKind::Match(match_stmt) => {
      for arm in match_stmt.arms {
        match module_init_block_forbidden(arm.body) {
          Some(problem) => return Some(problem)
          None => ()
        }
      }
      None
    }
    @ast.StmtKind::TryCatch(try_catch) => {
      if try_catch.catches.length() == 0 && try_catch.no_error_block is None {
        return Some(("模块初始化中的「尝试执行」必须处理错误。", stmt.meta))
      }
      for arm in try_catch.catches {
        match module_init_block_forbidden(arm.body) {
          Some(problem) => return Some(problem)
          None => ()
        }
      }
      match try_catch.no_error_block {
        Some(block) => module_init_block_forbidden(block)
        None => None
      }
    }
    @ast.StmtKind::Block(block) => module_init_block_forbidden(block)
    @ast.StmtKind::Sequence(stmts) => {
      for inner in stmts {
        match module_init_forbidden(inner) {
          Some(problem) => return Some(problem)
          None => ()
        }
      }
      None
    }
    @ast.StmtKind::LocalFunction(_) => None
    _ => None
  }
}

fn module_init_block_forbidden(block : @ast.Block) -> (String, @ast.NodeMeta)? {
  for stmt in block.stmts {
    match module_init_forbidden(stmt) {
      Some(problem) => return Some(problem)
      None => ()
    }
  }
  None
}
