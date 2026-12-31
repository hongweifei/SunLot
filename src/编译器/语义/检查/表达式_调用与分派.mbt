///|
/// 调用入口：实参对齐、函数调用与元组结构体调用检查。

///|
/// 取可选参数在函数内部承载的类型。
fn optional_inner_type(ty : Type) -> Type? {
  match ty {
    Option(inner) => Some(inner)
    _ => None
  }
}

///|
/// 取函数声明的 `#callsite(autofill(...))` 标签名。
/// 标签按调用点自动补齐，故从本包源码声明读取（跨包声明由接口摘要提供）。
fn Checker::autofill_labels_of(
  self : Checker,
  pkg : String,
  name : String,
) -> Array[String] {
  let node = match self.source_package_nodes.get(pkg) {
    Some(found) => found
    None => return []
  }
  for item in node.items {
    match item.kind {
      @ast.TopItemKind::Function(decl) => if decl.name == name {
        return decl.autofill_labels
      }
      _ => ()
    }
  }
  []
}

///|
/// 为 `#callsite(autofill(...))` 标注的形参合成实参：
/// 调用点省略这些标签时，按调用点位置补一段位置文本实参。
fn Checker::synthesize_autofill_arguments(
  self : Checker,
  args : Array[@ast.Expr],
  labels : Array[String?],
  specs : Array[ParamSpec]?,
  autofill_labels : Array[String],
  meta : @ast.NodeMeta,
) -> (Array[@ast.Expr], Array[String?]) raise SemanticError {
  let provided : Map[String, Bool] = Map([])
  for label in labels {
    match label {
      Some(name) => provided[name] = true
      None => ()
    }
  }
  let extra_args : Array[@ast.Expr] = []
  let extra_labels : Array[String?] = []
  match specs {
    Some(items) =>
      for spec in items {
        match spec.label {
          Some(label) =>
            if provided.get(label) is None && autofill_labels.contains(label) {
              provided[label] = true
              let literal : @ast.Expr = {
                kind: @ast.ExprKind::Literal(@ast.Literal::String(
                  self.source_location_text(meta),
                )),
                meta: meta,
              }
              extra_args.push(literal)
              extra_labels.push(Some(label))
            }
          None => ()
        }
      }
    None => ()
  }
  // 直接补进调用记录的实参数组：检查器与降级共用同一份语法树节点，
  // 只改本地副本会让降级看到缺少实参的调用。
  for i in 0..<extra_args.length() {
    args.push(extra_args[i])
    labels.push(extra_labels[i])
  }
  (args, labels)
}

///|
/// 取源位置文本，格式与 `moonc` 一致：
/// `文件:起始行:起始列-结束行:结束列@模块`。
/// 文件按模块根计相对路径，模块名取包作用域的模块名。
fn Checker::source_location_text(
  self : Checker,
  meta : @ast.NodeMeta,
) -> String {
  let base = @pub.path_last_segment(@pub.normalize_slashes(meta.file))
  let logical = if self.file_prefix.length() > 0 {
    self.file_prefix + "/" + base
  } else {
    base
  }
  logical + ":" + meta.span.start.line.to_string() + ":" +
  meta.span.start.column.to_string() + "-" + meta.span.end.line.to_string() +
  ":" + meta.span.end.column.to_string() + "@" + self.module_name
}

///|
/// 按标签与调用方式对齐实参到形参，返回形参下标到实参下标的映射。
fn Checker::align_arguments(
  self : Checker,
  func_type : FuncType,
  args : Array[@ast.Expr],
  labels : Array[String?],
  specs : Array[ParamSpec]?,
  meta : @ast.NodeMeta,
) -> Array[Int] raise SemanticError {
  let count = func_type.params.length()
  let mapping : Array[Int] = []
  let bound : Array[Bool] = []
  for _ in 0..<count {
    mapping.push(-1)
    bound.push(false)
  }
  let use_labels = args.length() == labels.length()
  match specs {
    None => {
      for label in labels {
        match label {
          Some(_) => {
            raise SemanticError(
              meta_diagnostic(
                meta, SE_ARGUMENT_COUNT,
                "该调用目标不接受标签实参",
              ),
            )
          }
          None => ()
        }
      }
      if args.length() != count {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "参数数量不匹配：期望 " + count.to_string() + " 个，实际为 " +
            args.length().to_string() + " 个",
          ),
        )
      }
      for i in 0..<count {
        mapping[i] = i
        bound[i] = true
      }
      return mapping
    }
    Some(specs) => {
      if specs.length() != count {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "函数签名参数数量与调用布局不一致",
          ),
        )
      }
      let mut next_positional = 0
      for i in 0..<args.length() {
        let label : String? = if use_labels { labels[i] } else { None }
        match label {
          Some(name) => {
            let mut found = -1
            for j in 0..<specs.length() {
              match specs[j].label {
                Some(candidate) => if candidate == name && !bound[j] {
                  found = j
                }
                None => ()
              }
            }
            if found < 0 {
              raise SemanticError(
                meta_diagnostic(
                  args[i].meta, SE_ARGUMENT_COUNT,
                  "未定义或重复的参数标签“" + name + "”",
                ),
              )
            }
            mapping[found] = i
            bound[found] = true
          }
          None => {
            let mut found = -1
            while next_positional < specs.length() && found < 0 {
              if !bound[next_positional] &&
                specs[next_positional].kind == @ast.ParamKind::Positional {
                found = next_positional
              }
              next_positional = next_positional + 1
            }
            if found < 0 {
              raise SemanticError(
                meta_diagnostic(
                  args[i].meta, SE_ARGUMENT_COUNT,
                  "位置实参超出形参列表：该函数只接受标签实参",
                ),
              )
            }
            mapping[found] = i
            bound[found] = true
          }
        }
      }
      for j in 0..<specs.length() {
        if !bound[j] {
          match specs[j].kind {
            @ast.ParamKind::Positional => {
              raise SemanticError(
                meta_diagnostic(
                  meta, SE_ARGUMENT_COUNT,
                  "缺少位置参数“" + func_type_text_param(j, func_type) + "”",
                ),
              )
            }
            @ast.ParamKind::Labelled => {
              raise SemanticError(
                meta_diagnostic(
                  meta, SE_ARGUMENT_COUNT,
                  "缺少标签参数“" + param_spec_label_text(specs[j]) + "”",
                ),
              )
            }
            _ => ()
          }
        }
      }
      mapping
    }
  }
}

///|
/// 取参数标签文本，用于缺参诊断。
fn param_spec_label_text(spec : ParamSpec) -> String {
  match spec.label {
    Some(label) => label
    None => ""
  }
}

///|
/// 形参的描述文本，用于缺参诊断。
fn func_type_text_param(index : Int, func_type : FuncType) -> String {
  if index < func_type.params.length() {
    type_text(func_type.params[index])
  } else {
    index.to_string()
  }
}

///|
/// 检查函数类型调用：参数数量、标签、参数类型与错误效应传播。
fn Checker::check_function_call(
  self : Checker,
  func_type : FuncType,
  args : Array[@ast.Expr],
  labels : Array[String?],
  specs : Array[ParamSpec]?,
  callee_effects : Array[ErrorEffect],
  meta : @ast.NodeMeta,
  autofill_labels? : Array[String] = [],
) -> ExprInfo raise SemanticError {
  let (call_args, call_labels) = if autofill_labels.length() > 0 {
    self.synthesize_autofill_arguments(args, labels, specs, autofill_labels, meta)
  } else {
    (args, labels)
  }
  let mapping = self.align_arguments(func_type, call_args, call_labels, specs, meta)
  let mut effects = callee_effects
  for j in 0..<func_type.params.length() {
    let actual = mapping[j]
    if actual >= 0 {
      let mut param_ty = self.subst.apply(func_type.params[j])
      match specs {
        Some(items) => if j < items.length() &&
          items[j].kind == @ast.ParamKind::Optional {
          // `标签?` 显式传递可选值，按 Option 本身检查；其余按内层类型检查。
          let explicit_optional = match self.pending_arg_optionals {
            Some(items) =>
              actual < items.length() && items[actual]
            None => false
          }
          if !explicit_optional {
            match optional_inner_type(param_ty) {
              Some(inner) => param_ty = inner
              None => ()
            }
          }
        }
        None => ()
      }
      let arg_info = self.check_expr(call_args[actual], Some(param_ty))
      effects = merge_effects(effects, arg_info.effects)
    }
  }
  let ret_ty = self.subst.apply(func_type.ret)
  for error_ty in func_type.errors {
    effects = with_error_effect(effects, self.subst.apply(error_ty), meta)
  }
  { ty: ret_ty, effects: effects }
}

///|
/// 检查调用表达式。
fn Checker::check_call(
  self : Checker,
  call : @ast.CallExpr,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  match call.callee.kind {
    @ast.ExprKind::Var(name) => if @sem.sun_internal_call(name) {
      return self.check_sun_internal_call(name, call, expected)
    }
    _ => ()
  }
  match call.callee.kind {
    @ast.ExprKind::Var(name) => if @sem.sun_container_builtin(name) {
      return self.check_sun_container_builtin(name, call)
    }
    _ => ()
  }
  let saved_pending = self.pending_type_args
  let saved_optionals = self.pending_arg_optionals
  self.pending_arg_optionals = Some(call.arg_optionals)
  if call.type_args.length() > 0 {
    let resolved_args : Array[Type] = []
    for type_expr in call.type_args {
      resolved_args.push(self.resolve_type_expr(type_expr, false))
    }
    self.pending_type_args = Some(resolved_args)
  } else {
    self.pending_type_args = None
  }
  let result : ExprInfo = match call.callee.kind {
    @ast.ExprKind::Var(name) => self.check_call_var(name, call, expected)
    @ast.ExprKind::Member(member_expr) => self.check_call_member(
      member_expr, call, expected,
    )
    _ => {
      if self.pending_type_args is Some(_) {
        self.pending_type_args = saved_pending
  self.pending_arg_optionals = saved_optionals
        raise SemanticError(
          meta_diagnostic(
            call.meta, SE_ARGUMENT_COUNT,
            "调用目标不是泛型函数，不能提供类型实参",
          ),
        )
      }
      let callee_info = self.check_expr(call.callee, None)
      let callee_ty = self.subst.apply(callee_info.ty)
      match callee_ty {
        Func(func_type) => {
          let result = self.check_function_call(
            func_type, call.args, call.arg_labels, None, callee_info.effects,
            call.meta,
          )
          let callee_symbol = self.symbol_reference_for_expr(call.callee, callee_ty)
          let (key, display) = match callee_symbol {
            Some(reference) => (
              full_key(reference.package_name, reference.symbol_name),
              reference.display_name,
            )
            None => ("", "")
          }
          self.record_call_resolution({
            callee_symbol_key: key,
            callee_display_name: display,
            is_builtin: false,
            type_arguments: [],
            trait_dispatch: false,
            trait_id: None,
            trait_method_name: None,
            impl_target: None,
          })
          result
        }
        _ => raise SemanticError(
          meta_diagnostic(
            call.meta, SE_TYPE_MISMATCH,
            "调用目标类型必须为函数类型，实际为“" + type_text(callee_ty) + "”",
          ),
        )
      }
    }
  }
  self.pending_type_args = saved_pending
  result
}

///|
/// 检查元组结构体的位置构造调用；非位置字段记录返回空。
fn Checker::check_tuple_struct_call(
  self : Checker,
  symbol : Symbol,
  args : Array[@ast.Expr],
  expected : Type?,
  meta : @ast.NodeMeta,
) -> ExprInfo? raise SemanticError {
  match symbol.kind {
    StructType => ()
    _ => return None
  }
  let id = NamedTypeId::{
    pkg: symbol.pkg,
    name: symbol.name,
    display_name: symbol.display_name,
  }
  let info = match self.structs.get(id.key()) {
    Some(found) => found
    None => return None
  }
  let mut positional = info.fields.length() > 0
  for index, field in info.fields {
    if field.name != index.to_string() {
      positional = false
    }
  }
  if !positional {
    return None
  }
  if args.length() != info.fields.length() {
    raise SemanticError(
      meta_diagnostic(
        meta, SE_ARGUMENT_COUNT,
        "元组结构体“" + symbol.display_name + "”需要 " +
        info.fields.length().to_string() + " 个实参，实际为 " +
        args.length().to_string() + " 个",
      ),
    )
  }
  // 期望类型给出类型实参时直接采用：`Iter2[X, Y]` 的唯一字段 `Iter[(X, Y)]`
  // 依赖它才能与实参一致；否则按类型参数个数生成新变量。
  let type_args : Array[Type] = match expected {
    Some(expected_ty) => match self.subst.apply(expected_ty) {
      StructInst(found_id, found_args) if found_id.key() == id.key() =>
        found_args
      Struct(found_id) if found_id.key() == id.key() => []
      _ => if info.type_params.length() > 0 {
        self.fresh_type_args(info.type_params.length())
      } else {
        []
      }
    }
    None => if info.type_params.length() > 0 {
      self.fresh_type_args(info.type_params.length())
    } else {
      []
    }
  }
  let mapping = build_type_mapping(info.type_params, type_args)
  let mut effects : Array[ErrorEffect] = []
  let field_mappings : Array[PayloadFieldMapping] = []
  for index, field in info.fields {
    let field_ty = self.instantiate_generic_type(field.ty, mapping)
    let arg_info = self.check_expr(args[index], Some(field_ty))
    let actual = self.subst.apply(arg_info.ty)
    if !self.subst.unify(field_ty, actual) {
      raise SemanticError(
        meta_diagnostic(
          args[index].meta, SE_TYPE_MISMATCH,
          "元组结构体“" + symbol.display_name + "”第 " +
          (index + 1).to_string() + " 个字段期望类型“" +
          type_text(self.subst.apply(field_ty)) + "”，实际为“" +
          type_text(actual) + "”",
        ),
      )
    }
    effects = merge_effects(effects, arg_info.effects)
    field_mappings.push({
      field_name: field.name,
      payload_index: index,
      ty: self.subst.apply(field_ty),
      binding_name: None,
    })
  }
  let final_args : Array[Type] = []
  for type_arg in type_args {
    final_args.push(self.subst.apply(type_arg))
  }
  let result_ty = make_struct_type(id, final_args)
  self.record_struct_construct_resolution({
    struct_type_id: id,
    type_arguments: final_args,
    fields: field_mappings,
  })
  Some({ ty: self.subst.apply(result_ty), effects })
}
