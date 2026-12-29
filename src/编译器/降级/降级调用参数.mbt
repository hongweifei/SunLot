///|
/// 降级调用参数：可选值构造、调用实参对齐与标签查找。

///|
/// 取可选或错误结果类型的内层值类型。
fn lower_option_inner_ty(ty : Ty) -> Ty {
  match ty {
    @ir.TOption(inner) => inner
    @ir.TErrorResult(inner, _) => inner
    _ => @ir.TRawPtr
  }
}

/// 构造可选值的空值表示。
fn LowerCtx::lower_option_none(
  self : LowerCtx,
  b : FuncBuilder,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let ok_ty = lower_option_inner_ty(ty)
  let ok = if ty_equal(ok_ty, @ir.TUnit) {
    self.int_const(b, ty_i32(), 0L)
  } else {
    lower_default_value(self, b, ok_ty, meta)
  }
  let empty_index = self.module.add_constant(@ir.CText(""))
  let code = b.new_value(@ir.TText)
  b.emit(instr_const_text(code, empty_index))
  let message = b.new_value(@ir.TText)
  b.emit(instr_const_text(message, empty_index))
  let payload = self.int_const(b, ty_i64(), 0L)
  let err = b.new_value(@ir.TError(None))
  b.emit(instr_error_new(
    err, @ir.TypeId::from_int(0), code, message, payload,
  ))
  let result = b.new_value(ty)
  b.emit(instr_new_error_result(result, ok, err))
  result
}

///|
/// 构造可选值的有值表示。
fn LowerCtx::lower_option_some(
  self : LowerCtx,
  b : FuncBuilder,
  value : @ir.ValueId,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  let zero = lower_default_value(self, b, @ir.TError(None), meta)
  let operand = if value.to_int() < 0 {
    self.int_const(b, ty_i32(), 0L)
  } else {
    value
  }
  let result = b.new_value(ty)
  b.emit(instr_new_error_result(result, operand, zero))
  result
}

///|
/// 按标签、默认值与可选值规则生成调用实参。
fn LowerCtx::lower_call_sig_arguments(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  sig : LowerSig,
  args : Array[@sem.Expr],
  labels : Array[String?],
  optionals : Array[Bool],
  receiver : @ir.ValueId?,
  meta : @sem.NodeMeta,
) -> (Array[@ir.ValueId], Array[Ty]) {
  let count = sig.params.length()
  let specs = sig.param_specs
  let mapping : Array[Int] = []
  let bound : Array[Bool] = []
  for _ in 0..<count {
    mapping.push(-1)
    bound.push(false)
  }
  let use_labels = labels.length() == args.length()
  if receiver is Some(_) && count > 0 {
    mapping[0] = -2
    bound[0] = true
  }
  let mut next_positional = 0
  for i in 0..<args.length() {
    let label : String? = if use_labels { labels[i] } else { None }
    match label {
      Some(name) => {
        let mut found = -1
        for j in 0..<count {
          let spec_label = if j < specs.length() { specs[j].label } else { None }
          match spec_label {
            Some(candidate) => if candidate == name && !bound[j] {
              found = j
            }
            None => ()
          }
        }
        if found < 0 {
          self.report(args[i].meta, "未定义或重复的参数标签“" + name + "”。")
        } else {
          mapping[found] = i
          bound[found] = true
        }
      }
      None => {
        let mut found = -1
        while next_positional < count && found < 0 {
          let kind = if next_positional < specs.length() {
            specs[next_positional].kind
          } else {
            @sem.ParamKind::Positional
          }
          if !bound[next_positional] && kind == @sem.ParamKind::Positional {
            found = next_positional
          }
          next_positional = next_positional + 1
        }
        if found < 0 {
          self.report(args[i].meta, "位置实参超出形参列表。")
        } else {
          mapping[found] = i
          bound[found] = true
        }
      }
    }
  }
  let values : Array[@ir.ValueId] = []
  let tys : Array[Ty] = []
  for j in 0..<count {
    let param_ty = sig.params[j]
    let kind = if j < specs.length() { specs[j].kind } else { @sem.ParamKind::Positional }
    let actual = mapping[j]
    if actual == -2 {
      match receiver {
        Some(rv) => {
          values.push(rv)
          tys.push(param_ty)
        }
        None => ()
      }
    } else if actual >= 0 {
      match kind {
        @sem.ParamKind::Optional => {
          // `标签?` 已显式携带可选值，其余实参按 Some 包装。
          let explicit_optional = actual < optionals.length() &&
            optionals[actual]
          if explicit_optional {
            let (v, vt) = self.lower_expr(b, env, args[actual], Some(param_ty))
            values.push(lower_coerce(self, b, v, vt, param_ty, meta))
            tys.push(param_ty)
          } else {
            let inner_ty = match param_ty {
              @ir.TOption(inner) => inner
              @ir.TErrorResult(inner, _) => inner
              _ => param_ty
            }
            let (v, vt) = self.lower_expr(b, env, args[actual], Some(inner_ty))
            let coerced = lower_coerce(self, b, v, vt, inner_ty, meta)
            let wrapped = self.lower_option_some(b, coerced, param_ty, meta)
            values.push(wrapped)
            tys.push(param_ty)
          }
        }
        _ => {
          let (v, vt) = self.lower_expr(b, env, args[actual], Some(param_ty))
          let coerced = lower_coerce(self, b, v, vt, param_ty, meta)
          match self.checked_semantic_types.get(
            checked_meta_key(args[actual].meta),
          ) {
            Some(sem_ty) =>
              self.validate_refined_argument(b, coerced, param_ty, sem_ty, meta)
            None => ()
          }
          values.push(coerced)
          tys.push(param_ty)
        }
      }
    } else {
      match kind {
        @sem.ParamKind::Default => {
          match (if j < specs.length() { specs[j].default_value } else { None }) {
            Some(default_expr) => {
              let default_env = env.copy()
              for k in 0..<values.length() {
                if k < specs.length() && specs[k].name.length() > 0 {
                  let pname = specs[k].name
                  let slot = b.add_slot(
                    self.fresh("默认参数_" + pname), sig.params[k], true, false,
                  )
                  b.emit(instr_slot_write(slot, values[k]))
                  default_env.push({
                    name: pname,
                    slot,
                    ty: sig.params[k],
                    mutable: false,
                  })
                }
              }
              let saved_spec = self.specialization_types
              match self.specialize_arg_maps.get(sig.name) {
                Some(found) => {
                  let merged : Map[String, Ty] = Map([])
                  for key in saved_spec.keys() {
                    if saved_spec.get(key) is Some(value) {
                      merged[key] = value
                    }
                  }
                  for key in found.keys() {
                    if found.get(key) is Some(value) {
                      merged[key] = value
                    }
                  }
                  self.specialization_types = merged
                }
                None => ()
              }
              let (v, vt) = self.lower_expr(
                b, default_env, default_expr, Some(param_ty),
              )
              self.specialization_types = saved_spec
              values.push(lower_coerce(self, b, v, vt, param_ty, meta))
              tys.push(param_ty)
            }
            None => {
              self.report(meta, "参数缺少默认值。")
              values.push(lower_default_value(self, b, param_ty, meta))
              tys.push(param_ty)
            }
          }
        }
        @sem.ParamKind::Optional => {
          values.push(self.lower_option_none(b, param_ty, meta))
          tys.push(param_ty)
        }
        _ => {
          self.report(meta, "缺少必需实参。")
          values.push(lower_default_value(self, b, param_ty, meta))
          tys.push(param_ty)
        }
      }
    }
  }
  (values, tys)
}

///|
/// 按标签查找调用实参。
fn call_optional_arg_label(
  call : @sem.CallExpr,
  label_name : String,
) -> @sem.Expr? {
  for i in 0..<call.args.length() {
    if i < call.arg_labels.length() {
      match call.arg_labels[i] {
        Some(label) => if label == label_name {
          return Some(call.args[i])
        }
        None => ()
      }
    }
  }
  None
}
