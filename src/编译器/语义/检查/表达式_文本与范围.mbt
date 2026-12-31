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
    // `\{sb => …}` 形式的模板写入闭包：按写入器调用，不需要 `Show` 实现。
    Func(func_type) if func_type.params.length() == 1 &&
      type_equal(self.subst.apply(func_type.ret), Unit) => ()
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
  let logger_ty = NamedTypeId::{
    pkg: "moonbitlang/core/builtin",
    name: "Logger",
    display_name: "Logger",
  }
  match interp.receiver {
    Some(receiver) => {
      // 模板写入 `接收者 <+ "..."`：接收者必须实现 Logger。
      let receiver_info = self.check_expr(receiver, None)
      effects = merge_effects(effects, receiver_info.effects)
      let receiver_ty = self.subst.apply(receiver_info.ty)
      let is_logger = match receiver_ty {
        // 接收者本身为 &Logger（特质对象或引用）时无需再查实现表。
        TraitObject(id) => id.key() == logger_ty.key()
        Ref(inner) => match self.subst.apply(inner) {
          TraitObject(id) => id.key() == logger_ty.key()
          _ => self.trait_constraint_satisfied(receiver_ty, logger_ty)
        }
        _ => self.trait_constraint_satisfied(receiver_ty, logger_ty)
      }
      if !is_logger {
        raise SemanticError(
          meta_diagnostic(
            receiver.meta, SE_TYPE_MISMATCH,
            "模板写入的接收者类型“" + type_text(receiver_ty) +
            "”没有实现 Logger 特质",
          ),
        )
      }
    }
    None => ()
  }
  for part in interp.parts {
    match part {
      @ast.StringPart::Text(_) => ()
      @ast.StringPart::Expr(expr) => {
        let info = self.check_expr(expr, None)
        effects = merge_effects(effects, info.effects)
        let ty = self.subst.apply(info.ty)
        self.require_showable_type(ty, expr.meta)
      }
      @ast.StringPart::Callback(callback) => {
        // 模板写入回调 `\{cb => ...}`：期望类型为「接受 &Logger 的函数」。
        let expected_callback = Type::Func(FuncType::{
          params: [Type::Ref(Type::TraitObject(logger_ty))],
          ret: Type::Unit,
          errors: [],
        })
        let callback_info = self.check_expr(callback, Some(expected_callback))
        effects = merge_effects(effects, callback_info.effects)
        let callback_ty = self.subst.apply(callback_info.ty)
        let is_logger_function = match callback_ty {
          Func(func_type) => {
            let param_ty = match func_type.params.length() == 1 {
              true => self.subst.apply(func_type.params[0])
              false => Type::Unit
            }
            let param_deref = match param_ty {
              Ref(inner) => self.subst.apply(inner)
              _ => param_ty
            }
            func_type.params.length() == 1 &&
              type_equal(param_deref, Type::TraitObject(logger_ty)) &&
              self.subst.apply(func_type.ret) == Type::Unit
          }
          _ => false
        }
        if !is_logger_function {
          raise SemanticError(
            meta_diagnostic(
              callback.meta, SE_TYPE_MISMATCH,
              "模板写入回调必须是接受 Logger 并返回空值的函数，实际类型为“" +
              type_text(callback_ty) + "”",
            ),
          )
        }
      }
    }
  }
  // 模板写入直接写入接收者，结果为 `Unit`；普通文本插值结果为文本。
  let result_ty = match interp.receiver {
    Some(_) => Type::Unit
    None => Type::Text
  }
  { ty: result_ty, effects: effects }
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
