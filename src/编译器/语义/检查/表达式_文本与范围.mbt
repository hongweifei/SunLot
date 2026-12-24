// SunLot 语义层 · 职责：文本插值、可输出类型与范围表达式检查。

///|
/// 判断类型能否直接输出或用于文本插值；基础标量类型支持这两种用法。
fn Checker::require_showable_type(
  self : Checker,
  ty : Type,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  let resolved = self.subst.apply(ty)
  match resolved {
    Unit | Bool | Char | Text | Byte | Bytes | Int(_) | Float(_) | BigInt |
    Any | Array(_) | FixedArray(_) | Map(_, _) => ()
    Refined(_, _) => ()
    GenericParam(param_name) => {
      let constraints : Array[NamedTypeId] = match self.functions.get(
        self.current_function_symbol,
      ) {
        Some(info) => match info.type_param_constraints.get(param_name) {
          Some(items) => items
          None => []
        }
        None => []
      }
      let mut has_show = false
      for trait_id in constraints {
        if trait_id.name == "Show" {
          has_show = true
        }
      }
      if !has_show {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_UNSUPPORTED,
            "当前版本尚未支持类型“" + type_text(resolved) +
            "”的文本输出（需要 Show 实现）",
          ),
        )
      }
    }
    _ => {
      let show_id = NamedTypeId::{
        pkg: "moonbitlang/core/builtin",
        name: "Show",
        display_name: "Show",
      }
      let key = show_id.key() + "::" + type_identity_key(resolved)
      if self.trait_impls.get(key) is None {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_UNSUPPORTED,
            "当前版本尚未支持类型“" + type_text(resolved) +
            "”的文本输出（需要 Show 实现）",
          ),
        )
      }
    }
  }
}

///|
/// 检查文本插值表达式：每个插值表达式必须为可输出类型，结果为文本。
fn Checker::check_string_interp(
  self : Checker,
  interp : @ast.StringInterpExpr,
) -> ExprInfo raise SemanticError {
  let mut effects : Array[ErrorEffect] = []
  for part in interp.parts {
    match part {
      @ast.StringPart::Text(_) => ()
      @ast.StringPart::Expr(expr) => {
        let info = self.check_expr(expr, None)
        effects = merge_effects(effects, info.effects)
        let ty = self.subst.apply(info.ty)
        self.require_showable_type(ty, expr.meta)
      }
    }
  }
  { ty: Text, effects: effects }
}

///|
/// 检查范围表达式：起止类型一致且限定为整数或字符。
fn Checker::check_range_expr(
  self : Checker,
  range : @ast.RangeExpr,
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let expected_elem : Type? = match expected {
    Some(exp) => match self.subst.apply(exp) {
      Range(inner) => Some(inner)
      _ => None
    }
    None => None
  }
  let mut effects : Array[ErrorEffect] = []
  let mut elem_ty : Type? = expected_elem
  match range.start {
    Some(start) => {
      let start_info = self.check_expr(start, elem_ty)
      elem_ty = Some(self.subst.apply(start_info.ty))
      effects = merge_effects(effects, start_info.effects)
    }
    None => ()
  }
  match range.end {
    Some(end) => {
      let end_info = self.check_expr(end, elem_ty)
      let end_ty = self.subst.apply(end_info.ty)
      effects = merge_effects(effects, end_info.effects)
      match elem_ty {
        Some(start_ty) => if !self.subst.unify(start_ty, end_ty) {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_TYPE_MISMATCH,
              "范围表达式两端类型必须一致，实际为“" + type_text(start_ty) +
              "”与“" + type_text(end_ty) + "”",
            ),
          )
        }
        None => elem_ty = Some(end_ty)
      }
    }
    None => ()
  }
  let resolved_elem = match elem_ty {
    Some(ty) => self.subst.apply(ty)
    None => raise SemanticError(
      meta_diagnostic(
        meta, SE_DECLARATION,
        "范围表达式至少需要一个边界表达式",
      ),
    )
  }
  match resolved_elem {
    Int(_) | Byte | Char => ()
    other => raise SemanticError(
      meta_diagnostic(
        meta, SE_TYPE_MISMATCH,
        "范围表达式边界类型必须为整数或字符，实际为“" +
        type_text(other) + "”",
      ),
    )
  }
  { ty: Range(self.subst.apply(resolved_elem)), effects: effects }
}
