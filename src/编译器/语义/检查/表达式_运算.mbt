// SunLot 语义层 · 职责：二元运算、一元运算、类型判断与类型转换检查。

///|
/// 运算符中文显示。
fn binary_op_text(op : @ast.BinaryOp) -> String {
  match op {
    @ast.BinaryOp::Add => "＋"
    @ast.BinaryOp::Sub => "－"
    @ast.BinaryOp::Mul => "×"
    @ast.BinaryOp::Div => "÷"
    @ast.BinaryOp::Mod => "％"
    @ast.BinaryOp::Eq => "＝"
    @ast.BinaryOp::Ne => "≠"
    @ast.BinaryOp::Lt => "＜"
    @ast.BinaryOp::Le => "≤"
    @ast.BinaryOp::Gt => "＞"
    @ast.BinaryOp::Ge => "≥"
    @ast.BinaryOp::And => "∧"
    @ast.BinaryOp::Or => "∨"
    @ast.BinaryOp::BitAnd => "＆"
    @ast.BinaryOp::BitOr => "｜"
    @ast.BinaryOp::BitXor => "＾"
    @ast.BinaryOp::Shl => "≪"
    @ast.BinaryOp::Shr => "≫"
  }
}

///|
/// 整数位宽数值。
fn int_width_number(width : IntWidth) -> Int {
  match width {
    Bits8 => 8
    Bits16 => 16
    Bits32 => 32
    Bits64 => 64
  }
}

///|
/// 整数提升：宽度不同时取较宽者；同宽不同符号性要求显式转换。
fn promote_integers(left : IntType, right : IntType) -> IntType? {
  if left == right {
    Some(left)
  } else {
    let left_width = int_width_number(left.width)
    let right_width = int_width_number(right.width)
    if left_width > right_width {
      Some(left)
    } else if right_width > left_width {
      Some(right)
    } else {
      None
    }
  }
}

///|
/// 判断特质约束是否包含指定名称的特质，父特质按声明传递。
fn Checker::trait_named(
  self : Checker,
  constraint : NamedTypeId,
  trait_name : String,
) -> Bool {
  if constraint.name == trait_name || constraint.display_name == trait_name {
    return true
  }
  match self.traits.get(constraint.key()) {
    Some(info) => {
      for super_id in info.super_traits {
        if self.trait_named(super_id, trait_name) {
          return true
        }
      }
      false
    }
    None => false
  }
}

///|
/// 判断当前函数类型参数是否带有指定特质约束。
fn Checker::generic_param_has_trait(
  self : Checker,
  param_name : String,
  trait_name : String,
) -> Bool {
  let constraints : Array[NamedTypeId] = match self.functions.get(
    self.current_function_symbol,
  ) {
    Some(info) => match info.type_param_constraints.get(param_name) {
      Some(items) => items
      None => []
    }
    None => []
  }
  let mut found = false
  for trait_id in constraints {
    if self.trait_named(trait_id, trait_name) {
      found = true
    }
  }
  found
}

///|
/// 检查相等比较两侧类型，覆盖二元比较与断言相等。
fn Checker::require_equality_type(
  self : Checker,
  ty : Type,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  let resolved = self.subst.apply(ty)
  match resolved {
    Any | Bool | Char | Text | StringView | Byte | Bytes | BytesView | Unit | ErrorType | Int(_) | Float(_) |
    Struct(_) | StructInst(_, _) | Enum(_) | EnumInst(_, _) | NamedError(_) | NamedErrorInst(_, _) |
    BigInt | TypeVar(_) => ()
    Refined(_, base) => self.require_equality_type(base, meta)
    GenericParam(param_name) => if !self.generic_param_has_trait(
      param_name, "Eq",
    ) && !self.generic_param_has_trait(param_name, "Compare") {
      raise SemanticError(
        meta_diagnostic(
          meta, SE_OPERATOR_TYPE,
          "类型参数“" + param_name + "”缺少 Eq 或 Compare 约束，不能进行相等比较",
        ),
      )
    }
    Option(inner) => self.require_equality_type(inner, meta)
    Result(ok, err) => {
      self.require_equality_type(ok, meta)
      self.require_equality_type(err, meta)
    }
    Ref(inner) => self.require_equality_type(inner, meta)
    Array(inner) | FixedArray(inner) | ArrayView(inner) |
    ArrayViewMut(inner) => self.require_equality_type(inner, meta)
    Map(key, value) => {
      self.require_equality_type(key, meta)
      self.require_equality_type(value, meta)
    }
    Tuple(items) => for item in items {
      self.require_equality_type(item, meta)
    }
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_OPERATOR_TYPE,
        "类型“" + type_text(resolved) + "”不支持相等比较",
      ),
    )
  }
}

///|
/// 判断类型是否具有指定内置特质的实现。
fn Checker::has_named_trait_impl(self : Checker, ty : Type, trait_name : String) -> Bool {
  let trait_id = NamedTypeId::{
    pkg: "moonbitlang/core/builtin",
    name: trait_name,
    display_name: trait_name,
  }
  let key = trait_id.key() + "::" + type_identity_key(ty)
  self.trait_impls.get(key) is Some(_)
}

///|
/// 取二元运算符对应的内置特质名；非算术/位运算符返回 None。
fn binary_operator_trait_name(op : @ast.BinaryOp) -> String? {
  match op {
    @ast.BinaryOp::Add => Some("Add")
    @ast.BinaryOp::Sub => Some("Sub")
    @ast.BinaryOp::Mul => Some("Mul")
    @ast.BinaryOp::Div => Some("Div")
    @ast.BinaryOp::Mod => Some("Mod")
    @ast.BinaryOp::BitAnd => Some("BitAnd")
    @ast.BinaryOp::BitOr => Some("BitOr")
    @ast.BinaryOp::BitXor => Some("BitXOr")
    @ast.BinaryOp::Shl => Some("Shl")
    @ast.BinaryOp::Shr => Some("Shr")
    @ast.BinaryOp::Lt | @ast.BinaryOp::Le | @ast.BinaryOp::Gt |
    @ast.BinaryOp::Ge => Some("Compare")
    _ => None
  }
}

///|
/// 按运算符对应内置特质的实现推导结果类型；无实现时返回 None。
fn Checker::binary_operator_trait_result(
  self : Checker,
  op : @ast.BinaryOp,
  left : Type,
  right : Type,
) -> Type? {
  match binary_operator_trait_name(op) {
    None => None
    Some(trait_name) => match op {
      @ast.BinaryOp::Shl | @ast.BinaryOp::Shr =>
        if type_equal(right, signed_int(Bits32)) {
          match left {
            GenericParam(param_name) =>
              if self.generic_param_has_trait(param_name, trait_name) {
                Some(left)
              } else {
                None
              }
            _ =>
              if self.has_named_trait_impl(left, trait_name) {
                Some(left)
              } else {
                None
              }
          }
        } else {
          None
        }
      _ => if type_equal(left, right) {
        match left {
          GenericParam(param_name) =>
            if self.generic_param_has_trait(param_name, trait_name) {
              Some(left)
            } else {
              None
            }
          _ =>
            if self.has_named_trait_impl(left, trait_name) {
              Some(left)
            } else {
              None
            }
        }
      } else {
        None
      }
    }
  }
}

///|
/// 二元运算类型规则。
fn Checker::binary_result_type(
  self : Checker,
  op : @ast.BinaryOp,
  left_ty : Type,
  right_ty : Type,
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  let mut left = self.strip_refined(left_ty)
  let mut right = self.strip_refined(right_ty)
  let op_text = binary_op_text(op)
  match (left, right) {
    (Type::Any, _) | (_, Type::Any) => match op {
      @ast.BinaryOp::Eq | @ast.BinaryOp::Ne | @ast.BinaryOp::Lt |
      @ast.BinaryOp::Le | @ast.BinaryOp::Gt | @ast.BinaryOp::Ge |
      @ast.BinaryOp::And | @ast.BinaryOp::Or => return Bool
      _ => return Any
    }
    _ => ()
  }
  match (left, right) {
    (TypeVar(_), TypeVar(_)) => {
      let _ = self.subst.unify(left, right)
      left = self.subst.apply(left)
      right = self.subst.apply(right)
    }
    (TypeVar(_), _) => {
      let _ = self.subst.unify(left, right)
      left = self.subst.apply(left)
      right = self.subst.apply(right)
    }
    (_, TypeVar(_)) => {
      let _ = self.subst.unify(left, right)
      left = self.subst.apply(left)
      right = self.subst.apply(right)
    }
    _ => ()
  }
  let op_text = binary_op_text(op)
  let sun = @sem.meta_is_sunlot(meta)
  match op {
    @ast.BinaryOp::Add => match (left, right) {
      (Text, _) | (_, Text) if sun => Text
      (Text, Text) => Text
      (Regex, Regex) => Regex
      (Byte, Byte) => Byte
      (Address, Int(_)) | (Int(_), Address) => Address
      (Char, Char) => signed_int(Bits32)
      (Char, Int(width)) | (Int(width), Char) => Int(width)
      (Int(a), Int(b)) => match promote_integers(a, b) {
        Some(promoted) => Int(promoted)
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "有符号与无符号整数宽度相同时不能直接相加，请显式转换",
          ),
        )
      }
      (Float(a), Float(b)) => if a == b {
        Float(a)
      } else {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "数值宽度不一致，需要显式转换后才能相加",
          ),
        )
      }
      (Int(_), Float(_)) | (Float(_), Int(_)) => raise SemanticError(
        meta_diagnostic(
          meta, SE_OPERATOR_TYPE,
          "整数与数值不能直接相加，请显式转换",
        ),
      )
      _ => match self.binary_operator_trait_result(op, left, right) {
        Some(ty) => ty
        None =>
          raise SemanticError(
            meta_diagnostic(
              meta, SE_OPERATOR_TYPE,
              "运算符“" + op_text + "”不适用于类型“" + type_text(left) + "”与“" +
              type_text(right) + "”",
            ),
          )
      }
    }
    @ast.BinaryOp::Sub | @ast.BinaryOp::Mul | @ast.BinaryOp::Div |
    @ast.BinaryOp::Mod => match (left, right) {
      (Byte, Byte) => Byte
      (Address, Int(_)) if op == @ast.BinaryOp::Sub => Address
      (Address, Address) if op == @ast.BinaryOp::Sub => signed_int(Bits64)
      (Char, Char) => signed_int(Bits32)
      (Char, Int(width)) | (Int(width), Char) => Int(width)
      (Int(a), Int(b)) => match promote_integers(a, b) {
        Some(promoted) => Int(promoted)
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "有符号与无符号整数宽度相同时不能直接运算，请显式转换",
          ),
        )
      }
      (Float(a), Float(b)) => if a == b {
        Float(a)
      } else {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "数值宽度不一致，需要显式转换后才能运算",
          ),
        )
      }
      (Int(_), Float(_)) | (Float(_), Int(_)) => raise SemanticError(
        meta_diagnostic(
          meta, SE_OPERATOR_TYPE,
          "整数与数值不能直接运算，请显式转换",
        ),
      )
      _ => match self.binary_operator_trait_result(op, left, right) {
        Some(ty) => ty
        None =>
          raise SemanticError(
            meta_diagnostic(
              meta, SE_OPERATOR_TYPE,
              "运算符“" + op_text + "”不适用于类型“" + type_text(left) + "”与“" +
              type_text(right) + "”",
            ),
          )
      }
    }
    @ast.BinaryOp::BitAnd | @ast.BinaryOp::BitOr |
    @ast.BinaryOp::BitXor => match (left, right) {
      (Byte, Byte) => Byte
      (Int(a), Int(b)) => match promote_integers(a, b) {
        Some(promoted) => Int(promoted)
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "有符号与无符号整数宽度相同时不能直接进行位运算，请显式转换",
          ),
        )
      }
      _ => match self.binary_operator_trait_result(op, left, right) {
        Some(ty) => ty
        None =>
          raise SemanticError(
            meta_diagnostic(
              meta, SE_OPERATOR_TYPE,
              "位运算符“" + op_text + "”的操作数必须为整数类型，实际为“" +
              type_text(left) + "”与“" + type_text(right) + "”",
            ),
          )
      }
    }
    @ast.BinaryOp::Shl | @ast.BinaryOp::Shr => match (left, right) {
      (Byte, Int(_)) => Byte
      (Byte, Byte) => Byte
      (Int(a), Int(_)) => Int(a)
      _ => match self.binary_operator_trait_result(op, left, right) {
        Some(ty) => ty
        None =>
          raise SemanticError(
            meta_diagnostic(
              meta, SE_OPERATOR_TYPE,
              "移位运算符“" + op_text + "”的操作数必须为整数类型，实际为“" +
              type_text(left) + "”与“" + type_text(right) + "”",
            ),
          )
      }
    }
    @ast.BinaryOp::And | @ast.BinaryOp::Or => {
      let left_ok = self.subst.unify(left, Bool)
      let right_ok = self.subst.unify(right, Bool)
      if !left_ok || !right_ok {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "逻辑运算符“" + op_text + "”的操作数必须为真伪类型，实际为“" +
            type_text(left) + "”与“" + type_text(right) + "”",
          ),
        )
      }
      Bool
    }
    @ast.BinaryOp::Eq | @ast.BinaryOp::Ne => match (left, right) {
      (Address, Address) => Bool
      // 同宽有符号与无符号整数按位型比较，宽度不同时取较宽者。
      (Int(_), Int(_)) => Bool
      (Float(a), Float(b)) => if a == b {
        Bool
      } else {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "数值宽度不一致，需要显式转换后才能比较",
          ),
        )
      }
      (Char, Int(_)) | (Int(_), Char) => Bool
      // 可变视图与只读视图按宽化比较（`MutArrayView` 的 `self[:] == other`）。
      (ArrayViewMut(a), ArrayView(b)) | (ArrayView(a), ArrayViewMut(b)) =>
        if self.subst.unify(self.subst.apply(a), self.subst.apply(b)) {
          Bool
        } else {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_OPERATOR_TYPE,
              "运算符“" + op_text + "”两侧类型不一致：“" + type_text(left) +
              "”与“" + type_text(right) + "”",
            ),
          )
        }
      _ => if !self.subst.unify(left, right) {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "运算符“" + op_text + "”两侧类型不一致：“" + type_text(left) +
            "”与“" + type_text(right) + "”",
          ),
        )
      } else {
        let unified = self.subst.apply(left)
        self.require_equality_type(unified, meta)
        Bool
      }
    }
    @ast.BinaryOp::Lt | @ast.BinaryOp::Le | @ast.BinaryOp::Gt |
    @ast.BinaryOp::Ge => match (left, right) {
      (Byte, Byte) => Bool
      (Address, Address) => Bool
      // 同宽有符号与无符号整数按位型比较大小，宽度不同时取较宽者。
      (Int(_), Int(_)) => Bool
      (Float(a), Float(b)) => if a == b {
        Bool
      } else {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "数值宽度不一致，需要显式转换后才能比较大小",
          ),
        )
      }
      (Char, Char) => Bool
      (Char, Int(_)) | (Int(_), Char) => Bool
      (Struct(id), Struct(other_id)) => if id == other_id {
        Bool
      } else {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "结构体比较运算符两侧类型不一致",
          ),
        )
      }
      (StructInst(id, a_args), StructInst(other_id, other_args)) => if id == other_id && a_args == other_args {
        Bool
      } else {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "结构体比较运算符两侧类型不一致",
          ),
        )
      }
      (Enum(id), Enum(other_id)) => if id == other_id {
        Bool
      } else {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "枚举比较运算符两侧类型不一致",
          ),
        )
      }
      (EnumInst(id, a_args), EnumInst(other_id, other_args)) => if id == other_id && a_args == other_args {
        Bool
      } else {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "枚举比较运算符两侧类型不一致",
          ),
        )
      }
      (GenericParam(a), GenericParam(b)) => if a == b && self.generic_param_has_trait(
        a, "Compare",
      ) {
        Bool
      } else {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "运算符“" + op_text + "”不适用于类型“" + type_text(left) + "”与“" +
            type_text(right) + "”",
          ),
        )
      }
      (TypeVar(_), TypeVar(_)) => raise SemanticError(
        meta_diagnostic(
          meta, SE_OPERATOR_TYPE,
          "无法推断比较运算的操作数类型",
        ),
      )
      _ => match self.binary_operator_trait_result(op, left, right) {
        Some(_) => Bool
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_OPERATOR_TYPE,
            "运算符“" + op_text + "”不适用于类型“" + type_text(left) + "”与“" +
            type_text(right) + "”",
          ),
        )
      }
    }
  }
}

///|
/// 检查二元表达式。
fn block_is_flexible_number(block : @ast.Block) -> Bool {
  if block.stmts.length() > 0 {
    false
  } else {
    match block.tail {
      Some(tail) => expr_is_flexible_number_literal(tail)
      None => false
    }
  }
}

///|
/// 判断表达式是否为可按对侧类型适配的数值写法：字面量、仅由这类字面量构成的
/// 条件或匹配表达式，以及它们的一元正负与类型标注形式。
fn expr_is_flexible_number_literal(expr : @ast.Expr) -> Bool {
  match expr.kind {
    @ast.ExprKind::Literal(@ast.Literal::Int(_)) |
    @ast.ExprKind::Literal(@ast.Literal::UInt(_)) |
    @ast.ExprKind::Literal(@ast.Literal::UInt64(_)) |
    @ast.ExprKind::Literal(@ast.Literal::Int64(_)) |
    @ast.ExprKind::Literal(@ast.Literal::Float(_)) |
    @ast.ExprKind::Literal(@ast.Literal::BigInt(_)) => true
    // 带符号的数字字面量（如 `-9223372036854775808`）同样按灵活字面量处理，
    // 否则与另一侧操作数比较时按默认整数类型推断，超出 Int64 时变成无符号整数。
    @ast.ExprKind::Unary(unary) => match unary.op {
      @ast.UnaryOp::Neg | @ast.UnaryOp::Pos =>
        expr_is_flexible_number_literal(unary.operand)
      _ => false
    }
    @ast.ExprKind::IfExpr(if_expr) => {
      let else_flexible = match if_expr.else_block {
        Some(other) => block_is_flexible_number(other)
        None => false
      }
      block_is_flexible_number(if_expr.then_block) && else_flexible
    }
    @ast.ExprKind::MatchExpr(match_expr) => {
      let mut flexible = match_expr.arms.length() > 0
      for arm in match_expr.arms {
        match arm.guard_expr {
          Some(_) => flexible = false
          None => if !expr_is_flexible_number_literal(arm.body) {
            flexible = false
          }
        }
      }
      flexible
    }
    @ast.ExprKind::BlockExpr(block) => block_is_flexible_number(block)
    @ast.ExprKind::Constraint(inner) =>
      expr_is_flexible_number_literal(inner.expr)
    @ast.ExprKind::Unary(unary) => match unary.op {
      @ast.UnaryOp::Neg | @ast.UnaryOp::Pos =>
        expr_is_flexible_number_literal(unary.operand)
      _ => false
    }
    _ => false
  }
}

fn Checker::check_binary(
  self : Checker,
  binary : @ast.BinaryExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  if @sem.meta_is_sunlot(meta) &&
    (binary.op == @ast.BinaryOp::And || binary.op == @ast.BinaryOp::Or) {
    return self.check_sun_logic(binary.left, binary.right, meta)
  }
  if binary.op == @ast.BinaryOp::Or {
    // 逻辑或任一侧为真即可满足条件，两侧模式绑定都不保证在后续分支成立，
    // 各自在独立作用域内检查，避免同名绑定遮蔽外层变量。
    self.scopes.push()
    let left_info = self.check_expr(binary.left, None)
    self.scopes.pop()
    self.scopes.push()
    let right_info = self.check_expr(binary.right, None)
    self.scopes.pop()
    let result_ty = self.binary_result_type(
      binary.op, left_info.ty, right_info.ty, meta,
    )
    return {
      ty: result_ty,
      effects: merge_effects(left_info.effects, right_info.effects),
    }
  }
  // 移位运算的结果类型由左操作数决定，右操作数只是位数，不参与字面量定向。
  let adapts_literal = binary.op != @ast.BinaryOp::Shl &&
    binary.op != @ast.BinaryOp::Shr
  let left_literal = adapts_literal &&
    expr_is_flexible_number_literal(binary.left)
  let right_literal = adapts_literal &&
    expr_is_flexible_number_literal(binary.right)
  let (left_info, right_info) = if left_literal && !right_literal {
    let right_info = self.check_expr(binary.right, None)
    let right_ty = self.subst.apply(right_info.ty)
    let expected_left = match right_ty {
      Int(_) | Float(_) | Byte | BigInt => Some(right_ty)
      _ => if is_bigint_literal_named_type(right_ty) {
        Some(right_ty)
      } else {
        None
      }
    }
    let left_info = self.check_expr(binary.left, expected_left)
    (left_info, right_info)
  } else if right_literal && !left_literal {
    let left_info = self.check_expr(binary.left, None)
    let left_ty = self.subst.apply(left_info.ty)
    let expected_right = match left_ty {
      Int(_) | Float(_) | Byte | BigInt => Some(left_ty)
      _ => if is_bigint_literal_named_type(left_ty) {
        Some(left_ty)
      } else {
        None
      }
    }
    let right_info = self.check_expr(binary.right, expected_right)
    (left_info, right_info)
  } else if adapts_literal &&
    (binary.op == @ast.BinaryOp::Eq || binary.op == @ast.BinaryOp::Ne) &&
    expr_is_container_literal(binary.right) {
    // 等值比较的容器字面量按另一侧类型定向（`定长表 == [1, 2]` 这类写法）。
    let left_info = self.check_expr(binary.left, None)
    let left_ty = self.subst.apply(left_info.ty)
    let expected_right = match container_expected_of(left_ty) {
      Some(found) => Some(found)
      None => None
    }
    let right_info = self.check_expr(binary.right, expected_right)
    (left_info, right_info)
  } else {
    let left_info = self.check_expr(binary.left, None)
    let right_info = self.check_expr(binary.right, None)
    (left_info, right_info)
  }
  let result_ty = self.binary_result_type(
    binary.op, left_info.ty, right_info.ty, meta,
  )
  {
    ty: result_ty,
    effects: merge_effects(left_info.effects, right_info.effects),
  }
}

///|
/// 判断表达式是否为容器字面量（数组字面量或映射字面量）。
fn expr_is_container_literal(expr : @ast.Expr) -> Bool {
  match expr.kind {
    @ast.ExprKind::ArrayLiteral(_) | @ast.ExprKind::MapLiteral(_) => true
    _ => false
  }
}

///|
/// 取可作为容器字面量期望类型的内建容器类型。
fn container_expected_of(ty : Type) -> Type? {
  match ty {
    Array(_) | FixedArray(_) | ArrayView(_) | ArrayViewMut(_) | Map(_, _) =>
      Some(ty)
    _ => None
  }
}

///|
/// 检查一元表达式。
fn Checker::check_unary(
  self : Checker,
  unary : @ast.UnaryExpr,
  meta : @ast.NodeMeta,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let operand_expected : Type? = match unary.op {
    @ast.UnaryOp::Neg | @ast.UnaryOp::Pos => expected
    @ast.UnaryOp::Not => Some(Bool)
    @ast.UnaryOp::BitNot => None
  }
  let operand_info = self.check_expr(unary.operand, operand_expected)
  let operand_ty = self.strip_refined(operand_info.ty)
  let result_ty = match unary.op {
    @ast.UnaryOp::Neg => match operand_ty {
      Type::Any => Type::Any
      Int(_) | Float(_) => operand_ty
      _ => {
        let has_trait = match operand_ty {
          GenericParam(param_name) =>
            self.generic_param_has_trait(param_name, "Neg")
          _ => self.has_named_trait_impl(operand_ty, "Neg")
        }
        if has_trait {
          operand_ty
        } else {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_OPERATOR_TYPE,
              "一元运算符“－”不适用于类型“" + type_text(operand_ty) + "”",
            ),
          )
        }
      }
    }
    @ast.UnaryOp::Pos => match operand_ty {
      Type::Any => Type::Any
      Int(_) | Float(_) => operand_ty
      _ => raise SemanticError(
        meta_diagnostic(
          meta, SE_OPERATOR_TYPE,
          "一元运算符“＋”不适用于类型“" + type_text(operand_ty) + "”",
        ),
      )
    }
    @ast.UnaryOp::Not => if !self.subst.unify(operand_ty, Bool) {
      raise SemanticError(
        meta_diagnostic(
          meta, SE_OPERATOR_TYPE,
          "逻辑非运算符“¬”的操作数必须为真伪类型，实际为“" +
          type_text(operand_ty) + "”",
        ),
      )
    } else {
      Bool
    }
    @ast.UnaryOp::BitNot => match operand_ty {
      Type::Any => Type::Any
      Int(_) => operand_ty
      _ => raise SemanticError(
        meta_diagnostic(
          meta, SE_OPERATOR_TYPE,
          "按位取反运算的操作数必须为整数类型，实际为“" +
          type_text(operand_ty) + "”",
        ),
      )
    }
  }
  { ty: result_ty, effects: operand_info.effects }
}

///|
/// 检查判断句：右侧为类型名时做类型判断，为字面量或模式时做模式判断。
fn Checker::check_is_expr(
  self : Checker,
  is_expr : @ast.IsExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let info = self.check_expr(is_expr.expr, None)
  let ty = self.subst.apply(info.ty)
  match is_expr.pattern.kind {
    @ast.PatternKind::Var(name) => {
      let resolution = self.table.resolve_type(
        self.current_pkg, name, None,
      )
      match resolution {
        Found(symbol) => {
          let target_ty = self.type_from_resolution(
            Found(symbol), name, is_expr.pattern.meta,
          )
          match target_ty {
            Refined(_, base) =>
              if !type_assignable(ty, base) && !type_equal(ty, target_ty) {
                raise SemanticError(
                  type_mismatch_diag(
                    is_expr.expr.meta, base, ty,
                    "细化类型“" + name + "”的基础类型",
                  ),
                )
              }
            _ => ()
          }
        }
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            is_expr.pattern.meta, SE_MEMBER_ERROR,
            "判断目标类型“" + symbol.display_name + "”在当前包不可见",
          ),
        )
        NotAType(_) => {
          let symbol = make_symbol(
            self.current_pkg,
            name,
            name,
            LocalVariable(false),
            @ast.Visibility::Public,
            is_expr.pattern.meta,
            Some(ty),
          )
          let _ = self.scopes.define(symbol)
        }
        NotFound => match resolve_builtin_scalar_type(name) {
          Some(_) => ()
          None => match resolve_builtin_generic(name) {
            Some(_) => ()
            None => {
              let symbol = make_symbol(
                self.current_pkg,
                name,
                name,
                LocalVariable(false),
                @ast.Visibility::Public,
                is_expr.pattern.meta,
                Some(ty),
              )
              let _ = self.scopes.define(symbol)
            }
          }
        }
      }
    }
    @ast.PatternKind::Literal(lit) => self.check_literal_pattern(
      lit, ty, is_expr.pattern.meta,
    )
    @ast.PatternKind::Wildcard => ()
    _ => {
      let bindings = self.check_pattern(is_expr.pattern, ty)
      self.define_pattern_bindings(bindings)
    }
  }
  { ty: Bool, effects: info.effects }
}

///|
/// 检查显式类型转换表达式：值转换或位模式转换。
fn Checker::check_conversion(
  self : Checker,
  conversion : @ast.ConversionExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let target : Type = match resolve_builtin_scalar_type(conversion.type_name) {
    Some(builtin_ty) => builtin_ty
    None => match self.table.resolve_type(
      self.current_pkg, conversion.type_name, None,
    ) {
      Found(symbol) => match symbol.kind {
        StructType | EnumType | ErrorType =>
          raise SemanticError(
            meta_diagnostic(
              meta, SE_TYPE_MISMATCH,
              "显式转换目标必须为定宽整数、数值、地址或字符，实际为命名类型“" +
              symbol.display_name + "”",
            ),
          )
        _ => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "未定义的转换目标类型：“" + conversion.type_name + "”",
          ),
        )
      }
      Invisible(symbol) => raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "转换目标类型“" + symbol.display_name + "”在当前包不可见",
        ),
      )
      _ => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNDEFINED_NAME,
          "未定义的转换目标类型：“" + conversion.type_name + "”",
        ),
      )
    }
  }
  let source_info = self.check_expr(conversion.expr, None)
  let source_ty = self.subst.apply(source_info.ty)
  let source_ok = match source_ty {
    Int(_) | Byte | Float(_) | Address | Char => true
    _ => false
  }
  if !source_ok {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "类型“" + type_text(source_ty) + "”不支持显式转换",
      ),
    )
  }
  let target_ok = match target {
    Int(_) | Byte | Float(_) | Address | Char => true
    _ => false
  }
  if !target_ok {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "显式转换目标必须为定宽整数、数值、地址或字符，实际为“" +
        type_text(target) + "”",
      ),
    )
  }
  if conversion.bit_pattern {
    let allowed = match (source_ty, target) {
      (Int(_), Int(_)) | (Int(_), Byte) | (Byte, Int(_)) | (Byte, Byte) |
      (Address, Address) | (Address, Int(_)) | (Int(_), Address) => true
      (Float(Double), Int(int_info)) if int_info.width == Bits64 => true
      (Int(int_info), Float(Double)) if int_info.width == Bits64 => true
      (Float(Single), Int(int_info)) if int_info.width == Bits32 => true
      (Int(int_info), Float(Single)) if int_info.width == Bits32 => true
      _ => false
    }
    if !allowed {
      raise SemanticError(
        meta_diagnostic(
          meta, SE_TYPE_MISMATCH,
          "位模式转换只能用于定宽整数与地址之间，实际为“" + type_text(source_ty) +
          "”到“" + type_text(target) + "”",
        ),
      )
    }
  }
  { ty: target, effects: source_info.effects }
}
