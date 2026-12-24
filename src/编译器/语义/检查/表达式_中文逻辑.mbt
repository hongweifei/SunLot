// SunLot 语义层 · 职责：中文表层的短路真值逻辑。
//
// 中文表层的且、并且、而且、或、或者 复用共享的合取/析取运算种类，但语义与
// MoonBit 语法面不同：按真值判断并短路，返回决定结果的操作数。MoonBit 语法面
// 仍要求两侧为真伪并返回真伪。

///|
/// 判断类型能否参与中文真值判断：假与空为假，其余具体类型为真。
fn sun_truthy_operand_ok(ty : Type) -> Bool {
  match ty {
    Bottom | TypeVar(_) | GenericParam(_) => false
    _ => true
  }
}

///|
/// 中文逻辑两侧的公共结果类型：优先归并为同一类型，数值族归并为数值。
fn Checker::sun_logic_result_type(
  self : Checker,
  left : Type,
  right : Type,
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  let l = self.strip_refined(left)
  let r = self.strip_refined(right)
  if self.subst.unify(l, r) {
    return self.subst.apply(l)
  }
  let numeric = match (l, r) {
    (Int(_), Int(_)) | (Float(_), Float(_)) | (Int(_), Float(_)) |
    (Float(_), Int(_)) | (Byte, Int(_)) | (Int(_), Byte) |
    (Byte, Float(_)) | (Float(_), Byte) | (Byte, Byte) => true
    _ => false
  }
  if numeric {
    return Type::Float(FloatWidth::Double)
  }
  raise SemanticError(
    meta_diagnostic(
      meta, SE_OPERATOR_TYPE,
      "中文逻辑运算符两侧类型必须一致或同属数值，实际为“" + type_text(l) +
      "”与“" + type_text(r) + "”",
    ),
  )
}

///|
/// 检查中文短路逻辑：左侧先求值，左侧已决定结果时不求值右侧。
fn Checker::check_sun_logic(
  self : Checker,
  left : @ast.Expr,
  right : @ast.Expr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let left_info = self.check_expr(left, None)
  let right_info = self.check_expr(right, None)
  let left_ty = self.subst.apply(left_info.ty)
  let right_ty = self.subst.apply(right_info.ty)
  if !sun_truthy_operand_ok(left_ty) {
    raise SemanticError(
      meta_diagnostic(
        left.meta, SE_OPERATOR_TYPE,
        "中文逻辑运算符的左侧操作数不能为空或待定，实际为“" +
        type_text(left_ty) + "”",
      ),
    )
  }
  if !sun_truthy_operand_ok(right_ty) {
    raise SemanticError(
      meta_diagnostic(
        right.meta, SE_OPERATOR_TYPE,
        "中文逻辑运算符的右侧操作数不能为空或待定，实际为“" +
        type_text(right_ty) + "”",
      ),
    )
  }
  let result = self.sun_logic_result_type(left_ty, right_ty, meta)
  {
    ty: result,
    effects: merge_effects(left_info.effects, right_info.effects),
  }
}

///|
/// 检查中文要么：两侧都按真值判断，结果恒为真伪。
fn Checker::check_sun_either(
  self : Checker,
  call : @ast.CallExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  if call.args.length() != 2 {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_ARGUMENT_COUNT,
        "「要么」句式需要两个操作数，实际为 " + call.args.length().to_string() + " 个",
      ),
    )
  }
  let left_info = self.check_expr(call.args[0], None)
  let right_info = self.check_expr(call.args[1], None)
  let left_ty = self.subst.apply(left_info.ty)
  let right_ty = self.subst.apply(right_info.ty)
  if !sun_truthy_operand_ok(left_ty) || !sun_truthy_operand_ok(right_ty) {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_OPERATOR_TYPE,
        "「要么」两侧必须为具体类型，实际为“" + type_text(left_ty) +
        "”与“" + type_text(right_ty) + "”",
      ),
    )
  }
  {
    ty: Bool,
    effects: merge_effects(left_info.effects, right_info.effects),
  }
}

///|
/// 解析中文类型判断的目标类型名；未定义类型名报告 SE1001。
fn Checker::sun_type_test_target(
  self : Checker,
  type_name : String,
  meta : @ast.NodeMeta,
) -> Type raise SemanticError {
  match resolve_builtin_scalar_type(type_name) {
    Some(ty) => ty
    None => match resolve_builtin_generic(type_name) {
      Some(kind) => {
        // 通用容器类型名作为类型判断目标时以「任意」元素构造，只用于种类判定。
        let args : Array[Type] = []
        for _ in 0..<builtin_generic_arity(kind) {
          args.push(Type::Any)
        }
        make_builtin_generic_type(kind, args)
      }
      None => match self.table.resolve_type(self.current_pkg, type_name, None) {
      Found(symbol) => self.type_from_resolution(Found(symbol), type_name, meta)
      Invisible(symbol) => raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "类型判断的目标类型“" + symbol.display_name + "”在当前包不可见",
        ),
      )
      NotAType(_) | NotFound => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNDEFINED_NAME,
          "未定义的类型“" + type_name + "”；类型判断不会创建同名变量",
        ),
      )
      }
    }
  }
}

///|
/// 检查内部中文调用：要么、属于与类型判断。
fn Checker::check_sun_internal_call(
  self : Checker,
  name : String,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  match name {
    "__中文要么" => self.check_sun_either(call, call.meta)
    "__中文属于" => {
      if call.args.length() < 2 {
        raise SemanticError(
          meta_diagnostic(
            call.meta, SE_ARGUMENT_COUNT,
            "「属于」句需要主语与至少一个候选值",
          ),
        )
      }
      let subject_info = self.check_expr(call.args[0], None)
      let subject_ty = self.subst.apply(subject_info.ty)
      self.require_equality_type(subject_ty, call.args[0].meta)
      let mut effects = subject_info.effects
      for i in 1..<call.args.length() {
        let candidate_info = self.check_expr(call.args[i], Some(subject_ty))
        let candidate_ty = self.subst.apply(candidate_info.ty)
        if !self.subst.unify(subject_ty, candidate_ty) {
          raise SemanticError(
            type_mismatch_diag(
              call.meta, subject_ty, candidate_ty, "属于候选值",
            ),
          )
        }
        effects = merge_effects(effects, candidate_info.effects)
      }
      { ty: Bool, effects }
    }
    "__中文类型判断" | "__中文不是" => {
      if call.args.length() != 2 {
        raise SemanticError(
          meta_diagnostic(
            call.meta, SE_ARGUMENT_COUNT,
            "类型判断需要一个主语与一个类型名",
          ),
        )
      }
      let subject_info = self.check_expr(call.args[0], None)
      let subject_ty = self.subst.apply(subject_info.ty)
      match subject_ty {
        Bottom | TypeVar(_) | GenericParam(_) => raise SemanticError(
          meta_diagnostic(
            call.args[0].meta, SE_OPERATOR_TYPE,
            "类型判断的操作数类型尚未确定或为底部类型",
          ),
        )
        _ => ()
      }
      let type_name = match call.args[1].kind {
        @ast.ExprKind::Var(target) => target
        _ => raise SemanticError(
          meta_diagnostic(
            call.args[1].meta, SE_TYPE_MISMATCH,
            "类型判断的目标必须是类型名",
          ),
        )
      }
      let _ = self.sun_type_test_target(type_name, call.args[1].meta)
      { ty: Bool, effects: subject_info.effects }
    }
    _ => raise SemanticError(
      meta_diagnostic(call.meta, SE_UNSUPPORTED, "未知内部中文调用“" + name + "”"),
    )
  }
}

///|
/// 检查中文容器内置调用：长度接受文本、表、映射与任意，返回整数；
/// 项按下标取表元素，取映射按键取映射值，映射含键按键判断存在。
fn Checker::check_sun_container_builtin(
  self : Checker,
  name : String,
  call : @ast.CallExpr,
) -> ExprInfo raise SemanticError {
  match name {
    "长度" => {
      if call.args.length() != 1 {
        raise SemanticError(
          meta_diagnostic(
            call.meta, SE_ARGUMENT_COUNT,
            "「长度」需要且仅需要一个实参",
          ),
        )
      }
      let info = self.check_expr(call.args[0], None)
      let ty = self.strip_refined(info.ty)
      match ty {
        Text | StringView | Bytes | BytesView | Array(_) | FixedArray(_) |
        ArrayView(_) | ArrayViewMut(_) | Map(_, _) | Any => ()
        TypeVar(_) => ()
        _ => raise SemanticError(
          meta_diagnostic(
            call.args[0].meta, SE_TYPE_MISMATCH,
            "「长度」实参必须为文本、表或映射，实际为“" + type_text(ty) + "”",
          ),
        )
      }
      { ty: signed_int(Bits32), effects: info.effects }
    }
    "项" => {
      if call.args.length() != 2 {
        raise SemanticError(
          meta_diagnostic(
            call.meta, SE_ARGUMENT_COUNT,
            "「项」需要一个表实参与一个序号实参",
          ),
        )
      }
      let table_info = self.check_expr(call.args[0], None)
      let table_ty = self.strip_refined(table_info.ty)
      let elem_ty = match table_ty {
        Array(elem) | FixedArray(elem) | ArrayView(elem) | ArrayViewMut(elem) =>
          self.subst.apply(elem)
        Any => Any
        _ => raise SemanticError(
          meta_diagnostic(
            call.args[0].meta, SE_TYPE_MISMATCH,
            "「项」首实参必须为表，实际为“" + type_text(table_ty) + "”",
          ),
        )
      }
      let index_info = self.check_expr(call.args[1], Some(signed_int(Bits32)))
      {
        ty: elem_ty,
        effects: merge_effects(table_info.effects, index_info.effects),
      }
    }
    "取映射" => {
      if call.args.length() != 2 {
        raise SemanticError(
          meta_diagnostic(
            call.meta, SE_ARGUMENT_COUNT,
            "「取映射」需要一个映射实参与一个键实参",
          ),
        )
      }
      let map_info = self.check_expr(call.args[0], None)
      let map_ty = self.strip_refined(map_info.ty)
      let (key_ty, value_ty) = match map_ty {
        Map(key, value) => {
          let k = self.subst.apply(key)
          let v = self.subst.apply(value)
          if type_equal(k, Type::Any) || type_equal(v, Type::Any) {
            raise SemanticError(
              meta_diagnostic(
                call.args[0].meta, SE_TYPE_MISMATCH,
                "「取映射」需要已标注键值类型的映射；未标注映射按字身份比较键，不能按键取值",
              ),
            )
          }
          (k, v)
        }
        Any => raise SemanticError(
          meta_diagnostic(
            call.args[0].meta, SE_TYPE_MISMATCH,
            "「取映射」需要已标注键值类型的映射；任意值缺少映射类型信息",
          ),
        )
        _ => raise SemanticError(
          meta_diagnostic(
            call.args[0].meta, SE_TYPE_MISMATCH,
            "「取映射」首实参必须为映射，实际为“" + type_text(map_ty) + "”",
          ),
        )
      }
      let key_info = self.check_expr(call.args[1], Some(key_ty))
      {
        ty: value_ty,
        effects: merge_effects(map_info.effects, key_info.effects),
      }
    }
    "映射含键" => {
      if call.args.length() != 2 {
        raise SemanticError(
          meta_diagnostic(
            call.meta, SE_ARGUMENT_COUNT,
            "「映射含键」需要一个映射实参与一个键实参",
          ),
        )
      }
      let map_info = self.check_expr(call.args[0], None)
      let map_ty = self.strip_refined(map_info.ty)
      let key_ty = match map_ty {
        Map(key, _) => self.subst.apply(key)
        Any => raise SemanticError(
          meta_diagnostic(
            call.args[0].meta, SE_TYPE_MISMATCH,
            "「映射含键」需要已标注键值类型的映射；任意值缺少映射类型信息",
          ),
        )
        _ => raise SemanticError(
          meta_diagnostic(
            call.args[0].meta, SE_TYPE_MISMATCH,
            "「映射含键」首实参必须为映射，实际为“" + type_text(map_ty) + "”",
          ),
        )
      }
      let key_info = self.check_expr(call.args[1], Some(key_ty))
      {
        ty: Bool,
        effects: merge_effects(map_info.effects, key_info.effects),
      }
    }
    "类型" => {
      if call.args.length() != 1 {
        raise SemanticError(
          meta_diagnostic(
            call.meta, SE_ARGUMENT_COUNT,
            "「类型」需要且仅需要一个实参",
          ),
        )
      }
      let info = self.check_expr(call.args[0], None)
      { ty: Text, effects: info.effects }
    }
    _ => raise SemanticError(
      meta_diagnostic(call.meta, SE_UNSUPPORTED, "未知中文容器内置“" + name + "”"),
    )
  }
}
