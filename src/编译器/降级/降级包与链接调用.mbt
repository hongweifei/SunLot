///|
/// 降级包与链接调用：包限定调用映射、链接默认值与外部调用。

fn LowerCtx::resolve_package_target(self : LowerCtx, alias : String) -> String? {
  match self.package_aliases.get(alias) {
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

/// 把 moonbitlang/core 包限定成员映射到内建原语对应的运行库函数。
fn core_package_runtime_function(pkg_path : String, member : String) -> String? {
  match pkg_path {
    "moonbitlang/core/env" =>
      if member == "exit" || member == "退出" {
        Some("退出")
      } else {
        None
      }
    "moonbitlang/core/string" => match member {
      "length" => Some("运行库_文本长度")
      "get" | "at" | "unsafe_get" => Some("运行库_文本取码元")
      "add" | "concat" => Some("运行库_文本连接")
      "equal" | "eq" => Some("运行库_文本相等")
      "compare" => Some("运行库_文本比较")
      "substring" => Some("运行库_文本切片")
      "view" | "clamped_view" => Some("运行库_文本视图构造")
      _ => None
    }
    "moonbitlang/core/bytes" => match member {
      "length" => Some("运行库_字节串长度")
      "get" | "at" | "unsafe_get" => Some("运行库_字节串取字节")
      "make" | "new" => Some("运行库_字节串新建")
      "equal" | "eq" => Some("运行库_字节串相等")
      "compare" => Some("运行库_字节串比较")
      "view" | "clamped_view" => Some("运行库_字节视图构造")
      _ => None
    }
    "moonbitlang/core/array" => match member {
      "length" => Some("运行库_数组长度")
      "get" | "unsafe_get" => Some("运行库_数组取")
      "set" | "unsafe_set" => Some("运行库_数组置")
      "make" | "new" => Some("运行库_数组分配")
      "view" | "clamped_view" => Some("运行库_数组视图构造")
      "rev_iter" => Some("运行库_创建数组迭代器")
      _ => None
    }
    "moonbitlang/core/fixedarray" => match member {
      "length" => Some("运行库_定长数组长度")
      "get" | "unsafe_get" => Some("运行库_定长数组取")
      "set" | "unsafe_set" => Some("运行库_定长数组置")
      "make" | "make_uninit" => Some("运行库_定长数组新建")
      "copy" => Some("运行库_定长数组复制")
      "fill" => Some("运行库_定长数组填充")
      _ => None
    }
    "moonbitlang/core/arrayview" | "moonbitlang/core/mutarrayview"
    | "moonbitlang/core/readonlyarray" => match member {
      "length" => Some("运行库_数组视图长度")
      "get" | "unsafe_get" => Some("运行库_数组视图取")
      "set" | "unsafe_set" => Some("运行库_数组视图置")
      "view" | "clamped_view" => Some("运行库_数组视图构造")
      "buf" => Some("运行库_视图持有缓冲")
      _ => None
    }
    "moonbitlang/core/builtin" => match member {
      "abort" => Some("运行库_中止")
      "panic" => Some("运行库_恐慌")
      "eprintln" => Some("写出错误文本")
      _ => None
    }
    _ => None
  }
}

fn LowerCtx::lower_runtime_call_checked(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  runtime_name : String,
  args : Array[@sem.Expr],
  meta : @sem.NodeMeta,
) -> (@ir.ValueId, Ty) {
  let sig = match self.find_sig(runtime_name) {
    Some(s) => s
    None => {
      self.report(meta, "包限定调用映射到运行库函数“" + runtime_name + "”，但当前模块缺少该运行库函数。")
      return (lower_default_value(self, b, @ir.TRawPtr, meta), @ir.TRawPtr)
    }
  }
  if args.length() != sig.params.length() {
    self.report(
      meta,
      "包限定调用映射到运行库函数“" + runtime_name + "”需要 " +
      sig.params.length().to_string() + " 个实参，实际为 " + args.length().to_string() + "。",
    )
    return (lower_default_value(self, b, sig.ret, meta), sig.ret)
  }
  let values : Array[@ir.ValueId] = []
  for i in 0..<args.length() {
    let (v, vt) = self.lower_expr(b, env, args[i], Some(sig.params[i]))
    values.push(lower_coerce(self, b, v, vt, sig.params[i], meta))
  }
  let result = if ty_equal(sig.ret, @ir.TUnit) { @ir.ValueId::from_int(-1) } else { b.new_value(sig.ret) }
  b.emit(instr_call(sig.index, values, result))
  (result, sig.ret)
}

///|
/// 为已编译源码包的函数创建链接桩并返回调用结果。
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
) -> (@ir.ValueId, Ty) {
  let ret_ir = self.semantic_ty_to_ir(decl.ret)
  let base_ret = match self.checked_type_of(meta) {
    Some(found) => found
    None => ret_ir
  }
  let error_ids : Array[@ir.TypeId] = []
  for error_ty in decl.errors {
    match self.semantic_ty_to_ir(error_ty) {
      @ir.TError(Some(id)) => error_ids.push(id)
      _ => ()
    }
  }
  let stub_ret = if decl.fallible {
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
          if !provided[index] {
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
    let expected_ty = if kind == "optional" {
      linked_optional_inner(param_ty)
    } else {
      param_ty
    }
    let (value, value_ty) = self.lower_expr(b, env, arg, Some(expected_ty))
    let coerced = lower_coerce(self, b, value, value_ty, expected_ty, meta)
    if kind == "optional" {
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
      let default_value = if index < decl.param_defaults.length() {
        decl.param_defaults[index]
      } else {
        None
      }
      match default_value {
        Some(value) => {
          let lowered = self.lower_linked_default(b, value, param_ty, meta)
          values_by_param[index] = lowered
          tys_by_param[index] = param_ty
        }
        None => {
          self.report(
            meta,
            "源码链接调用“" + key + "”省略的默认参数不是字面量，当前只支持字面量默认值。",
          )
          return (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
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
  let sig = match self.linked_stubs.get(key) {
    Some(found) => {
      if !ty_equal(found.ret, stub_ret) {
        self.report(
          meta,
          "链接函数“" + key + "”在不同调用点的返回类型不一致，需要单态化。",
        )
      }
      found
    }
    None => {
      let name = 链接桩名称(key)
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
      let index = self.module.add_function(stub_builder.finish())
      let found : LowerSig = {
        name,
        index,
        params: params,
        ret: stub_ret,
        fallible: decl.fallible,
        errors: [],
        is_external: false,
        external_index: -1,
        is_syscall: false,
        param_specs: [],
      }
      self.linked_stubs[key] = found
      found
    }
  }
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
  if decl.fallible {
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
  if target == "moonbitlang/core/env" &&
    (actual_member == "exit" || actual_member == "退出" || member == "退出") {
    if call.args.length() != 1 {
      self.report(meta, "包限定调用“@" + alias + "." + member + "”：退出需要且仅需要一个整数实参。")
      return (-1, @ir.TUnit)
    }
    let (value, vt) = self.lower_expr(b, env, call.args[0], Some(ty_i32()))
    let coerced = lower_coerce(self, b, value, vt, ty_i32(), meta)
    let _ = self.runtime_call(b, "退出", [coerced], @ir.TUnit, meta)
    return (-1, @ir.TUnit)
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
  let constructor_key = target + "::#impl:" + actual_member + "::" +
    actual_member
  match self.linked_signatures.get(constructor_key) {
    Some(decl) =>
      return self.lower_linked_call(
        b, env, constructor_key, decl, call, meta,
      )
    None => ()
  }
  let key = target + "::" + actual_member
  match self.imported_types.get(key) {
    Some(item) => match item.kind {
      @sem.TopItemKind::Struct(decl) => {
        let (v, ty) = self.lower_imported_struct_call(
          b, env, key, decl, call, meta, expected,
        )
        return (v, ty)
      }
      @sem.TopItemKind::Enum(decl) => {
        let mut variant_index = -1
        for i in 0..<decl.variants.length() {
          if decl.variants[i].name == actual_member {
            variant_index = i
          }
        }
        if variant_index >= 0 {
          let (v, ty) = self.lower_imported_enum_ctor_call(
            b, env, key, decl, variant_index, call, meta, expected,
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
      let (v, ty) = self.lower_imported_enum_ctor_call(
        b, env, base, decl, variant_index, call, meta, expected,
      )
      return (v, ty)
    }
    None => ()
  }
  if self.generic_sources.get(key) is Some(_) {
    let type_args : Array[Ty] = match self.checked_calls.get(checked_meta_key(meta)) {
      Some(resolution) => {
        let converted : Array[Ty] = []
        for ty in resolution.type_arguments {
          converted.push(self.semantic_ty_to_ir(ty))
        }
        converted
      }
      None => []
    }
    match self.specialize_generic_function(key, type_args, meta) {
      Some(sig) => {
        let (vals, tys) = self.lower_call_sig_arguments(
          b, env, sig, call.args, call.arg_labels, None, meta,
        )
        return self.call_named(b, sig.name, vals, tys, meta, expected)
      }
      None => ()
    }
  }
  match self.linked_signatures.get(key) {
    Some(decl) => return self.lower_linked_call(b, env, key, decl, call, meta)
    None => ()
  }
  match core_package_runtime_function(target, actual_member) {
    Some(runtime_name) => self.lower_runtime_call_checked(b, env, runtime_name, call.args, meta)
    None => {
      self.report(
        meta,
        "包限定调用“@" + alias + "." + member + "”（包“" + target +
        "”）没有可用的内建原语或运行库映射。",
      )
      (lower_default_value(self, b, fallback_ty, meta), fallback_ty)
    }
  }
}

///|
/// 判断包是否由内建原语或运行库函数提供，避免源码编译与运行库映射重复。
pub fn 生态包使用运行库映射(pkg_path : String) -> Bool {
  match pkg_path {
    "moonbitlang/core/builtin" | "moonbitlang/core/env" |
    "moonbitlang/core/string" | "moonbitlang/core/bytes" |
    "moonbitlang/core/array" | "moonbitlang/core/fixedarray" |
    "moonbitlang/core/arrayview" | "moonbitlang/core/mutarrayview" |
    "moonbitlang/core/readonlyarray" => true
    _ => false
  }
}
