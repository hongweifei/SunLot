///|
/// 降级特质分派：实现键候选、泛型方法查找与静态/接收者特质派发。

///|
/// 为具体类型生成实现方法查找候选键。
fn lower_impl_key_candidates(ty : Ty) -> Array[String] {
  let keys : Array[String] = []
  match ty {
    @ir.TInt(@ir.I32, @ir.Signed) => {
      keys.push("Int32")
      keys.push("Int")
      keys.push("整数")
    }
    @ir.TInt(@ir.I64, @ir.Signed) => {
      keys.push("Int64")
      keys.push("长整数")
    }
    @ir.TInt(@ir.I16, @ir.Signed) => {
      keys.push("Int16")
      keys.push("整数16")
    }
    @ir.TInt(@ir.I16, @ir.Unsigned) => {
      keys.push("UInt16")
      keys.push("无符号整数16")
    }
    @ir.TInt(@ir.I32, @ir.Unsigned) => {
      keys.push("UInt")
      keys.push("UInt32")
      keys.push("无符号整数32")
    }
    @ir.TInt(@ir.I64, @ir.Unsigned) => {
      keys.push("UInt64")
      keys.push("无符号整数64")
    }
    @ir.TInt(@ir.I8, @ir.Unsigned) => {
      keys.push("Byte")
      keys.push("字节")
      keys.push("UInt8")
    }
    @ir.TInt(@ir.I8, @ir.Signed) => {
      keys.push("Int8")
      keys.push("整数8")
    }
    @ir.TFloat(@ir.F64) => {
      keys.push("Double")
      keys.push("数值")
    }
    @ir.TFloat(@ir.F32) => {
      keys.push("Float")
      keys.push("单精度浮点数")
    }
    @ir.TText => {
      keys.push("String")
      keys.push("文本")
    }
    @ir.TStringView => {
      keys.push("StringView")
      keys.push("文本视图")
    }
    @ir.TBytes => {
      keys.push("Bytes")
      keys.push("字节串")
    }
    @ir.TBytesView => {
      keys.push("BytesView")
      keys.push("字节视图")
    }
    @ir.TArrayView(_, _) => {
      keys.push("ArrayView")
      keys.push("MutArrayView")
      keys.push("ReadOnlyArray")
    }
    @ir.TArray(_) => {
      // 内建容器名 ↔ 源码声明名的别名：未初始化数组/定长数组/数组在 IR 里同源；
      // 按实际表示优先，避免 `Array` 先到 `FixedArray::default` 一类异种实现。
      keys.push("Array")
      keys.push("表")
      keys.push("FixedArray")
      keys.push("定长表")
      keys.push("UninitializedArray")
      keys.push("未初始化数组")
    }
    @ir.TFixedArray(_, _) => {
      keys.push("FixedArray")
      keys.push("定长表")
      keys.push("UninitializedArray")
      keys.push("未初始化数组")
      keys.push("Array")
      keys.push("表")
    }
    @ir.TOption(_) => {
      keys.push("Option")
    }
    @ir.TVector(_) => {
      keys.push("V128")
    }
    @ir.TBool => {
      keys.push("Bool")
      keys.push("布尔")
    }
    @ir.TChar => {
      keys.push("Char")
      keys.push("字符")
    }
    @ir.TUnit => {
      keys.push("Unit")
      keys.push("空")
    }
    _ => ()
  }
  keys
}

///|
/// 内建容器类型在泛型实现上的类型实参：表/定长表/视图取元素，映射取键值。
fn builtin_generic_type_args(ty : Ty) -> Array[Ty]? {
  match ty {
    @ir.TArray(elem) | @ir.TFixedArray(elem, _) | @ir.TArrayView(elem, _) =>
      Some([elem])
    @ir.TMap(key, value) => Some([key, value])
    _ => None
  }
}

fn last_type_name_segment(name : String) -> String {
  let chars = name.to_array()
  let mut cut = -1
  let mut i = 0
  while i + 1 < chars.length() {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
    }
    i = i + 1
  }
  if cut >= 0 {
    String::from_array(chars[(cut + 2):chars.length()])
  } else {
    name
  }
}

fn LowerCtx::find_generic_method_key(
  self : LowerCtx,
  base : String,
  method_name : String,
) -> String? {
  let exact = self.current_package_path + "::" + base + "::" + method_name
  if self.generic_sources.get(exact) is Some(_) {
    return Some(exact)
  }
  let suffix = generic_method_key_suffix(base, method_name)
  let suffix_len = suffix.length()
  for candidate in self.generic_sources.keys() {
    if @pub.text_ends_with(candidate, suffix) {
      // 基名必须落在 `::` 段边界上：`Array::output` 不能命中 `FixedArray::output`。
      let chars = candidate.to_array()
      let start = chars.length() - suffix_len
      if start <= 0 || chars[start - 1] == ':' {
        return Some(candidate)
      }
    }
  }
  None
}

///|
/// 泛型方法在 `generic_sources` 里的键后缀：键形如 `包::类型::方法`，`base` 可能已带包路径。
pub fn generic_method_key_suffix(base : String, method_name : String) -> String {
  base + "::" + method_name
}

///|
/// 在已求值的接收者上派发特质方法。
fn LowerCtx::lower_trait_dispatch_core(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  method_name : String,
  rest_args : Array[@sem.Expr],
  rest_labels : Array[String?],
  rest_optionals : Array[Bool],
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let candidates = lower_impl_key_candidates(receiver_ty)
  let mut receiver_full = ""
  match receiver_ty {
    @ir.TStruct(id) => {
      let full = self.struct_name_of(id)
      if full.length() > 0 {
        receiver_full = full
      }
    }
    @ir.TEnum(id) => {
      let full = self.enum_name_of(id)
      if full.length() > 0 {
        receiver_full = full
      }
    }
    @ir.TError(Some(id)) => {
      let full = self.error_owner_name(id)
      if full.length() > 0 {
        receiver_full = full
      }
    }
    @ir.TError(None) => {
      candidates.push("Error")
      candidates.push("错误")
    }
    _ => ()
  }
  if receiver_full.length() > 0 {
    candidates.push(receiver_full)
    let receiver_short = last_type_name_segment(receiver_full)
    let skip_short = receiver_short != receiver_full &&
      (self.struct_ids.get(receiver_short) is Some(_) ||
        self.enum_ids.get(receiver_short) is Some(_) ||
        self.error_ids.get(receiver_short) is Some(_) ||
        self.aliases.get(receiver_short) is Some(_))
    if !skip_short {
      candidates.push(receiver_short)
    }
  }
  // 归一化后的实参类型，用于筛掉形参不能接受实参的候选实现。
  let dispatch_arg_tys : Array[Ty?] = [Some(receiver_ty)]
  for item in rest_args {
    dispatch_arg_tys.push(self.infer_expr_type(env, item))
  }
  // 语义已检查的特质派发带归属特质名；同名方法跨特质共存（如 Show::output 与
  // Leb128::output）时先按「特质::类型::方法」精确命中，避免取到同名的另一特质实现。
  let trait_hint : String = match self.checked_calls.get(checked_meta_key(meta)) {
    Some(res) => if res.trait_dispatch {
      match res.trait_id {
        Some(tid) => tid.display_name
        None => ""
      }
    } else {
      ""
    }
    None => ""
  }
  if trait_hint.length() > 0 {
    for key in candidates {
      match self.trait_impl_methods.get(
        trait_hint + "::" + key + "::" + method_name,
      ) {
        Some(symbol) => match self.find_sig(symbol) {
          Some(sig) => if self.lower_sig_accepts(sig, dispatch_arg_tys) {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, env, sig, rest_args, rest_labels, rest_optionals,
              Some(receiver), meta,
            )
            return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
          } else {
            ()
          }
          None => ()
        }
        None => ()
      }
    }
  }
  for key in candidates {
    match self.impl_methods.get(key + "::" + method_name) {
      Some(symbol) => match self.find_sig(symbol) {
        Some(sig) => if self.lower_sig_accepts(sig, dispatch_arg_tys) {
          let (vals, tys) = self.lower_call_sig_arguments(
            b, env, sig, rest_args, rest_labels, rest_optionals,
            Some(receiver), meta,
          )
          return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
        } else {
          ()
        }
        None => ()
      }
      None => ()
    }
  }
  // 单态调用点缺 checked_calls，或检查结果仅为未绑定具体实现的抽象特质派发时，
  // 按具体接收者类型候选键查找当前源码包或跨包链接签名中的非泛型 impl 实现
  // （如 Debug::to_repr 的 #impl:Int32::to_repr）。
  let needs_linked_impl = self.ignore_checked_metadata ||
    (match self.checked_calls.get(checked_meta_key(meta)) {
      None => true
      Some(resolution) =>
        resolution.trait_dispatch && resolution.impl_target is None
    })
  if needs_linked_impl {
    let mut exact_linked_key = ""
    if receiver_full.length() > 0 {
      let receiver_short = last_type_name_segment(receiver_full)
      let receiver_package = if receiver_full.contains("::") {
        base_package_of(receiver_full)
      } else {
        self.current_package_path
      }
      if receiver_package.length() > 0 {
        let short_key = receiver_package + "::#impl:" + receiver_short +
          "::" + method_name
        if self.linked_signatures.get(short_key) is Some(_) {
          exact_linked_key = short_key
        } else {
          let full_key = receiver_package + "::#impl:" + receiver_full +
            "::" + method_name
          if self.linked_signatures.get(full_key) is Some(_) {
            exact_linked_key = full_key
          }
        }
      }
    }
    for key in candidates {
      if self.find_generic_method_key(key, method_name) is Some(_) {
        continue
      }
      let mut linked_key = if exact_linked_key.length() > 0 &&
        self.lower_linked_key_accepts(exact_linked_key, dispatch_arg_tys) {
        exact_linked_key
      } else {
        ""
      }
      if linked_key.length() == 0 && self.type_context_package.length() > 0 {
        let preferred = self.type_context_package + "::#impl:" + key +
          "::" + method_name
        if self.lower_linked_key_accepts(preferred, dispatch_arg_tys) {
          linked_key = preferred
        }
      }
      if linked_key.length() == 0 {
        let suffix = "::#impl:" + key + "::" + method_name
        let matches : Array[String] = []
        for candidate in self.linked_signatures.keys() {
          if @pub.text_ends_with(candidate, suffix) {
            matches.push(candidate)
          }
        }
        if matches.length() > 0 {
          // 按实参类型与候选形参类型筛选，要求唯一命中；多命中视为歧义，不任选。
          let chosen : Array[String] = []
          for candidate in matches {
            if self.lower_linked_key_accepts(candidate, dispatch_arg_tys) {
              chosen.push(candidate)
            }
          }
          if chosen.length() == 1 {
            linked_key = chosen[0]
          } else if chosen.length() > 1 {
            self.report(
              meta,
              "特质方法“" + method_name + "”在该类型上存在多个同名实现（" +
              chosen.join("、") + "），无法确定调用目标。",
            )
          }
        }
      }
      match self.linked_signatures.get(linked_key) {
        Some(decl) if linked_key.length() > 0 => {
          let temp_name = self.fresh("特质接收者")
          let temp_slot = b.add_slot(temp_name, receiver_ty, true, false)
          b.emit(instr_slot_write(temp_slot, receiver))
          let synthetic_args : Array[@sem.Expr] = [{
            kind: @sem.ExprKind::Var(temp_name),
            meta,
          }]
          for item in rest_args {
            synthetic_args.push(item)
          }
          let synthetic_labels : Array[String?] = [None]
          for item in rest_labels {
            synthetic_labels.push(item)
          }
          let synthetic_optionals : Array[Bool] = [false]
          for item in rest_optionals {
            synthetic_optionals.push(item)
          }
          let synthetic_call : @sem.CallExpr = {
            callee: { kind: @sem.ExprKind::Var(temp_name), meta },
            args: synthetic_args,
            arg_labels: synthetic_labels,
            arg_optionals: synthetic_optionals,
            style: @sem.CallStyle::Direct,
            type_args: [],
            meta,
          }
          let temp_env = env.copy()
          temp_env.push({
            name: temp_name,
            slot: temp_slot,
            ty: receiver_ty,
            mutable: true,
          })
          return Some(self.lower_linked_call(
            b, temp_env, linked_key, decl, synthetic_call, meta, expected~,
          ))
        }
        _ => ()
      }
    }
  }
  let generic_attempts : Array[(String, Array[Ty])] = []
  match receiver_ty {
    @ir.TArray(elem) => generic_attempts.push(("Array", [elem]))
    @ir.TFixedArray(elem, _) => generic_attempts.push(("FixedArray", [elem]))
    @ir.TArrayView(elem, mutability) => {
      if mutability is @ir.ViewMutable {
        generic_attempts.push(("MutArrayView", [elem]))
        generic_attempts.push(("ArrayView", [elem]))
      } else {
        generic_attempts.push(("ArrayView", [elem]))
        generic_attempts.push(("ReadOnlyArray", [elem]))
      }
    }
    @ir.TOption(elem) => generic_attempts.push(("Option", [elem]))
    @ir.TStringView => generic_attempts.push(("StringView", []))
    @ir.TBytesView => generic_attempts.push(("BytesView", []))
    @ir.TMap(key, value) => generic_attempts.push(("Map", [key, value]))
    @ir.TErrorResult(ok, _) => {
      generic_attempts.push(("Option", [ok]))
      generic_attempts.push(("Result", [ok, @ir.TRawPtr]))
    }
    @ir.TTuple(items) => {
      generic_attempts.push(("Tuple" + items.length().to_string(), items))
    }
    @ir.TStruct(id) | @ir.TEnum(id) => {
      match self.specialized_type_base.get(id) {
        Some(base) => match self.specialized_type_args.get(id) {
          Some(args) => generic_attempts.push((last_type_name_segment(base), args))
          None => ()
        }
        None => ()
      }
    }
    _ => ()
  }
  if method_name == "hash" && rest_args.length() == 0 {
    let hashed : @ir.ValueId? = match receiver_ty {
      @ir.TInt(_, _) | @ir.TChar =>
        Some(lower_coerce(self, b, receiver, receiver_ty, ty_i32(), meta))
      @ir.TBool => Some(self.lower_bool_int(b, receiver))
      @ir.TText => Some(self.runtime_call(
        b, "运行库_文本哈希", [receiver], ty_i32(), meta,
      ))
      _ => None
    }
    match hashed {
      Some(value) => return Some((value, ty_i32()))
      None => ()
    }
  }
  // 标量接收者的比较特质方法按内建比较规则降级，结果取 -1、0、1。
  if method_name == "compare" && rest_args.length() == 1 {
    let scalar = match receiver_ty {
      @ir.TInt(_, _) | @ir.TChar | @ir.TFloat(_) => true
      _ => false
    }
    if scalar {
      let (other, other_ty) = self.lower_expr(b, env, rest_args[0], Some(receiver_ty))
      let right = lower_coerce(self, b, other, other_ty, receiver_ty, meta)
      let less = b.new_value(@ir.TBool)
      let greater = b.new_value(@ir.TBool)
      match receiver_ty {
        @ir.TFloat(_) => {
          b.emit(instr_float_cmp(@ir.PLess, less, receiver, right))
          b.emit(instr_float_cmp(@ir.PGreater, greater, receiver, right))
        }
        _ => {
          b.emit(instr_int_cmp(@ir.PLess, less, receiver, right))
          b.emit(instr_int_cmp(@ir.PGreater, greater, receiver, right))
        }
      }
      let one = self.int_const(b, ty_i32(), 1L)
      let zero = self.int_const(b, ty_i32(), 0L)
      let negative = self.int_const(b, ty_i32(), -1L)
      let positive = self.lower_choose_value(b, greater, one, zero, ty_i32(), meta)
      let result = self.lower_choose_value(
        b, less, negative, positive, ty_i32(), meta,
      )
      return Some((result, ty_i32()))
    }
  }
  for attempt in generic_attempts {
    let base = attempt.0
    let mut type_args = attempt.1
    match self.find_generic_method_key(base, method_name) {
      Some(generic_key) => {
        if type_args.length() == 0 || generic_type_args_unresolved(type_args) {
          match self.infer_generic_method_call_args(
            generic_key, method_name, rest_args, meta, expected,
          ) {
            Some(inferred) =>
              if type_args.length() == 0 {
                type_args = inferred
              } else {
                for i in 0..<type_args.length() {
                  if i < inferred.length() &&
                    (ty_equal(type_args[i], @ir.TRawPtr) ||
                      ty_equal(type_args[i], @ir.TAny)) &&
                    !generic_type_args_unresolved([inferred[i]]) {
                    type_args[i] = inferred[i]
                  }
                }
              }
            None => ()
          }
        }
        let completed_args = self.complete_generic_method_type_args(
          generic_key, method_name, type_args, rest_args, meta, expected,
        )
        match self.specialize_generic_method(
          generic_key, method_name, completed_args, receiver_ty, meta,
        ) {
          Some(sig) => {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, env, sig, rest_args, rest_labels, rest_optionals,
              Some(receiver), meta,
            )
            return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
          }
          None => ()
        }
      }
      None => ()
    }
  }
  match self.lower_trait_default_body(
    b, env, receiver, receiver_ty, method_name, rest_args, rest_labels,
    rest_optionals, meta, expected,
  ) {
    Some(found) => return Some(found)
    None => ()
  }
  None
}

///|
/// 按方法名在缺省方法体仓库中唯一匹配；存在多个同名方法时返回空。
fn LowerCtx::unique_trait_default_source(
  self : LowerCtx,
  method_name : String,
) -> String? {
  let suffix = "::" + method_name
  let mut found : String? = None
  for key in self.trait_default_sources.keys() {
    if @pub.text_ends_with(key, suffix) {
      match self.trait_default_sources.get(key) {
        Some(source_key) => match found {
          Some(_) => return None
          None => found = Some(source_key)
        }
        None => ()
      }
    }
  }
  found
}

///|
/// 限定调用 `类型参数::方法(接收者, ...)` 在语义判定为特质缺省方法体时
/// 按声明实例化。接收者取首个实参；未命中时不产生任何降级结果。
fn LowerCtx::lower_qualified_default_body_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  method_name : String,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let resolution = match self.checked_calls.get(checked_meta_key(meta)) {
    Some(found) => found
    None => return None
  }
  if !resolution.trait_dispatch || resolution.impl_target is Some(_) {
    return None
  }
  let trait_id = match resolution.trait_id {
    Some(found) => found
    None => return None
  }
  let declared_name = match resolution.trait_method_name {
    Some(found) => found
    None => method_name
  }
  if self.trait_default_sources.get(
    trait_id.display_name + "::" + declared_name,
  ) is None {
    return None
  }
  if call.args.length() == 0 {
    return None
  }
  let (receiver, receiver_ty) = self.lower_expr(b, env, call.args[0], None)
  let rest_args : Array[@sem.Expr] = []
  for i in 1..<call.args.length() {
    rest_args.push(call.args[i])
  }
  let rest_labels : Array[String?] = []
  for i in 1..<call.arg_labels.length() {
    rest_labels.push(call.arg_labels[i])
  }
  let rest_optionals : Array[Bool] = []
  for i in 1..<call.arg_optionals.length() {
    rest_optionals.push(call.arg_optionals[i])
  }
  self.lower_trait_default_body(
    b, env, receiver, receiver_ty, method_name, rest_args, rest_labels,
    rest_optionals, meta, expected,
  )
}

///|
/// 语义判定为特质方法派发且具体类型未覆写时，按特质声明的缺省方法体
/// 在接收者类型上生成单态实例并调用。
fn LowerCtx::lower_trait_default_body(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  method_name : String,
  rest_args : Array[@sem.Expr],
  rest_labels : Array[String?],
  rest_optionals : Array[Bool],
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  // 调用点元数据缺失时按方法名在缺省方法体仓库中唯一匹配。
  let located : String? = match self.checked_calls.get(checked_meta_key(meta)) {
    Some(resolution) => if resolution.trait_dispatch {
      match resolution.trait_id {
        Some(trait_id) => {
          let declared_name = match resolution.trait_method_name {
            Some(found) => found
            None => method_name
          }
          match self.trait_default_sources.get(
            trait_id.display_name + "::" + declared_name,
          ) {
            Some(found) => Some(found)
            None => self.unique_trait_default_source(method_name)
          }
        }
        None => self.unique_trait_default_source(method_name)
      }
    } else {
      self.unique_trait_default_source(method_name)
    }
    None => self.unique_trait_default_source(method_name)
  }
  let source_key = match located {
    Some(found) => found
    None => return None
  }
  let declared_name = associated_last_segment(source_key)
  let sig = match self.specialize_generic_method(
    source_key, declared_name, [receiver_ty], receiver_ty, meta,
  ) {
    Some(found) => found
    None => return None
  }
  let (vals, tys) = self.lower_call_sig_arguments(
    b, env, sig, rest_args, rest_labels, rest_optionals,
    Some(receiver), meta,
  )
  Some(self.call_named(b, sig.name, vals, tys, meta, expected))
}

///|
/// 按特质静态写法派发到具体类型实现，例如 Debug::to_repr(value)。
fn LowerCtx::lower_trait_method_dispatch(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver : @ir.ValueId,
  receiver_ty : Ty,
  method_name : String,
  call : @sem.CallExpr,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let rest_args : Array[@sem.Expr] = []
  for i in 1..<call.args.length() {
    rest_args.push(call.args[i])
  }
  let rest_labels : Array[String?] = []
  for i in 1..<call.arg_labels.length() {
    rest_labels.push(call.arg_labels[i])
  }
  let rest_optionals : Array[Bool] = []
  for i in 1..<call.arg_optionals.length() {
    rest_optionals.push(call.arg_optionals[i])
  }
  self.lower_trait_dispatch_core(
    b, env, receiver, receiver_ty, method_name, rest_args, rest_labels,
    rest_optionals, meta, expected,
  )
}

///|
/// 无接收者实参的特质静态方法按接收者类型派发，例如 `Default::default()`。
fn LowerCtx::lower_trait_static_by_type(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  receiver_ty : Ty,
  method_name : String,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty)? {
  let candidates = lower_impl_key_candidates(receiver_ty)
  match receiver_ty {
    @ir.TStruct(id) => {
      let full = self.struct_name_of(id)
      if full.length() > 0 {
        candidates.push(full)
        candidates.push(last_type_name_segment(full))
      }
      // 泛型实例名带实参（`Map<整数32,整数32>`）：按特化基名再查一次实现。
      match self.specialized_type_base.get(id) {
        Some(base) if base.length() > 0 => {
          candidates.push(base)
          candidates.push(last_type_name_segment(base))
        }
        _ => ()
      }
    }
    @ir.TEnum(id) => {
      let full = self.enum_name_of(id)
      if full.length() > 0 {
        candidates.push(full)
        candidates.push(last_type_name_segment(full))
      }
      match self.specialized_type_base.get(id) {
        Some(base) if base.length() > 0 => {
          candidates.push(base)
          candidates.push(last_type_name_segment(base))
        }
        _ => ()
      }
    }
    @ir.TTuple(items) => candidates.push("Tuple" + items.length().to_string())
    _ => ()
  }
  for key in candidates {
    match self.impl_methods.get(key + "::" + method_name) {
      Some(symbol) => match self.find_sig(symbol) {
        Some(sig) => {
          let (vals, tys) = self.lower_call_sig_arguments(
            b, env, sig, [], [], [], None, meta,
          )
          return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
        }
        None => ()
      }
      None => ()
    }
  }
  for key in candidates {
    match self.find_generic_method_key(key, method_name) {
      Some(generic_key) => {
        let mut type_args : Array[Ty] = []
        match self.generic_type_origin(receiver_ty) {
          Some((_, found)) => type_args = found
          None => match builtin_generic_type_args(receiver_ty) {
            Some(found) => type_args = found
            None => ()
          }
        }
        match self.specialize_generic_method(
          generic_key, method_name, type_args, receiver_ty, meta,
        ) {
          Some(sig) => {
            let (vals, tys) = self.lower_call_sig_arguments(
              b, env, sig, [], [], [], None, meta,
            )
            return Some(self.call_named(b, sig.name, vals, tys, meta, expected))
          }
          None => ()
        }
      }
      None => ()
    }
  }
  for key in candidates {
    let mut linked_key = ""
    if self.type_context_package.length() > 0 {
      let preferred = self.type_context_package + "::#impl:" + key + "::" +
        method_name
      if self.linked_signatures.get(preferred) is Some(_) {
        linked_key = preferred
      }
    }
    if linked_key.length() == 0 {
      let suffix = "::#impl:" + key + "::" + method_name
      for candidate in self.linked_signatures.keys() {
        if linked_key.length() == 0 && @pub.text_ends_with(candidate, suffix) {
          linked_key = candidate
        }
      }
    }
    match self.linked_signatures.get(linked_key) {
      Some(decl) if linked_key.length() > 0 => {
        let synthetic_call : @sem.CallExpr = {
          callee: { kind: @sem.ExprKind::Var(method_name), meta },
          args: [],
          arg_labels: [],
          arg_optionals: [],
          style: @sem.CallStyle::Direct,
          type_args: [],
          meta,
        }
        return Some(self.lower_linked_call(
          b, env, linked_key, decl, synthetic_call, meta,
        ))
      }
      _ => ()
    }
  }
  // 标量与文本的默认值即零值，直接生成，无需实现体。
  if method_name == "default" {
    let zero_like = match receiver_ty {
      @ir.TInt(_, _) | @ir.TFloat(_) | @ir.TBool | @ir.TChar |
      @ir.TText | @ir.TBytes | @ir.TUnit => true
      _ => false
    }
    if zero_like {
      return Some((
        lower_default_value(self, b, receiver_ty, meta), receiver_ty,
      ))
    }
  }
  None
}

///|
/// 判断名称是否为已登记特质；核心内建特质按固定名称识别。
fn LowerCtx::name_is_trait(self : LowerCtx, name : String) -> Bool {
  self.trait_names.get(name) is Some(_) ||
    name == "Debug" || name == "Show" ||
    name == "Eq" || name == "Compare" ||
    name == "Hash" || name == "Default"
}

fn LowerCtx::populate_trait_names(
  self : LowerCtx,
  semantic_output : @sem.SemanticOutput,
) -> Unit {
  for pkg_key in semantic_output.symbol_table.packages.keys() {
    match semantic_output.symbol_table.packages.get(pkg_key) {
      Some(scope) => {
        for key in scope.traits.keys() {
          match scope.traits.get(key) {
            Some(info) => {
              self.trait_names[info.id.name] = true
              self.trait_names[info.id.display_name] = true
            }
            None => ()
          }
        }
      }
      None => ()
    }
  }
}

fn semantic_type_is_trait_object(ty : @sem.Type) -> Bool {
  match ty {
    @sem.Type::TraitObject(_) | @sem.Type::TraitObjectInst(_, _) => true
    @sem.Type::Ref(inner) => semantic_type_is_trait_object(inner)
    _ => false
  }
}

fn semantic_type_trait_name(ty : @sem.Type) -> String? {
  match ty {
    @sem.Type::TraitObject(id) => Some(id.name)
    @sem.Type::TraitObjectInst(id, _) => Some(id.name)
    @sem.Type::Ref(inner) => semantic_type_trait_name(inner)
    _ => None
  }
}

fn LowerCtx::type_expr_is_trait_object(self : LowerCtx, te : @sem.TypeExpr) -> Bool {
  match te.kind {
    @sem.TypeKind::Named(name, _, _) =>
      self.trait_names.get(name) is Some(_) &&
      self.struct_ids.get(name) is None &&
      self.enum_ids.get(name) is None
    @sem.TypeKind::Ref(inner) => self.type_expr_is_trait_object(inner)
    _ => false
  }
}

fn LowerCtx::param_trait_name(self : LowerCtx, decl : @sem.FunctionDecl, index : Int) -> String? {
  match decl.params[index].type_expr {
    Some(te) => match te.kind {
      @sem.TypeKind::Named(name, _, _) =>
        if self.trait_names.get(name) is Some(_) {
          Some(name)
        } else {
          None
        }
      @sem.TypeKind::Ref(inner) => match inner.kind {
        @sem.TypeKind::Named(name, _, _) =>
          if self.trait_names.get(name) is Some(_) {
            Some(name)
          } else {
            None
          }
        _ => None
      }
      _ => None
    }
    None => match self.checked_function_types.get(checked_meta_key(decl.meta)) {
      Some(sig) =>
        if index < sig.params.length() {
          semantic_type_trait_name(sig.params[index])
        } else {
          None
        }
      None => None
    }
  }
}

fn LowerCtx::param_is_trait_object(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  index : Int,
) -> Bool {
  match decl.params[index].type_expr {
    Some(te) => self.type_expr_is_trait_object(te)
    None => match self.checked_function_types.get(checked_meta_key(decl.meta)) {
      Some(sig) =>
        if index < sig.params.length() {
          semantic_type_is_trait_object(sig.params[index])
        } else {
          false
        }
      None => false
    }
  }
}

fn LowerCtx::active_trait_concrete_type(
  self : LowerCtx,
  trait_name : String?,
) -> Ty? {
  if self.active_trait_instantiations.length() > 0 {
    let last = self.active_trait_instantiations[self.active_trait_instantiations.length() - 1]
    match trait_name {
      Some(name) =>
        for i in 0..<self.active_trait_instantiations.length() {
          let entry = self.active_trait_instantiations[self.active_trait_instantiations.length() - 1 - i]
          if entry.0 == name || entry.0 == "" {
            return Some(entry.1)
          }
        }
      None => return Some(last.1)
    }
  }
  None
}

fn LowerCtx::resolve_param_type(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
  index : Int,
) -> Ty {
  if self.param_is_trait_object(decl, index) {
    match self.active_trait_concrete_type(self.param_trait_name(decl, index)) {
      Some(concrete) => return concrete
      None => ()
    }
  }
  match decl.params[index].type_expr {
    Some(te) => self.resolve_type(te)
    None => match self.checked_function_types.get(checked_meta_key(decl.meta)) {
      Some(sig) =>
        if index < sig.params.length() {
          self.semantic_ty_to_ir(sig.params[index])
        } else {
          @ir.TRawPtr
        }
      None => @ir.TRawPtr
    }
  }
}

fn LowerCtx::function_has_trait_object_param(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
) -> Bool {
  for i in 0..<decl.params.length() {
    if self.param_is_trait_object(decl, i) {
      return true
    }
  }
  false
}

///|
/// 判断函数是否只含 Logger 特质对象参数：Logger 在中间表示中按
/// StringBuilder 记录器布局具体化，可直接生成源码符号供跨包链接。
fn LowerCtx::function_trait_params_all_logger(
  self : LowerCtx,
  decl : @sem.FunctionDecl,
) -> Bool {
  let mut found = false
  for i in 0..<decl.params.length() {
    if self.param_is_trait_object(decl, i) {
      found = true
      match self.param_trait_name(decl, i) {
        Some(name) => if name != "Logger" {
          return false
        }
        None => return false
      }
    }
  }
  found
}

fn LowerCtx::lower_trait_object_function_call(
  self : LowerCtx,
  b : FuncBuilder,
  env : Array[LowerVar],
  call : @sem.CallExpr,
  decl : @sem.FunctionDecl,
  meta : @sem.NodeMeta,
  expected : Ty?,
) -> (@ir.ValueId, Ty) {
  let arg_tys : Array[Ty] = []
  for i in 0..<decl.params.length() {
    let mut ty = self.resolve_param_type(decl, i)
    let is_trait_object = self.param_is_trait_object(decl, i)
    if is_trait_object && i < call.args.length() {
      match self.infer_expr_type(env, call.args[i]) {
        Some(concrete) => if !ty_equal(concrete, @ir.TRawPtr) { ty = concrete }
        None => ()
      }
    }
    arg_tys.push(ty)
  }
  let mut suffix = decl.name
  for ty in arg_tys { suffix = suffix + "|" + ty_name(ty) }
  let spec_name = match self.trait_specialized.get(suffix) {
    Some(found) => found
    None => {
      let created = self.fresh("__特质特化:")
      self.trait_specialized[suffix] = created
      let ret_ty = match decl.return_type {
        Some(te) => self.resolve_type(te)
        None => match self.checked_function_types.get(checked_meta_key(decl.meta)) {
          Some(sig) => self.semantic_ty_to_ir(sig.ret)
          None => @ir.TUnit
        }
      }
      let (fallible, errors) = self.decl_effect_info(decl)
      let ir_ret = if fallible { @ir.TErrorResult(ret_ty, errors) } else { ret_ty }
      let stub = {
        ..new_function(created, "sunlot_" + created, @ir.CInternal),
        ret_ty: ir_ret,
        error_types: errors,
      }
      for i in 0..<arg_tys.length() {
        let pname = if i < decl.params.length() {
          decl.params[i].name
        } else {
          "参数" + i.to_string()
        }
        stub.params.push({ name: pname, slot: i, ty: arg_tys[i] })
      }
      let index = self.module.add_function(stub)
      let sig : LowerSig = {
        name: created,
        index,
        params: arg_tys,
        ret: ret_ty,
        fallible,
        errors,
        is_external: false,
        external_index: -1,
        is_syscall: false,
        param_specs: self.lower_param_specs(decl.params),
      }
      self.funcs[created] = sig
      let specialized_decl = { ..decl, name: created }
      let saved_len = self.active_trait_instantiations.length()
      for i in 0..<decl.params.length() {
        if self.param_is_trait_object(decl, i) && i < arg_tys.length() {
          let trait_name = match self.param_trait_name(decl, i) {
            Some(name) => name
            None => ""
          }
          self.active_trait_instantiations.push((trait_name, arg_tys[i]))
        }
      }
      self.lower_function_impl(specialized_decl, sig)
      while self.active_trait_instantiations.length() > saved_len {
        ignore(self.active_trait_instantiations.pop())
      }
      created
    }
  }
  let sig = match self.find_sig(spec_name) {
    Some(found) => found
    None => {
      self.report(meta, "特质对象函数特化缺少签名：" + spec_name)
      let ty = match expected { Some(t) => t; None => @ir.TRawPtr }
      return (lower_default_value(self, b, ty, meta), ty)
    }
  }
  let (values, tys) = self.lower_call_sig_arguments(
    b, env, sig, call.args, call.arg_labels, call.arg_optionals,
        None, meta,
  )
  self.call_named(b, sig.name, values, tys, meta, expected)
}

///|
/// 判断链接签名形参是否接受给定的实参类型（逐位严格类型相等；实参类型未知处放行）。
fn LowerCtx::lower_linked_params_accept(
  self : LowerCtx,
  decl : @sem.LinkedFunctionSignature,
  arg_tys : Array[Ty?],
) -> Bool {
  for i in 0..<arg_tys.length() {
    if i >= decl.params.length() {
      return false
    }
    match arg_tys[i] {
      Some(actual) => {
        let expected = self.semantic_ty_to_ir(decl.params[i])
        if !lower_linked_param_accepts(expected, actual) {
          return false
        }
      }
      None => ()
    }
  }
  true
}

///|
/// 形参类型是否可能接受实参类型：数值、字符与原始指针/任意值按可转换放行，
/// 结构体/枚举等具名类型要求编号一致（如 `&Logger` 只接受记录器结构而非 `Buffer`）。
fn lower_linked_param_accepts(expected : Ty, actual : Ty) -> Bool {
  if ty_equal(expected, actual) || lower_ty_equal(expected, actual) {
    return true
  }
  match (expected, actual) {
    (@ir.TRawPtr, _) | (@ir.TAny, _) => true
    (@ir.TInt(_, _), @ir.TInt(_, _)) => true
    (@ir.TFloat(_), @ir.TFloat(_)) => true
    (@ir.TInt(_, _), @ir.TFloat(_)) | (@ir.TFloat(_), @ir.TInt(_, _)) => true
    (@ir.TInt(_, _), @ir.TChar) | (@ir.TChar, @ir.TInt(_, _)) => true
    (@ir.TChar, @ir.TChar) => true
    (@ir.TBool, @ir.TBool) => true
    _ => false
  }
}

///|
/// 链接签名键对应的形参是否接受给定实参类型（键不存在或形参不兼容时为否）。
fn LowerCtx::lower_linked_key_accepts(
  self : LowerCtx,
  key : String,
  arg_tys : Array[Ty?],
) -> Bool {
  match self.linked_signatures.get(key) {
    Some(decl) => self.lower_linked_params_accept(decl, arg_tys)
    None => false
  }
}

///|
/// 本地签名形参是否接受给定实参类型（复用链接候选的同一形参兼容判定）。
fn LowerCtx::lower_sig_accepts(
  self : LowerCtx,
  sig : LowerSig,
  arg_tys : Array[Ty?],
) -> Bool {
  let _ = self
  for i in 0..<arg_tys.length() {
    match arg_tys[i] {
      Some(actual) =>
        if i >= sig.params.length() ||
          !lower_linked_param_accepts(sig.params[i], actual) {
          return false
        }
      None => ()
    }
  }
  true
}
