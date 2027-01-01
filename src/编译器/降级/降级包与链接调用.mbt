///|
/// 降级包与链接调用：包限定调用映射、链接默认值与外部调用。

fn LowerCtx::resolve_package_target(self : LowerCtx, alias : String) -> String? {
  match self.lookup_package_alias(alias) {
    Some(target) => Some(target)
    None => if alias == "env" { Some("moonbitlang/core/env") } else { None }
  }
}

fn LowerCtx::resolve_package_member(
  self : LowerCtx,
  alias : String,
  member : String,
) -> String {
  match self.package_member_aliases.get(alias + "::" + member) {
    Some(actual) => actual
    None => member
  }
}

///|
/// 为已编译源码包的函数创建外部函数链接项并返回调用结果。
///|
/// 按标签查找链接函数参数下标。
fn linked_param_index_by_label(
  labels : Array[String?],
  name : String,
) -> Int {
  for index, label in labels {
    match label {
      Some(found) => if found == name {
        return index
      }
      None => ()
    }
  }
  -1
}

///|
/// 为省略的默认参数生成字面量值。
fn LowerCtx::lower_linked_default(
  self : LowerCtx,
  b : FuncBuilder,
  value : @sem.LinkedDefaultValue,
  ty : Ty,
  meta : @sem.NodeMeta,
) -> @ir.ValueId {
  match value {
    @sem.LinkedDefaultValue::Unit => @ir.ValueId::from_int(-1)
    @sem.LinkedDefaultValue::Bool(flag) => {
      let result = b.new_value(@ir.TBool)
      b.emit(instr_const_bool(result, flag))
      result
    }
    @sem.LinkedDefaultValue::Int(number) => {
      let result = b.new_value(ty)
      b.emit(instr_const_int(result, number))
      result
    }
    @sem.LinkedDefaultValue::Float(number) => {
      let result = b.new_value(ty)
      b.emit(instr_const_float(result, number))
      result
    }
    @sem.LinkedDefaultValue::Text(text) => {
      let index = self.module.add_constant(@ir.CText(text))
      let result = b.new_value(@ir.TText)
      b.emit(instr_const_text(result, index))
      result
    }
  }
}

///|
/// 为链接调用生成包含调用点类型的实例键。
fn linked_stub_instance_key(
  key : String,
  fallible : Bool,
  stub_ret : Ty,
  params : Array[Ty],
) -> String {
  let mut suffix = key + "|" + (if fallible { "可失败" } else { "直接" }) + "|" + ty_name(stub_ret)
  for ty in params {
    suffix = suffix + "|" + ty_name(ty)
  }
  suffix
}

///|
/// 生成外部函数链接项的函数名：实例后缀不会被链接器误当作源码符号名。
fn linked_stub_instance_name(key : String, instance : String) -> String {
  let prefix_len = key.length()
  if @pub.text_starts_with(instance, key) && instance.length() > prefix_len {
    let chars = instance.to_array()
    let rest = String::from_array(chars[prefix_len:chars.length()])
    // 以 '@' 分隔源码符号与实例签名，链接时按源码符号查找。
    "__外部链接:" + key + "@" + rest
  } else {
    外部函数链接项名称(key)
  }
}

///|
/// 尝试将链接调用按调用点类型实参实例化为泛型源码单态函数。
fn LowerCtx::try_specialize_linked_generic(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  key : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  // 泛型源码仓库以 `包::类型::方法` 登记类型关联函数，调用记录可能保存
  // `包::#impl:类型::方法`；两种键都要尝试。
  let mut source_key = key
  let impl_marker = "::#impl:"
  if key.contains(impl_marker) {
    let parts : Array[String] = []
    for part in key.split(impl_marker) {
      parts.push(part.to_string())
    }
    if parts.length() == 2 && self.generic_sources.get(key) is None {
      source_key = parts[0] + "::" + parts[1]
    }
  }
  let item = match self.generic_sources.get(source_key) {
    Some(found) => found
    None => return None
  }
  let checked_args : Array[Ty] = match self.checked_calls.get(checked_meta_key(meta)) {
    Some(resolution) => {
      let converted : Array[Ty] = []
      for ty in resolution.type_arguments {
        converted.push(self.semantic_ty_to_ir(ty))
      }
      converted
    }
    None => []
  }
  // 单态化方法体忽略调用点元数据，此时按调用实参推断类型实参，
  // 与同包自由函数、包限定关联函数共用同一套推断规则。
  let inferred_args = fn(decl : @sem.FunctionDecl) -> Array[Ty] {
    if checked_args.length() == decl.type_params.length() {
      checked_args
    } else {
      self.infer_generic_args_from_decl(decl, call, env, meta)
    }
  }
  let sig = match item.kind {
    @sem.TopItemKind::Function(decl) => {
      if decl.type_params.length() == 0 {
        return None
      }
      let type_args = inferred_args(decl)
      if type_args.length() != decl.type_params.length() {
        self.report(
          meta,
          "泛型函数“" + key + "”需要 " + decl.type_params.length().to_string() +
          " 个类型实参，按调用实参推断得到 " + type_args.length().to_string() + " 个。",
        )
        return None
      }
      match self.specialize_generic_function(source_key, type_args, meta) {
        Some(found) => found
        None => return None
      }
    }
    // 类型关联构造以 `实现::类型::方法` 登记，按方法名在实现中查找后单态化。
    @sem.TopItemKind::Impl(impl_decl) => {
      let method_name = associated_last_segment(source_key)
      let mut method_decl : @sem.FunctionDecl? = None
      for candidate in impl_decl.methods {
        if candidate.name == method_name {
          method_decl = Some(candidate)
        }
      }
      let decl = match method_decl {
        Some(found) => found
        None => return None
      }
      let type_params = if impl_decl.type_params.length() > 0 {
        impl_decl.type_params
      } else {
        decl.type_params
      }
      if type_params.length() == 0 {
        return None
      }
      // 关联构造的类型参数声明在实现上，按调用实参逐个绑定。
      let type_names : Array[String] = []
      for param in type_params {
        type_names.push(param.name)
      }
      let type_args = if checked_args.length() == type_names.length() {
        // 实现目标类型是结构化类型（如 `impl[X] Show for X?`）时，`checked_args[i]`
        // 是外层类型（`选项[文本]`），须用实现目标拆出内层（`X = 文本`），不能原样采用。
        let generics : Map[String, Bool] = Map([])
        for n in type_names {
          generics[n] = true
        }
        let bindings : Map[String, Ty] = Map([])
        for i in 0..<checked_args.length() {
          ignore(
            self.bind_generic_type_expr(
              impl_decl.for_type, checked_args[i], generics, bindings,
            ),
          )
        }
        let rewritten : Array[Ty] = []
        let mut ok_all = type_names.length() > 0
        for n in type_names {
          match bindings.get(n) {
            Some(t) if !ty_equal(t, @ir.TRawPtr) && !ty_equal(t, @ir.TAny) =>
              rewritten.push(t)
            _ => {
              ok_all = false
              rewritten.push(@ir.TRawPtr)
            }
          }
        }
        if ok_all { rewritten } else { checked_args }
      } else {
        self.infer_generic_args(
          type_names, decl.params, decl.return_type, call, env, meta,
          impl_for=Some(impl_decl.for_type),
        )
      }
      let unresolved = fn(ty : Ty) -> Bool {
        ty_equal(ty, @ir.TRawPtr) || ty_equal(ty, @ir.TAny)
      }
      if type_args.length() != type_params.length() ||
        type_args.length() == 0 {
        self.report(
          meta,
          "泛型关联构造“" + key + "”需要 " + type_params.length().to_string() +
          " 个类型实参，按调用实参推断得到 " + type_args.length().to_string() + " 个。",
        )
        return None
      }
      for ty in type_args {
        if unresolved(ty) {
          self.report(
            meta,
            "泛型关联构造“" + key + "”的类型实参无法由调用实参确定。",
          )
          return None
        }
      }
      match self.specialize_generic_method(
        source_key, method_name, type_args, @ir.TRawPtr, meta,
      ) {
        Some(found) => found
        None => return None
      }
    }
    _ => return None
  }
  let (vals, tys) = self.lower_call_sig_arguments(
    b, env, sig, call.args, call.arg_labels, call.arg_optionals,
    None, meta,
  )
  Some(self.call_named(b, sig.name, vals, tys, meta, expected))
}

///|
/// 把值符号的再导出键回溯到声明包符号键（`pub using` 再导出），无映射时原样返回。
fn LowerCtx::canonical_link_key(self : LowerCtx, key : String) -> String {
  let mut current = key
  for _ in 0..<8 {
    match self.value_reexports.get(current) {
      Some(next) => if next == current {
        return current
      } else {
        current = next
      }
      None => return current
    }
  }
  current
}

///|
/// 确保源码链接函数的调用点实例链接项存在并返回其签名。
fn LowerCtx::ensure_linked_stub(
  self : LowerCtx,
  key : String,
  fallible : Bool,
  stub_ret : Ty,
  params : Array[Ty],
  error_ids : Array[@ir.TypeId],
  meta : @sem.NodeMeta,
) -> LowerSig {
  // 再导出键按声明包符号请求实现，否则链接项指向不存在的符号。
  let key = self.canonical_link_key(key)
  let instance = linked_stub_instance_key(key, fallible, stub_ret, params)
  match self.linked_stubs.get(instance) {
    Some(found) => found
    None => {
      let name = linked_stub_instance_name(key, instance)
      let stub_builder = new_func_builder(name, "sunlot_" + name, @ir.CInternal)
      stub_builder.set_return_type(stub_ret)
      for index, ty in params {
        ignore(stub_builder.add_param("参数" + index.to_string(), ty))
      }
      let default_value = lower_default_value(self, stub_builder, stub_ret, meta)
      if ty_equal(stub_ret, @ir.TUnit) {
        stub_builder.emit(instr_return_unit())
      } else {
        stub_builder.emit(instr_return(default_value))
      }
      let finished = { ..stub_builder.finish(), error_types: error_ids }
      let index = self.module.add_function(finished)
      let found : LowerSig = {
        name,
        index,
        params: params,
        ret: stub_ret,
        fallible,
        errors: error_ids,
        is_external: false,
        external_index: -1,
        is_syscall: false,
        param_specs: [],
      }
      self.linked_stubs[instance] = found
      found
    }
  }
}

///|
/// 以已降级实参调用源码链接函数，供函数值包装等内部场景使用。
fn LowerCtx::call_linked_values(
  self : LowerCtx,
  b : FuncBuilder,
  key : String,
  decl : @sem.LinkedFunctionSignature,
  values_in : Array[@ir.ValueId],
  tys_in : Array[Ty],
  base_ret : Ty,
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let error_ids = self.semantic_error_type_ids(decl.errors)
  let stub_ret = if decl.fallible {
    @ir.TErrorResult(base_ret, error_ids)
  } else {
    base_ret
  }
  let params : Array[Ty] = []
  for param_ty in decl.params {
    params.push(self.semantic_ty_to_ir(param_ty))
  }
  if params.length() != values_in.length() {
    self.report(
      meta,
      "链接函数“" + key + "”需要 " + params.length().to_string() +
      " 个实参，实际为 " + values_in.length().to_string() + " 个。",
    )
    return (lower_default_value(self, b, stub_ret, meta), stub_ret)
  }
  let sig = self.ensure_linked_stub(
    key, decl.fallible, stub_ret, params, error_ids, meta,
  )
  let values : Array[@ir.ValueId] = []
  for i in 0..<params.length() {
    let value_ty = if i < tys_in.length() { tys_in[i] } else { params[i] }
    values.push(
      lower_coerce(self, b, values_in[i], value_ty, params[i], meta),
    )
  }
  let result = if ty_equal(sig.ret, @ir.TUnit) {
    @ir.ValueId::from_int(-1)
  } else {
    b.new_value(sig.ret)
  }
  if decl.fallible {
    b.emit(instr_call_fallible(sig.index, values, result))
  } else {
    b.emit(instr_call(sig.index, values, result))
  }
  (result, sig.ret)
}

///|
/// 取可选参数的内部类型。
fn linked_optional_inner(ty : Ty) -> Ty {
  match ty {
    @ir.TOption(inner) => inner
    @ir.TErrorResult(inner, _) => inner
    _ => ty
  }
}

fn LowerCtx::lower_linked_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  key : String,
  decl : @sem.LinkedFunctionSignature,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected~ : Ty? = None,
) -> (@ir.ValueId, Ty) {
  let specialization_expected = match expected {
    Some(found) => Some(found)
    None => self.checked_type_of(meta)
  }
  match self.try_specialize_linked_generic(b, env, key, call, meta, specialization_expected) {
    Some(found) => return found
    None => ()
  }
  let ret_ir = self.semantic_ty_to_ir(decl.ret)
  // 内部桥接调用可能复用外层表达式元数据；声明为 Unit 的链接函数不应被
  // 外层 checked 类型覆盖为文本等非 Unit 返回类型。
  // 声明返回类型已具体化时以声明为准：调用点元数据复用外层表达式时，
  // 已检查类型可能是外层表达式的类型，不能覆盖链接函数的返回类型。
  let base_ret = if ty_equal(ret_ir, @ir.TUnit) {
    ret_ir
  } else if !generic_type_args_unresolved([ret_ir]) {
    match expected {
      Some(found) => found
      None => ret_ir
    }
  } else {
    match expected {
      Some(found) => found
      None => match self.checked_type_of(meta) {
        Some(found) => found
        None => ret_ir
      }
    }
  }
  let error_ids = self.semantic_error_type_ids(decl.errors)
  let mut error_polymorphic_only = decl.errors.length() > 0
  for error_ty in decl.errors {
    match error_ty {
      @sem.Type::GenericParam(name) if name == "__raise_polymorphic__" => ()
      _ => error_polymorphic_only = false
    }
  }
  let effective_fallible = decl.fallible && !error_polymorphic_only
  let stub_ret = if effective_fallible {
    @ir.TErrorResult(base_ret, error_ids)
  } else {
    base_ret
  }
  let params : Array[Ty] = []
  for param_ty in decl.params {
    params.push(self.semantic_ty_to_ir(param_ty))
  }
  let fallback_ty = stub_ret
  let values_by_param : Array[@ir.ValueId] = []
  let tys_by_param : Array[Ty] = []
  let provided : Array[Bool] = []
  for _ in params {
    values_by_param.push(@ir.ValueId::from_int(-1))
    tys_by_param.push(@ir.TRawPtr)
    provided.push(false)
  }
  let mut positional = 0
  for arg_index, arg in call.args {
    let label = if arg_index < call.arg_labels.length() {
      call.arg_labels[arg_index]
    } else {
      None
    }
    let param_index = match label {
      Some(name) => linked_param_index_by_label(decl.param_labels, name)
      None => {
        let mut found = -1
        let mut index = positional
        while index < params.length() {
          let kind = if index < decl.param_kinds.length() {
            decl.param_kinds[index]
          } else {
            "positional"
          }
          if !provided[index] && (kind == "positional" || kind.length() == 0) {
            found = index
            positional = index + 1
            break
          }
          index = index + 1
        }
        found
      }
    }
    if param_index < 0 {
      let label_text : String = match label {
        Some(name) => name
        None => "位置"
      }
      self.report(
        meta,
        "源码链接调用“" + key + "”没有与标签“" + label_text + "”匹配的参数。",
      )
      return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
    }
    let kind = if param_index < decl.param_kinds.length() {
      decl.param_kinds[param_index]
    } else {
      "positional"
    }
    let param_ty = params[param_index]
    let explicit_optional = kind == "optional" &&
      arg_index < call.arg_optionals.length() &&
      call.arg_optionals[arg_index]
    let expected_ty = if kind == "optional" && !explicit_optional {
      linked_optional_inner(param_ty)
    } else {
      param_ty
    }
    let (value, value_ty) = self.lower_expr(b, env, arg, Some(expected_ty))
    let coerced = lower_coerce(self, b, value, value_ty, expected_ty, meta)
    if kind == "optional" && !explicit_optional {
      let wrapped = self.lower_option_some(b, coerced, param_ty, meta)
      values_by_param[param_index] = wrapped
      tys_by_param[param_index] = param_ty
    } else {
      values_by_param[param_index] = coerced
      tys_by_param[param_index] = param_ty
    }
    provided[param_index] = true
  }
  for index in 0..<params.length() {
    if provided[index] {
      continue
    }
    let kind = if index < decl.param_kinds.length() {
      decl.param_kinds[index]
    } else {
      "positional"
    }
    let param_ty = params[index]
    if kind == "optional" {
      let none = self.lower_option_none(b, param_ty, meta)
      values_by_param[index] = none
      tys_by_param[index] = param_ty
    } else if kind == "default" {
      // 已折叠的常量默认值优先，避免依赖包常量在调用方环境不可见；
      // 只有在摘要未携带常量结果时才回退到调用方默认表达式。
      let default_value = if index < decl.param_defaults.length() {
        decl.param_defaults[index]
      } else {
        None
      }
      let default_expr = if index < decl.param_default_exprs.length() {
        decl.param_default_exprs[index]
      } else {
        None
      }
      match default_value {
        Some(value) => {
          let lowered = self.lower_linked_default(b, value, param_ty, meta)
          values_by_param[index] = lowered
          tys_by_param[index] = param_ty
        }
        None => match default_expr {
          Some(expr) => {
            let default_env = env.copy()
            for k in 0..<index {
              if k < decl.param_labels.length() &&
                values_by_param[k].to_int() >= 0 {
                match decl.param_labels[k] {
                  Some(pname) if pname.length() > 0 => {
                    let slot = b.add_slot(
                      self.fresh("默认参数_" + pname), params[k], true, false,
                    )
                    b.emit(instr_slot_write(slot, values_by_param[k]))
                    default_env.push({
                      name: pname,
                      slot,
                      ty: params[k],
                      mutable: false,
                    })
                  }
                  _ => ()
                }
              }
            }
            let saved_context = self.type_context_package
            self.type_context_package = lower_default_expr_package(key)
            let (raw, raw_ty) = self.lower_expr(
              b, default_env, expr, Some(param_ty),
            )
            self.type_context_package = saved_context
            values_by_param[index] = lower_coerce(self, b, raw, raw_ty, param_ty, meta)
            tys_by_param[index] = param_ty
          }
          None => {
            if ty_equal(param_ty, @ir.TRawPtr) || ty_equal(param_ty, @ir.TAny) {
              values_by_param[index] = lower_default_value(self, b, param_ty, meta)
              tys_by_param[index] = param_ty
            } else {
              self.report(
                meta,
                "源码链接调用“" + key + "”省略的默认参数不是字面量，当前只支持字面量默认值。",
              )
              return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
            }
          }
        }
      }
    } else {
      self.report(
        meta,
        "源码链接调用“" + key + "”缺少第 " + (index + 1).to_string() + " 个实参。",
      )
      return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
    }
  }
  let sig = self.ensure_linked_stub(
    key, effective_fallible, stub_ret, params, error_ids, meta,
  )
  let values : Array[@ir.ValueId] = []
  for index in 0..<params.length() {
    values.push(
      lower_coerce(
        self, b, values_by_param[index], tys_by_param[index],
        sig.params[index], meta,
      ),
    )
  }
  let result = if ty_equal(sig.ret, @ir.TUnit) {
    @ir.ValueId::from_int(-1)
  } else {
    b.new_value(sig.ret)
  }
  if effective_fallible {
    b.emit(instr_call_fallible(sig.index, values, result))
  } else {
    b.emit(instr_call(sig.index, values, result))
  }
  (result, sig.ret)
}

fn LowerCtx::scalar_constructor_type(
  self : LowerCtx,
  target : String,
  member : String,
) -> Ty? {
  let matches = match target {
    "moonbitlang/core/builtin" => true
    "moonbitlang/core/float" => member == "Float"
    "moonbitlang/core/double" => member == "Double"
    "moonbitlang/core/int16" => member == "Int16" || member == "UInt16"
    "moonbitlang/core/int64" => member == "Int64" || member == "UInt64"
    "moonbitlang/core/uint16" => member == "UInt16"
    "moonbitlang/core/uint64" => member == "UInt64"
    _ => false
  }
  if !matches {
    return None
  }
  match @sem.resolve_builtin_scalar_type(member) {
    Some(semantic_ty) => Some(self.semantic_ty_to_ir(semantic_ty))
    None => None
  }
}

fn LowerCtx::lower_package_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  alias : String,
  member : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let fallback_ty = match expected {
    Some(t) => t
    None => @ir.TRawPtr
  }
  let target = match self.resolve_package_target(alias) {
    Some(pkg) => pkg
    None => {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：未解析包别名“" + alias + "”。")
      return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
    }
  }
  let actual_member = self.resolve_package_member(alias, member)
  match self.scalar_constructor_type(target, actual_member) {
    Some(scalar_ty) => {
      if call.args.length() != 1 {
        self.report(meta, "标量构造调用需要且仅需要一个实参。")
        return (lower_default_value(self, b, scalar_ty, meta), scalar_ty)
      }
      let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(scalar_ty))
      let coerced = lower_coerce(self, b, value, value_ty, scalar_ty, meta)
      return (coerced, scalar_ty)
    }
    None => ()
  }
  // 包限定调用的内建原语分派：先按完整包成员符号匹配目录规范名，
  // 再由成员名回退解析通用内建原语。
  let qualified_symbol = target + "::" + actual_member
  match @builtin.resolve_builtin_function(qualified_symbol) {
    Some(func) => {
      if @builtin.builtin_function_rule_name(func) == qualified_symbol {
        return self.lower_semantic_builtin(
          b, env, func, call.args, meta, expected,
        )
      }
    }
    None => ()
  }
  match @builtin.resolve_builtin_function(actual_member) {
    Some(func) => match func {
      @builtin.BuiltinFunction::Panic | @builtin.BuiltinFunction::Eprintln |
      @builtin.BuiltinFunction::Exit =>
        return self.lower_semantic_builtin(b, env, func, call.args, meta, expected)
      _ => ()
    }
    None => ()
  }
  if target == "moonbitlang/core/builtin" && actual_member == "not" {
    if call.args.length() != 1 {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：not 需要且仅需要一个实参。")
      return (lower_default_value(self, b, @ir.TBool, meta), @ir.TBool)
    }
    let (value, value_ty) = self.lower_expr(b, env, call.args[0], Some(@ir.TBool))
    let cond = lower_coerce(self, b, value, value_ty, @ir.TBool, meta)
    let result = b.new_value(@ir.TBool)
    b.emit(instr_bool_not(result, cond))
    return (result, @ir.TBool)
  }
  if target == "moonbitlang/core/builtin" && actual_member == "compare" {
    if call.args.length() != 2 {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：compare 需要两个实参。")
      return (lower_default_value(self, b, ty_i32(), meta), ty_i32())
    }
    let left_ty = match self.infer_expr_type(env, call.args[0]) {
      Some(found) => found
      None => @ir.TRawPtr
    }
    let (left, left_actual) = self.lower_expr(b, env, call.args[0], Some(left_ty))
    let (right, right_actual) = self.lower_expr(b, env, call.args[1], Some(left_ty))
    let lhs = lower_coerce(self, b, left, left_actual, left_ty, meta)
    let rhs = lower_coerce(self, b, right, right_actual, left_ty, meta)
    let result = match left_ty {
      @ir.TText => self.runtime_call(b, "运行库_文本比较", [lhs, rhs], ty_i32(), meta)
      @ir.TFloat(_) => {
        let less = b.new_value(@ir.TBool)
        b.emit(instr_float_cmp(@ir.PLess, less, lhs, rhs))
        let greater = b.new_value(@ir.TBool)
        b.emit(instr_float_cmp(@ir.PGreater, greater, lhs, rhs))
        self.lower_three_way(b, less, greater, meta)
      }
      _ => {
        let less = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PLess, less, lhs, rhs))
        let greater = b.new_value(@ir.TBool)
        b.emit(instr_int_cmp(@ir.PGreater, greater, lhs, rhs))
        self.lower_three_way(b, less, greater, meta)
      }
    }
    return (result, ty_i32())
  }
  if target == "moonbitlang/core/builtin" && actual_member == "println" {
    if call.args.length() != 1 {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：println 需要且仅需要一个实参。")
      return (-1, @ir.TUnit)
    }
    let (value, vt) = self.lower_expr(b, env, call.args[0], None)
    let text = self.to_text(b, value, vt, meta)
    let _ = self.runtime_call(b, "写出文本", [text], @ir.TUnit, meta)
    let _ = self.runtime_call(b, "写出换行", [], @ir.TUnit, meta)
    return (-1, @ir.TUnit)
  }
  let checked_key = checked_meta_key(meta)
  let resolved_call = self.checked_calls.get(checked_key)
  let mut key = target + "::" + actual_member
  let call_type_args : Array[Ty] = []
  let mut resolved_symbol_key = ""
  match resolved_call {
    Some(resolution) => {
      for ty in resolution.type_arguments {
        call_type_args.push(self.semantic_ty_to_ir(ty))
      }
      if resolution.callee_symbol_key.length() > 0 {
        resolved_symbol_key = resolution.callee_symbol_key
        key = resolved_symbol_key
      }
    }
    None => ()
  }
  // 语义已解析为源码函数（含 `@ref.Ref` 这类关联构造子）时，精确符号
  // 优先于同名导入类型；泛型函数按调用点实参单态化，避免把参数退化为原始指针。
  if resolved_symbol_key.length() > 0 {
    // 语义对类型关联函数记录 `包::#impl:类型::方法`，泛型源码仓库按
    // 声明名登记为 `包::类型::方法`；两种键都尝试后再回退链接签名。
    let generic_keys : Array[String] = [resolved_symbol_key]
    if resolved_symbol_key.contains("#impl:") {
      let parts : Array[String] = []
      for part in resolved_symbol_key.split("#impl:") {
        parts.push(part.to_string())
      }
      if parts.length() == 2 && parts[1].length() > 0 {
        generic_keys.push(parts[0] + parts[1])
      }
    }
    for generic_key in generic_keys {
      if self.generic_sources.get(generic_key) is Some(item) {
        let mut type_args = call_type_args
        let specialized = match item.kind {
          @sem.TopItemKind::Function(decl) => {
            if type_args.length() == 0 && decl.type_params.length() > 0 {
              type_args = self.infer_generic_args_from_call(decl, call, meta)
            }
            self.specialize_generic_function(generic_key, type_args, meta)
          }
          @sem.TopItemKind::Impl(_) =>
            self.specialize_generic_method(
              generic_key, associated_last_segment(generic_key), type_args,
              @ir.TRawPtr, meta,
            )
          _ => None
        }
        match specialized {
          Some(sig) => {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, env, sig, call.args, call.arg_labels, call.arg_optionals,
              None, meta,
            )
            return self.call_named(b, sig.name, vals, tys, meta, expected)
          }
          None => ()
        }
      }
    }
    match self.linked_signatures.get(resolved_symbol_key) {
      Some(decl) =>
        return self.lower_linked_call(
          b, env, resolved_symbol_key, decl, call, meta,
        )
      None => ()
    }
  }
  match self.checked_enum_constructs.get(checked_key) {
    Some(resolution) => {
      let base = resolution.enum_type_id.pkg + "::" +
        resolution.enum_type_id.display_name
      match self.imported_types.get(base) {
        Some(item) => match item.kind {
          @sem.TopItemKind::Enum(decl) | @sem.TopItemKind::ErrorType(decl) => {
            let mut variant_index = -1
            for i in 0..<decl.variants.length() {
              let variant = decl.variants[i]
              if variant.name == resolution.variant_display_name ||
                variant_matches_member(variant.name, resolution.variant_name) {
                variant_index = i
              }
            }
            if variant_index >= 0 {
              let (v, ty) = self.lower_imported_variant_construct(
                b, env, base, decl, variant_index,
                call.args, call.arg_labels, meta, expected,
              )
              return (v, ty)
            }
          }
          _ => ()
        }
        None => ()
      }
    }
    None => ()
  }
  let constructor_key = target + "::#impl:" + actual_member + "::" +
    actual_member
  match self.linked_signatures.get(constructor_key) {
    Some(decl) =>
      return self.lower_linked_call(
        b, env, constructor_key, decl, call, meta,
      )
    None => ()
  }
  match self.imported_types.get(key) {
    Some(item) => match item.kind {
      @sem.TopItemKind::Struct(decl) => {
        let (v, ty) = self.lower_imported_struct_call(
          b, env, key, decl, call, meta, expected,
        )
        return (v, ty)
      }
      @sem.TopItemKind::Enum(decl) | @sem.TopItemKind::ErrorType(decl) => {
        let mut variant_index = -1
        for i in 0..<decl.variants.length() {
          if variant_matches_member(decl.variants[i].name, actual_member) {
            variant_index = i
          }
        }
        if variant_index >= 0 {
          let (v, ty) = self.lower_imported_variant_construct(
            b, env, key, decl, variant_index,
            call.args, call.arg_labels, meta, expected,
          )
          return (v, ty)
        }
      }
      _ => ()
    }
    None => ()
  }
  match self.find_imported_enum_variant(target, actual_member) {
    Some((base, decl, variant_index)) => {
      let (v, ty) = self.lower_imported_variant_construct(
        b, env, base, decl, variant_index,
        call.args, call.arg_labels, meta, expected,
      )
      return (v, ty)
    }
    None => ()
  }
  let final_generic_keys : Array[String] = [key]
  if key.contains("#impl:") {
    let parts : Array[String] = []
    for part in key.split("#impl:") {
      parts.push(part.to_string())
    }
    if parts.length() == 2 && parts[1].length() > 0 {
      final_generic_keys.push(parts[0] + parts[1])
    }
  }
  for generic_key in final_generic_keys {
    if self.generic_sources.get(generic_key) is Some(item) {
      let specialized = match item.kind {
        @sem.TopItemKind::Function(_) =>
          self.specialize_generic_function(generic_key, call_type_args, meta)
        @sem.TopItemKind::Impl(_) =>
          self.specialize_generic_method(
            generic_key, associated_last_segment(generic_key), call_type_args,
            @ir.TRawPtr, meta,
          )
        _ => None
      }
      match specialized {
        Some(sig) => {
          let (vals, tys) = self.lower_call_sig_arguments(
            b, env, sig, call.args, call.arg_labels, call.arg_optionals,
            None, meta,
          )
          return self.call_named(b, sig.name, vals, tys, meta, expected)
        }
        None => ()
      }
    }
  }
  match self.linked_signatures.get(key) {
    Some(decl) => return self.lower_linked_call(b, env, key, decl, call, meta)
    None => ()
  }
  self.report(
    meta,
    "包限定调用“@" + alias + "." + member + "”（包“" + target +
    "”）既不是已编译源码函数，也不是编译器内建原语。",
  )
  (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
}

///|
/// 从链接符号键（`包::类型::方法` 或 `包::函数`）取所属包路径。
fn lower_default_expr_package(key : String) -> String {
  let parts : Array[String] = []
  for part in key.split("::") {
    parts.push(part.to_string())
  }
  if parts.length() >= 3 {
    let mut pkg = parts[0]
    for i in 1..<(parts.length() - 2) {
      pkg = pkg + "::" + parts[i]
    }
    pkg
  } else {
    parts[0]
  }
}
