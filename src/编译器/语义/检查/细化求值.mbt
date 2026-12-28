///|
/// 细化类型编译时校验：谓词纯度检查与完整语句组常量求值。

/// 编译期校验值。
enum ConstValue {
  CUnit
  CBool(Bool)
  CInt(Int64)
  CFloat(Double)
  CChar(Int)
  CText(String)
  CBytes(String)
  CBigInt(String)
  CArray(Array[ConstValue])
  CMap(Array[(ConstValue, ConstValue)])
  CRecord(String, Map[String, ConstValue])
  CEnum(String, String, Int, Map[String, ConstValue], Array[ConstValue])
  CTuple(Array[ConstValue])
}

/// 编译期校验控制流与错误。
suberror ConstEval {
  EvalError(String)
  EvalReturn(ConstValue)
  EvalBreak
  EvalContinue
}

/// 编译期校验求值上下文。
struct ConstEvalContext {
  consts : Map[String, @ast.Expr]
  enum_orders : Map[String, Int]
  mut steps : Int
  step_limit : Int
}

fn new_const_eval_context(
  consts : Map[String, @ast.Expr],
) -> ConstEvalContext {
  {
    consts,
    enum_orders: Map([]),
    steps: 0,
    step_limit: 500000,
  }
}

fn ConstEvalContext::bump(self : ConstEvalContext) -> Unit raise ConstEval {
  self.steps = self.steps + 1
  if self.steps > self.step_limit {
    raise EvalError("常量求值步数超出上限")
  }
}

fn is_pure_builtin_name(name : String) -> Bool {
  match name {
    "长度" | "文本长度" | "文本" | "数值" | "整数" | "长整数" | "真伪" |
    "类型" => true
    _ => false
  }
}

/// 判断编译时谓词是否只含允许的声明、控制流与纯运算。
fn compile_predicate_is_pure(block : @ast.Block) -> Bool {
  for stmt in block.stmts {
    if !compile_stmt_is_pure(stmt) {
      return false
    }
  }
  match block.tail {
    Some(expr) => compile_expr_is_pure(expr)
    None => true
  }
}

fn compile_stmt_is_pure(stmt : @ast.Stmt) -> Bool {
  match stmt.kind {
    @ast.StmtKind::Comment(_) => true
    @ast.StmtKind::VarDecl(decl) => match decl.value {
      Some(value) => compile_expr_is_pure(value)
      None => true
    }
    @ast.StmtKind::ConstDecl(decl) => compile_expr_is_pure(decl.value)
    @ast.StmtKind::Assign(assign) =>
      compile_expr_is_pure(assign.target) && compile_expr_is_pure(assign.value)
    @ast.StmtKind::Append(append) =>
      compile_expr_is_pure(append.target) && compile_expr_is_pure(append.value)
    @ast.StmtKind::ExprStmt(expr) | @ast.StmtKind::Evaluate(expr) |
    @ast.StmtKind::Assert(expr) => compile_expr_is_pure(expr)
    @ast.StmtKind::If(if_stmt) =>
      compile_expr_is_pure(if_stmt.condition) &&
      compile_block_is_pure(if_stmt.then_block) &&
      (match if_stmt.else_block {
        Some(block) => compile_block_is_pure(block)
        None => true
      })
    @ast.StmtKind::Loop(loop_stmt) => match loop_stmt.kind {
      @ast.LoopStmtKind::While(cond, body) =>
        compile_expr_is_pure(cond) && compile_block_is_pure(body)
      @ast.LoopStmtKind::ForIn(_, src, body) =>
        compile_expr_is_pure(src) && compile_block_is_pure(body)
      @ast.LoopStmtKind::ForRange(_, start, end, _, body) =>
        compile_expr_is_pure(start) && compile_expr_is_pure(end) &&
        compile_block_is_pure(body)
      @ast.LoopStmtKind::Forever(body) => compile_block_is_pure(body)
      _ => false
    }
    @ast.StmtKind::Return(value) => match value {
      Some(expr) => compile_expr_is_pure(expr)
      None => true
    }
    @ast.StmtKind::Break | @ast.StmtKind::Continue => true
    @ast.StmtKind::Sequence(stmts) => {
      let mut ok = true
      for item in stmts {
        if ok && !compile_stmt_is_pure(item) {
          ok = false
        }
      }
      ok
    }
    @ast.StmtKind::Block(block) => compile_block_is_pure(block)
    _ => false
  }
}

fn compile_block_is_pure(block : @ast.Block) -> Bool {
  compile_predicate_is_pure(block)
}

fn compile_expr_is_pure(expr : @ast.Expr) -> Bool {
  match expr.kind {
    @ast.ExprKind::Literal(_) => true
    @ast.ExprKind::Var(_) => true
    @ast.ExprKind::Unary(unary) => compile_expr_is_pure(unary.operand)
    @ast.ExprKind::Binary(binary) =>
      compile_expr_is_pure(binary.left) && compile_expr_is_pure(binary.right)
    @ast.ExprKind::Call(call) => match call.callee.kind {
      @ast.ExprKind::Var(name) =>
        is_pure_builtin_name(name) && {
          let mut ok = true
          for arg in call.args {
            if ok && !compile_expr_is_pure(arg) {
              ok = false
            }
          }
          ok
        }
      _ => false
    }
    @ast.ExprKind::Member(member) => compile_expr_is_pure(member.object)
    @ast.ExprKind::Index(index) =>
      compile_expr_is_pure(index.object) && compile_expr_is_pure(index.index)
    @ast.ExprKind::ArrayLiteral(array) => {
      let mut ok = true
      for element in array.elements {
        if ok && !compile_expr_is_pure(element) {
          ok = false
        }
      }
      ok
    }
    @ast.ExprKind::MapLiteral(map) => {
      let mut ok = true
      for entry in map.entries {
        if ok && (!compile_expr_is_pure(entry.key) ||
          !compile_expr_is_pure(entry.value)) {
          ok = false
        }
      }
      ok
    }
    @ast.ExprKind::StructLiteral(lit) => {
      let mut ok = match lit.spread {
        Some(spread) => compile_expr_is_pure(spread)
        None => true
      }
      for field in lit.fields {
        if ok && !compile_expr_is_pure(field.value) {
          ok = false
        }
      }
      ok
    }
    @ast.ExprKind::EnumLiteral(lit) => {
      let mut ok = true
      for field in lit.fields {
        if ok && !compile_expr_is_pure(field.value) {
          ok = false
        }
      }
      ok
    }
    @ast.ExprKind::Tuple(items) => {
      let mut ok = true
      for item in items {
        if ok && !compile_expr_is_pure(item) {
          ok = false
        }
      }
      ok
    }
    @ast.ExprKind::Conversion(conversion) =>
      compile_expr_is_pure(conversion.expr)
    @ast.ExprKind::IfExpr(if_expr) =>
      compile_expr_is_pure(if_expr.condition) &&
      compile_block_is_pure(if_expr.then_block) &&
      (match if_expr.else_block {
        Some(block) => compile_block_is_pure(block)
        None => true
      })
    @ast.ExprKind::BlockExpr(block) => compile_block_is_pure(block)
    @ast.ExprKind::IsExpr(is_expr) => compile_expr_is_pure(is_expr.expr)
    @ast.ExprKind::Constraint(c) => compile_expr_is_pure(c.expr)
    _ => false
  }
}

fn const_value_as_bool(value : ConstValue) -> Bool raise ConstEval {
  match value {
    CBool(flag) => flag
    _ => raise EvalError("条件必须为真伪值")
  }
}

fn const_value_as_int(value : ConstValue) -> Int64 raise ConstEval {
  match value {
    CInt(value) => value
    CChar(code) => code.to_int64()
    _ => raise EvalError("需要整数")
  }
}

fn const_value_as_float(value : ConstValue) -> Double raise ConstEval {
  match value {
    CFloat(value) => value
    CInt(value) => value.to_double()
    _ => raise EvalError("需要数值")
  }
}

fn const_value_text(value : ConstValue) -> String? {
  match value {
    CText(text) => Some(text)
    _ => None
  }
}

fn const_text_equal(left : String, right : String) -> Bool {
  left == right
}

fn const_values_equal(left : ConstValue, right : ConstValue) -> Bool {
  match (left, right) {
    (CUnit, CUnit) => true
    (CBool(a), CBool(b)) => a == b
    (CInt(a), CInt(b)) => a == b
    (CInt(a), CFloat(b)) => a.to_double() == b
    (CFloat(a), CInt(b)) => a == b.to_double()
    (CFloat(a), CFloat(b)) => a == b
    (CChar(a), CChar(b)) => a == b
    (CText(a), CText(b)) => const_text_equal(a, b)
    (CBytes(a), CBytes(b)) => a == b
    (CBigInt(a), CBigInt(b)) => a == b
    (CArray(a), CArray(b)) => {
      if a.length() != b.length() {
        false
      } else {
        let mut same = true
        for i in 0..<a.length() {
          if same && !const_values_equal(a[i], b[i]) {
            same = false
          }
        }
        same
      }
    }
    (CMap(a), CMap(b)) => {
      if a.length() != b.length() {
        false
      } else {
        let mut same = true
        for i in 0..<a.length() {
          if same && (!const_values_equal(a[i].0, b[i].0) ||
            !const_values_equal(a[i].1, b[i].1)) {
            same = false
          }
        }
        same
      }
    }
    (CRecord(an, af), CRecord(bn, bf)) => {
      if an != bn || af.keys().length() != bf.keys().length() {
        false
      } else {
        let mut same = true
        for key in af.keys() {
          match (af.get(key), bf.get(key)) {
            (Some(av), Some(bv)) =>
              if !const_values_equal(av, bv) {
                same = false
              }
            _ => same = false
          }
        }
        same
      }
    }
    (CEnum(at, ac, _, af, ap), CEnum(bt, bc, _, bf, bp)) =>
      at == bt && ac == bc && const_fields_equal(af, bf) &&
      const_array_equal(ap, bp)
    (CTuple(a), CTuple(b)) => const_array_equal(a, b)
    _ => false
  }
}

fn const_array_equal(a : Array[ConstValue], b : Array[ConstValue]) -> Bool {
  if a.length() != b.length() {
    false
  } else {
    let mut same = true
    for i in 0..<a.length() {
      if same && !const_values_equal(a[i], b[i]) {
        same = false
      }
    }
    same
  }
}

fn const_fields_equal(
  a : Map[String, ConstValue],
  b : Map[String, ConstValue],
) -> Bool {
  if a.keys().length() != b.keys().length() {
    false
  } else {
    let mut same = true
    for key in a.keys() {
      match (a.get(key), b.get(key)) {
        (Some(av), Some(bv)) =>
          if !const_values_equal(av, bv) {
            same = false
          }
        _ => same = false
      }
    }
    same
  }
}

fn const_compare_values(
  left : ConstValue,
  right : ConstValue,
) -> Int raise ConstEval {
  match (left, right) {
    (CInt(a), CInt(b)) => if a < b { -1 } else if a > b { 1 } else { 0 }
    (CFloat(a), CFloat(b)) => if a < b { -1 } else if a > b { 1 } else { 0 }
    (CInt(a), CFloat(b)) => {
      let value = a.to_double()
      if value < b { -1 } else if value > b { 1 } else { 0 }
    }
    (CFloat(a), CInt(b)) => {
      let value = b.to_double()
      if a < value { -1 } else if a > value { 1 } else { 0 }
    }
    (CText(a), CText(b)) => {
      let left_codes = a.to_array().map(fn(ch) { ch.to_int() })
      let right_codes = b.to_array().map(fn(ch) { ch.to_int() })
      let count = if left_codes.length() < right_codes.length() {
        left_codes.length()
      } else {
        right_codes.length()
      }
      let mut result = 0
      let mut index = 0
      while index < count && result == 0 {
        if left_codes[index] < right_codes[index] {
          result = -1
        } else if left_codes[index] > right_codes[index] {
          result = 1
        }
        index = index + 1
      }
      if result == 0 {
        if left_codes.length() < right_codes.length() {
          result = -1
        } else if left_codes.length() > right_codes.length() {
          result = 1
        }
      }
      result
    }
    (CChar(a), CChar(b)) => if a < b { -1 } else if a > b { 1 } else { 0 }
    _ => raise EvalError("值不可比较")
  }
}

fn eval_const_binary(
  op : @ast.BinaryOp,
  left : ConstValue,
  right : ConstValue,
) -> ConstValue raise ConstEval {
  match op {
    @ast.BinaryOp::Add => match (left, right) {
      (CInt(a), CInt(b)) => CInt(a + b)
      (CFloat(a), CFloat(b)) => CFloat(a + b)
      (CInt(a), CFloat(b)) => CFloat(a.to_double() + b)
      (CFloat(a), CInt(b)) => CFloat(a + b.to_double())
      (CText(a), CText(b)) => CText(a + b)
      _ => raise EvalError("加运算需要数值或文本")
    }
    @ast.BinaryOp::Sub => match (left, right) {
      (CInt(a), CInt(b)) => CInt(a - b)
      (CFloat(a), CFloat(b)) => CFloat(a - b)
      (CInt(a), CFloat(b)) => CFloat(a.to_double() - b)
      (CFloat(a), CInt(b)) => CFloat(a - b.to_double())
      _ => raise EvalError("减运算需要数值")
    }
    @ast.BinaryOp::Mul => match (left, right) {
      (CInt(a), CInt(b)) => CInt(a * b)
      (CFloat(a), CFloat(b)) => CFloat(a * b)
      (CInt(a), CFloat(b)) => CFloat(a.to_double() * b)
      (CFloat(a), CInt(b)) => CFloat(a * b.to_double())
      _ => raise EvalError("乘运算需要数值")
    }
    @ast.BinaryOp::Div => match (left, right) {
      (CInt(a), CInt(b)) => if b == 0L {
        raise EvalError("整数除零")
      } else {
        CInt(a / b)
      }
      (CFloat(a), CFloat(b)) => CFloat(a / b)
      (CInt(a), CFloat(b)) => CFloat(a.to_double() / b)
      (CFloat(a), CInt(b)) => CFloat(a / b.to_double())
      _ => raise EvalError("除运算需要数值")
    }
    @ast.BinaryOp::Mod => match (left, right) {
      (CInt(a), CInt(b)) => if b == 0L {
        raise EvalError("整数除零")
      } else {
        CInt(a % b)
      }
      _ => raise EvalError("取余运算需要整数")
    }
    @ast.BinaryOp::BitAnd => CInt(
      const_value_as_int(left) & const_value_as_int(right),
    )
    @ast.BinaryOp::BitOr => CInt(
      const_value_as_int(left) | const_value_as_int(right),
    )
    @ast.BinaryOp::BitXor => CInt(
      const_value_as_int(left) ^ const_value_as_int(right),
    )
    @ast.BinaryOp::Shl => CInt(
      const_value_as_int(left) << const_value_as_int(right).to_int(),
    )
    @ast.BinaryOp::Shr => CInt(
      const_value_as_int(left) >> const_value_as_int(right).to_int(),
    )
    @ast.BinaryOp::Eq => CBool(const_values_equal(left, right))
    @ast.BinaryOp::Ne => CBool(!const_values_equal(left, right))
    @ast.BinaryOp::Lt => CBool(const_compare_values(left, right) < 0)
    @ast.BinaryOp::Le => CBool(const_compare_values(left, right) <= 0)
    @ast.BinaryOp::Gt => CBool(const_compare_values(left, right) > 0)
    @ast.BinaryOp::Ge => CBool(const_compare_values(left, right) >= 0)
    @ast.BinaryOp::And =>
      if !const_value_as_bool(left) {
        CBool(false)
      } else {
        CBool(const_value_as_bool(right))
      }
    @ast.BinaryOp::Or =>
      if const_value_as_bool(left) {
        CBool(true)
      } else {
        CBool(const_value_as_bool(right))
      }
  }
}

fn eval_const_unary(
  op : @ast.UnaryOp,
  value : ConstValue,
) -> ConstValue raise ConstEval {
  match op {
    @ast.UnaryOp::Neg => match value {
      CInt(v) => CInt(-v)
      CFloat(v) => CFloat(-v)
      _ => raise EvalError("负运算需要数值")
    }
    @ast.UnaryOp::Pos => value
    @ast.UnaryOp::Not => CBool(!const_value_as_bool(value))
    @ast.UnaryOp::BitNot => CInt(-1L - const_value_as_int(value))
  }
}

fn ConstEvalContext::lookup_constant(
  self : ConstEvalContext,
  name : String,
) -> ConstValue? raise ConstEval {
  match self.consts.get(name) {
    Some(expr) => {
      let env : Map[String, ConstValue] = Map([])
      Some(self.eval_expr(env, expr))
    }
    None => None
  }
}

fn ConstEvalContext::eval_expr(
  self : ConstEvalContext,
  env : Map[String, ConstValue],
  expr : @ast.Expr,
) -> ConstValue raise ConstEval {
  self.bump()
  match expr.kind {
    @ast.ExprKind::Literal(lit) => match lit {
      @ast.Literal::Unit => CUnit
      @ast.Literal::Bool(value) => CBool(value)
      @ast.Literal::Int(value) => CInt(value.to_int64())
      @ast.Literal::UInt(value) => CInt(value.to_int64())
      @ast.Literal::Byte(value) => CInt(value.to_int64())
      @ast.Literal::Int64(value) => CInt(value)
      @ast.Literal::UInt64(value) => CInt(value.to_int64())
      @ast.Literal::Float(value) => CFloat(value)
      @ast.Literal::Char(value) => CChar(value.to_int())
      @ast.Literal::String(value) => CText(value)
      @ast.Literal::Bytes(value) => CBytes(value)
      @ast.Literal::BigInt(value) => CBigInt(value)
    }
    @ast.ExprKind::Var(name) => match env.get(name) {
      Some(value) => value
      None => match self.lookup_constant(name) {
        Some(value) => value
        None => raise EvalError("名称“" + name + "”不是编译期常量")
      }
    }
    @ast.ExprKind::Unary(unary) => {
      let value = self.eval_expr(env, unary.operand)
      eval_const_unary(unary.op, value)
    }
    @ast.ExprKind::Binary(binary) => match binary.op {
      @ast.BinaryOp::And => {
        let left = self.eval_expr(env, binary.left)
        if !const_value_as_bool(left) {
          CBool(false)
        } else {
          let right = self.eval_expr(env, binary.right)
          CBool(const_value_as_bool(right))
        }
      }
      @ast.BinaryOp::Or => {
        let left = self.eval_expr(env, binary.left)
        if const_value_as_bool(left) {
          CBool(true)
        } else {
          let right = self.eval_expr(env, binary.right)
          CBool(const_value_as_bool(right))
        }
      }
      _ => {
        let left = self.eval_expr(env, binary.left)
        let right = self.eval_expr(env, binary.right)
        eval_const_binary(binary.op, left, right)
      }
    }
    @ast.ExprKind::Tuple(items) => {
      let values : Array[ConstValue] = []
      for item in items {
        values.push(self.eval_expr(env, item))
      }
      CTuple(values)
    }
    @ast.ExprKind::ArrayLiteral(array) => {
      let values : Array[ConstValue] = []
      for element in array.elements {
        values.push(self.eval_expr(env, element))
      }
      CArray(values)
    }
    @ast.ExprKind::MapLiteral(map) => {
      let entries : Array[(ConstValue, ConstValue)] = []
      for entry in map.entries {
        let key = self.eval_expr(env, entry.key)
        let value = self.eval_expr(env, entry.value)
        entries.push((key, value))
      }
      CMap(entries)
    }
    @ast.ExprKind::StructLiteral(lit) => {
      let fields : Map[String, ConstValue] = Map([])
      match lit.spread {
        Some(spread) => match self.eval_expr(env, spread) {
          CRecord(_, base_fields) => {
            for key in base_fields.keys() {
              match base_fields.get(key) {
                Some(value) => fields[key] = value
                None => ()
              }
            }
          }
          _ => raise EvalError("记录展开值必须为记录")
        }
        None => ()
      }
      for field in lit.fields {
        fields[field.name] = self.eval_expr(env, field.value)
      }
      let type_name = match lit.type_name {
        Some(name) => name
        None => ""
      }
      CRecord(type_name, fields)
    }
    @ast.ExprKind::EnumLiteral(lit) => {
      let fields : Map[String, ConstValue] = Map([])
      let ordered : Array[ConstValue] = []
      for field in lit.fields {
        let value = self.eval_expr(env, field.value)
        fields[field.name] = value
        ordered.push(value)
      }
      let type_name = match lit.type_name {
        Some(name) => name
        None => ""
      }
      let order = match self.enum_orders.get(lit.constructor) {
        Some(index) => index
        None => 0
      }
      CEnum(type_name, lit.constructor, order, fields, ordered)
    }
    @ast.ExprKind::Member(member) => {
      let object = self.eval_expr(env, member.object)
      eval_const_member(object, member.member_name)
    }
    @ast.ExprKind::Index(index) => {
      let object = self.eval_expr(env, index.object)
      let key = self.eval_expr(env, index.index)
      eval_const_index(object, key)
    }
    @ast.ExprKind::Call(call) => match call.callee.kind {
      @ast.ExprKind::Var(name) => if is_pure_builtin_name(name) {
        let args : Array[ConstValue] = []
        for arg in call.args {
          args.push(self.eval_expr(env, arg))
        }
        eval_const_builtin(name, args)
      } else {
        raise EvalError("不能调用函数“" + name + "”")
      }
      _ => raise EvalError("编译期谓词不支持复杂调用")
    }
    @ast.ExprKind::Conversion(conversion) => {
      let value = self.eval_expr(env, conversion.expr)
      match conversion.type_name {
        "整数" | "Int32" | "整数32" => CInt(const_value_as_int(value))
        "长整数" | "Int64" | "整数64" => CInt(const_value_as_int(value))
        "数值" | "Double" | "浮点数" => CFloat(const_value_as_float(value))
        "文本" | "String" => match value {
          CText(_) => value
          _ => raise EvalError("无法转换为文本")
        }
        _ => value
      }
    }
    @ast.ExprKind::IfExpr(if_expr) => {
      let condition = self.eval_expr(env, if_expr.condition)
      if const_value_as_bool(condition) {
        self.eval_block(env, if_expr.then_block)
      } else {
        match if_expr.else_block {
          Some(block) => self.eval_block(env, block)
          None => CUnit
        }
      }
    }
    @ast.ExprKind::BlockExpr(block) => self.eval_block(env, block)
    @ast.ExprKind::IsExpr(is_expr) => {
      let value = self.eval_expr(env, is_expr.expr)
      match is_expr.pattern.kind {
        @ast.PatternKind::Literal(lit) => {
          let right = match lit {
            @ast.Literal::Unit => CUnit
            @ast.Literal::Bool(value) => CBool(value)
            @ast.Literal::Int(value) => CInt(value.to_int64())
            @ast.Literal::Int64(value) => CInt(value)
            @ast.Literal::Float(value) => CFloat(value)
            @ast.Literal::Char(value) => CChar(value.to_int())
            @ast.Literal::String(value) => CText(value)
            _ => CUnit
          }
          CBool(const_values_equal(value, right))
        }
        _ => raise EvalError("编译期谓词不支持该类型判断")
      }
    }
    @ast.ExprKind::Constraint(c) => self.eval_expr(env, c.expr)
    _ => raise EvalError("编译期谓词不支持该表达式")
  }
}

fn eval_const_member(
  object : ConstValue,
  name : String,
) -> ConstValue raise ConstEval {
  match object {
    CRecord(_, fields) => match fields.get(name) {
      Some(value) => value
      None => raise EvalError("记录没有字段“" + name + "”")
    }
    CEnum(_, case_name, case_order, fields, payload) => match name {
      "枚举名" => CText(case_name)
      "枚举序" => CInt(case_order.to_int64())
      _ => match fields.get(name) {
        Some(value) => value
        None => if name.length() > 0 && payload.length() > 0 {
          let index = name.length()
          if index >= 0 && index < payload.length() {
            payload[index]
          } else {
            raise EvalError("枚举没有字段“" + name + "”")
          }
        } else {
          raise EvalError("枚举没有字段“" + name + "”")
        }
      }
    }
    CArray(items) => if name == "长度" || name == "length" {
      CInt(items.length().to_int64())
    } else {
      raise EvalError("表没有成员“" + name + "”")
    }
    CText(text) => if name == "长度" || name == "length" {
      CInt(text.length().to_int64())
    } else {
      raise EvalError("文本没有成员“" + name + "”")
    }
    CBytes(text) => if name == "长度" || name == "length" {
      CInt(text.length().to_int64())
    } else {
      raise EvalError("字节串没有成员“" + name + "”")
    }
    CMap(entries) => if name == "长度" || name == "length" {
      CInt(entries.length().to_int64())
    } else {
      raise EvalError("映射没有成员“" + name + "”")
    }
    CTuple(_) => raise EvalError("元组没有成员“" + name + "”")
    _ => raise EvalError("值没有成员“" + name + "”")
  }
}

fn eval_const_index(
  object : ConstValue,
  key : ConstValue,
) -> ConstValue raise ConstEval {
  match object {
    CArray(items) => {
      let index = const_value_as_int(key).to_int()
      if index < 0 || index >= items.length() {
        raise EvalError("表下标超出范围")
      }
      items[index]
    }
    CText(text) => {
      let index = const_value_as_int(key).to_int()
      let chars = text.to_array()
      if index < 0 || index >= chars.length() {
        raise EvalError("文本下标超出范围")
      }
      CChar(chars[index].to_int())
    }
    CMap(entries) => {
      let mut found : ConstValue? = None
      for entry in entries {
        if found is None && const_values_equal(entry.0, key) {
          found = Some(entry.1)
        }
      }
      match found {
        Some(value) => value
        None => raise EvalError("映射缺少键")
      }
    }
    CTuple(items) => {
      let index = const_value_as_int(key).to_int()
      if index < 0 || index >= items.length() {
        raise EvalError("元组下标超出范围")
      }
      items[index]
    }
    _ => raise EvalError("值不支持下标访问")
  }
}

fn eval_const_builtin(
  name : String,
  args : Array[ConstValue],
) -> ConstValue raise ConstEval {
  match name {
    "长度" | "文本长度" => if args.length() == 1 {
      match args[0] {
        CText(text) => CInt(text.length().to_int64())
        CArray(items) => CInt(items.length().to_int64())
        CBytes(text) => CInt(text.length().to_int64())
        CMap(entries) => CInt(entries.length().to_int64())
        _ => raise EvalError("长度需要文本、表或映射")
      }
    } else {
      raise EvalError("长度需要一个实参")
    }
    "整数" | "长整数" => CInt(const_value_as_int(args[0]))
    "数值" => CFloat(const_value_as_float(args[0]))
    "文本" => match args[0] {
      CText(text) => CText(text)
      CInt(value) => CText(value.to_string())
      CFloat(value) => CText(value.to_string())
      CBool(value) => CText(if value { "真" } else { "假" })
      _ => raise EvalError("无法转换为文本")
    }
    "真伪" => CBool(const_value_as_bool(args[0]))
    _ => raise EvalError("不支持的编译期内建“" + name + "”")
  }
}

fn ConstEvalContext::eval_block(
  self : ConstEvalContext,
  env : Map[String, ConstValue],
  block : @ast.Block,
) -> ConstValue raise ConstEval {
  try {
    for stmt in block.stmts {
      self.eval_stmt(env, stmt)
    }
    match block.tail {
      Some(tail) => self.eval_expr(env, tail)
      None => CUnit
    }
  } catch {
    EvalReturn(value) => value
    EvalError(message) => raise EvalError(message)
    EvalBreak => raise EvalBreak
    EvalContinue => raise EvalContinue
  }
}

fn ConstEvalContext::eval_block_inner(
  self : ConstEvalContext,
  env : Map[String, ConstValue],
  block : @ast.Block,
) -> Unit raise ConstEval {
  for stmt in block.stmts {
    self.eval_stmt(env, stmt)
  }
  match block.tail {
    Some(tail) => ignore(self.eval_expr(env, tail))
    None => ()
  }
}

fn ConstEvalContext::assign_local(
  self : ConstEvalContext,
  env : Map[String, ConstValue],
  target : @ast.Expr,
  value : ConstValue,
) -> Unit raise ConstEval {
  match target.kind {
    @ast.ExprKind::Var(name) => {
      if env.get(name) is Some(_) {
        env[name] = value
      } else {
        raise EvalError("名称“" + name + "”不能改写")
      }
    }
    @ast.ExprKind::Index(index) => {
      let holder = self.eval_expr(env, index.object)
      let key = self.eval_expr(env, index.index)
      match holder {
        CArray(items) => {
          let position = const_value_as_int(key).to_int()
          if position < 0 || position >= items.length() {
            raise EvalError("表下标超出范围")
          }
          items[position] = value
        }
        _ => raise EvalError("下标改写目标不支持")
      }
    }
    _ => raise EvalError("改写目标不是编译期局部变量")
  }
}

fn ConstEvalContext::eval_stmt(
  self : ConstEvalContext,
  env : Map[String, ConstValue],
  stmt : @ast.Stmt,
) -> Unit raise ConstEval {
  self.bump()
  match stmt.kind {
    @ast.StmtKind::Comment(_) => ()
    @ast.StmtKind::VarDecl(decl) => {
      let value = match decl.value {
        Some(expr) => self.eval_expr(env, expr)
        None => CUnit
      }
      env[decl.name] = value
    }
    @ast.StmtKind::ConstDecl(decl) => {
      env[decl.name] = self.eval_expr(env, decl.value)
    }
    @ast.StmtKind::Assign(assign) => {
      let value = match assign.op {
        @ast.AssignOp::Assign => self.eval_expr(env, assign.value)
        _ => {
          let current = self.eval_expr(env, assign.target)
          let right = self.eval_expr(env, assign.value)
          let op = match assign.op {
            @ast.AssignOp::AddAssign => @ast.BinaryOp::Add
            @ast.AssignOp::SubAssign => @ast.BinaryOp::Sub
            @ast.AssignOp::MulAssign => @ast.BinaryOp::Mul
            @ast.AssignOp::DivAssign => @ast.BinaryOp::Div
            @ast.AssignOp::ModAssign => @ast.BinaryOp::Mod
            @ast.AssignOp::BitAndAssign => @ast.BinaryOp::BitAnd
            @ast.AssignOp::BitOrAssign => @ast.BinaryOp::BitOr
            @ast.AssignOp::BitXorAssign => @ast.BinaryOp::BitXor
            @ast.AssignOp::ShlAssign => @ast.BinaryOp::Shl
            @ast.AssignOp::ShrAssign => @ast.BinaryOp::Shr
            @ast.AssignOp::Assign => @ast.BinaryOp::Add
          }
          eval_const_binary(op, current, right)
        }
      }
      self.assign_local(env, assign.target, value)
    }
    @ast.StmtKind::Append(append) => {
      let holder = self.eval_expr(env, append.target)
      let value = self.eval_expr(env, append.value)
      match holder {
        CArray(items) => items.push(value)
        CText(text) => {
          let addition = match value {
            CText(piece) => piece
            _ => raise EvalError("文本追加需要文本")
          }
          self.assign_local(env, append.target, CText(text + addition))
        }
        _ => raise EvalError("追加目标必须为表或文本")
      }
    }
    @ast.StmtKind::ExprStmt(expr) | @ast.StmtKind::Evaluate(expr) => {
      ignore(self.eval_expr(env, expr))
    }
    @ast.StmtKind::Assert(expr) => if !const_value_as_bool(
      self.eval_expr(env, expr),
    ) {
      raise EvalError("断言失败")
    }
    @ast.StmtKind::If(if_stmt) => {
      let condition = self.eval_expr(env, if_stmt.condition)
      if const_value_as_bool(condition) {
        self.eval_block_inner(env, if_stmt.then_block)
      } else {
        match if_stmt.else_block {
          Some(block) => self.eval_block_inner(env, block)
          None => ()
        }
      }
    }
    @ast.StmtKind::Loop(loop_stmt) => match loop_stmt.kind {
      @ast.LoopStmtKind::While(cond, body) => {
        let mut running = true
        while running {
          self.bump()
          if const_value_as_bool(self.eval_expr(env, cond)) {
            let action = try {
              self.eval_block_inner(env, body)
              0
            } catch {
              EvalBreak => 1
              EvalContinue => 2
              EvalReturn(value) => raise EvalReturn(value)
              EvalError(message) => raise EvalError(message)
            }
            if action == 1 {
              running = false
            }
          } else {
            running = false
          }
        }
      }
      @ast.LoopStmtKind::ForRange(pattern, start, end, kind, body) => {
        let start_value = const_value_as_int(self.eval_expr(env, start))
        let end_value = const_value_as_int(self.eval_expr(env, end))
        let inclusive = kind == @ast.RangeKind::Inclusive ||
          kind == @ast.RangeKind::ReverseInclusive
        let reverse = kind == @ast.RangeKind::ReverseExclusive ||
          kind == @ast.RangeKind::ReverseInclusive
        let mut current = start_value
        let mut running = !reverse && current < end_value ||
          !reverse && inclusive && current <= end_value ||
          reverse && current > end_value ||
          reverse && inclusive && current >= end_value
        while running {
          self.bump()
          match pattern.kind {
            @ast.PatternKind::Var(name) => env[name] = CInt(current)
            _ => raise EvalError("范围循环模式必须为名称")
          }
          let action = try {
            self.eval_block_inner(env, body)
            0
          } catch {
            EvalBreak => 1
            EvalContinue => 2
            EvalReturn(value) => raise EvalReturn(value)
            EvalError(message) => raise EvalError(message)
          }
          if action == 1 {
            running = false
          } else {
            current = if reverse { current - 1L } else { current + 1L }
            running = if reverse {
              if inclusive { current >= end_value } else { current > end_value }
            } else {
              if inclusive { current <= end_value } else { current < end_value }
            }
          }
        }
      }
      @ast.LoopStmtKind::ForIn(pattern, source, body) => {
        let items = match self.eval_expr(env, source) {
          CArray(items) => items
          _ => raise EvalError("遍历循环需要常量表")
        }
        for item in items {
          self.bump()
          match pattern.kind {
            @ast.PatternKind::Var(name) => env[name] = item
            _ => raise EvalError("遍历循环模式必须为名称")
          }
          let action = try {
            self.eval_block_inner(env, body)
            0
          } catch {
            EvalBreak => 1
            EvalContinue => 2
            EvalReturn(value) => raise EvalReturn(value)
            EvalError(message) => raise EvalError(message)
          }
          if action == 1 {
            break
          }
        }
      }
      @ast.LoopStmtKind::Forever(body) => {
        let mut running = true
        while running {
          self.bump()
          let action = try {
            self.eval_block_inner(env, body)
            0
          } catch {
            EvalBreak => 1
            EvalContinue => 2
            EvalReturn(value) => raise EvalReturn(value)
            EvalError(message) => raise EvalError(message)
          }
          if action == 1 {
            running = false
          }
        }
      }
      _ => raise EvalError("编译期谓词不支持该循环")
    }
    @ast.StmtKind::Return(value) => {
      let result = match value {
        Some(expr) => self.eval_expr(env, expr)
        None => CUnit
      }
      raise EvalReturn(result)
    }
    @ast.StmtKind::Break => raise EvalBreak
    @ast.StmtKind::Continue => raise EvalContinue
    @ast.StmtKind::Sequence(stmts) => for sub in stmts {
      self.eval_stmt(env, sub)
    }
    @ast.StmtKind::Block(block) => self.eval_block_inner(env, block)
    _ => raise EvalError("编译时校验不支持该语句")
  }
}

/// 以编译期常量执行细化谓词程序。
fn eval_refinement_predicate(
  block : @ast.Block,
  value_name : String,
  value : ConstValue,
  consts : Map[String, @ast.Expr],
) -> Result[Bool, String] {
  try {
    let ctx = new_const_eval_context(consts)
    let env : Map[String, ConstValue] = Map([])
    env[value_name] = value
    let result = ctx.eval_block(env, block)
    Ok(const_value_as_bool(result))
  } catch {
    EvalError(message) => Err(message)
    EvalReturn(value) => match value {
      CBool(flag) => Ok(flag)
      _ => Err("校验程序应返回真伪")
    }
    EvalBreak => Err("跳出语句不在循环内")
    EvalContinue => Err("继续语句不在循环内")
  }
}

/// 在常量环境中求值表达式。
fn eval_constant_expression(
  expr : @ast.Expr,
  consts : Map[String, @ast.Expr],
) -> Result[ConstValue, String] {
  try {
    let ctx = new_const_eval_context(consts)
    let env : Map[String, ConstValue] = Map([])
    Ok(ctx.eval_expr(env, expr))
  } catch {
    EvalError(message) => Err(message)
    EvalReturn(value) => Ok(value)
    EvalBreak => Err("跳出语句不在循环内")
    EvalContinue => Err("继续语句不在循环内")
  }
}
