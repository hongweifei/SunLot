// SunLot 语义层 · 职责：方法调用分派、成员访问与字段可见性检查。

///|
/// 检查特质默认方法在具体类型上的调用。
///|
/// 判断接收者类型实现的特质是否声明了指定方法名。
fn Checker::implemented_trait_declares_method(
  self : Checker,
  receiver_ty : Type,
  method_name : String,
) -> Bool {
  let receiver_key = type_identity_key(receiver_ty)
  for trait_key in self.traits.keys() {
    let info = match self.traits.get(trait_key) {
      Some(found) => found
      None => continue
    }
    let impl_key = info.id.key() + "::" + receiver_key
    if self.trait_impls.get(impl_key) is None {
      continue
    }
    for method in info.methods {
      if method.name == method_name {
        return true
      }
    }
  }
  false
}

///|
/// 检查特质缺省方法调用。
fn Checker::check_trait_default_method_call(
  self : Checker,
  receiver : @ast.Expr,
  receiver_info : ExprInfo,
  method_name : String,
  args : Array[@ast.Expr],
  labels : Array[String?],
  meta : @ast.NodeMeta,
) -> ExprInfo? raise SemanticError {
  let receiver_ty = self.subst.apply(receiver_info.ty)
  let receiver_key = type_identity_key(receiver_ty)
  for trait_key in self.traits.keys() {
    let info = match self.traits.get(trait_key) {
      Some(found) => found
      None => continue
    }
    let impl_key = info.id.key() + "::" + receiver_key
    if self.trait_impls.get(impl_key) is None {
      continue
    }
    let mut found : TraitMethodInfo? = None
    for method in info.methods {
      if method.name == method_name {
        found = Some(method)
      }
    }
    let method = match found {
      Some(found) => found
      None => continue
    }
    let all_args : Array[@ast.Expr] = [receiver]
    for arg in args {
      all_args.push(arg)
    }
    let all_labels : Array[String?] = [None]
    for label in labels {
      all_labels.push(label)
    }
    let param_types : Array[Type] = []
    for param_ty in method.func_type.params {
      param_types.push(substitute_self_type(param_ty, receiver_ty))
    }
    let instantiated = FuncType::{
      params: param_types,
      ret: substitute_self_type(method.func_type.ret, receiver_ty),
      errors: method.func_type.errors,
    }
    let result = self.check_function_call(
      instantiated, all_args, all_labels, None, [], meta,
    )
    let trait_method_key = info.id.key() + "::" + method_name
    self.record_call_resolution({
      callee_symbol_key: trait_method_key,
      callee_display_name: info.id.display_name + "·" + method_name,
      is_builtin: false,
      type_arguments: [],
      trait_dispatch: true,
      trait_id: Some(info.id),
      trait_method_name: Some(method_name),
      impl_target: None,
    })
    let combined_effects = merge_effects(receiver_info.effects, result.effects)
    return Some({ ty: result.ty, effects: combined_effects })
  }
  None
}

///|
/// 数值标量的位宽；非数值标量返回空。
fn scalar_numeric_bits(ty : Type) -> Int? {
  match ty {
    Byte => Some(8)
    Int(int_type) => Some(match int_type.width {
      Bits8 => 8
      Bits16 => 16
      Bits32 => 32
      Bits64 => 64
    })
    Float(Single) => Some(32)
    Float(Double) => Some(64)
    _ => None
  }
}

///|
/// 常规转换方法在各接收者类别上的可用性：整数接收者转为各整数宽度与双精度，
/// 浮点接收者转为各整数宽度与单/双精度；布尔只支持标准整型转换。
fn scalar_conversion_target(
  receiver_ty : Type,
  name : String,
) -> Type? {
  let kind : String = match receiver_ty {
    Bool => "bool"
    Byte | Int(_) => "int"
    Float(_) => "float"
    _ => ""
  }
  if kind.length() == 0 {
    return None
  }
  let target : Type? = match name {
    "to_byte" => Some(Byte)
    "to_int" => Some(signed_int(Bits32))
    "to_int64" => Some(signed_int(Bits64))
    "to_uint" => Some(unsigned_int(Bits32))
    "to_uint16" => Some(unsigned_int(Bits16))
    "to_uint64" => Some(unsigned_int(Bits64))
    "to_double" => Some(Type::Float(Double))
    "to_float" => Some(Type::Float(Single))
    _ => None
  }
  match kind {
    "int" => if name == "to_float" || name == "to_int16" {
      None
    } else {
      target
    }
    "float" => match name {
      "to_int" | "to_int64" | "to_uint" | "to_uint64" | "to_double" |
      "to_float" => target
      _ => None
    }
    "bool" => match name {
      "to_int" => target
      _ => None
    }
    _ => None
  }
}

///|
/// 按位重解释方法的目标类型：要求源与目标位宽一致，
/// 浮点目标只接受同为 32/64 位的整数源，且同族浮点之间不重解释。
fn scalar_reinterpret_method_target(
  receiver_ty : Type,
  name : String,
) -> Type? {
  let source_bits = match scalar_numeric_bits(receiver_ty) {
    Some(found) => found
    None => return None
  }
  let source_is_float = match receiver_ty {
    Float(_) => true
    _ => false
  }
  let target_spec : (Int, Bool, Type)? = match name {
    "reinterpret_as_int" => Some((32, false, signed_int(Bits32)))
    "reinterpret_as_uint" => Some((32, false, unsigned_int(Bits32)))
    "reinterpret_as_int64" => Some((64, false, signed_int(Bits64)))
    "reinterpret_as_uint64" => Some((64, false, unsigned_int(Bits64)))
    "reinterpret_as_uint16" => Some((16, false, unsigned_int(Bits16)))
    "reinterpret_as_int16" => Some((16, false, signed_int(Bits16)))
    "reinterpret_as_uint8" => Some((8, false, Byte))
    "reinterpret_as_int8" => Some((8, false, signed_int(Bits8)))
    "reinterpret_as_double" => Some((64, true, Type::Float(Double)))
    "reinterpret_as_float" => Some((32, true, Type::Float(Single)))
    _ => None
  }
  let (target_bits, target_is_float, target_ty) = match target_spec {
    Some(found) => found
    None => return None
  }
  if source_bits != target_bits || (source_is_float && target_is_float) {
    return None
  }
  Some(target_ty)
}

///|
/// 标量方法的通用调用布局：显式参数类型、参数规格与返回类型。
struct ScalarMethodSig {
  params : Array[Type]
  specs : Array[ParamSpec]
  ret : Type
}

///|
/// 构造位置参数规格。
fn scalar_positional_spec() -> ParamSpec {
  {
    label: None,
    kind: @ast.ParamKind::Positional,
    default_value: None,
  }
}

///|
/// 构造全位置参数的标量方法签名。
fn scalar_positional_sig(params : Array[Type], ret : Type) -> ScalarMethodSig {
  let specs : Array[ParamSpec] = []
  for _ in 0..<params.length() {
    specs.push(scalar_positional_spec())
  }
  { params, specs, ret }
}

///|
/// 构造无显式参数的标量方法签名。
fn scalar_unary_sig(ret : Type) -> ScalarMethodSig {
  let params : Array[Type] = []
  scalar_positional_sig(params, ret)
}

///|
/// 构造带必需标签参数的标量方法签名。
fn scalar_labelled_sig(
  params : Array[Type],
  labels : Array[String],
  ret : Type,
) -> ScalarMethodSig {
  let specs : Array[ParamSpec] = []
  for label in labels {
    specs.push({
      label: Some(label),
      kind: @ast.ParamKind::Labelled,
      default_value: None,
    })
  }
  { params, specs, ret }
}

///|
/// 数值标量方法（含接收者方法）的通用签名：实参类型列表与返回类型。
fn scalar_numeric_method_types(
  receiver_ty : Type,
  method_name : String,
) -> ScalarMethodSig? {
  match scalar_conversion_target(receiver_ty, method_name) {
    Some(target) => return Some(scalar_unary_sig(target))
    None => ()
  }
  match scalar_reinterpret_method_target(receiver_ty, method_name) {
    Some(target) => return Some(scalar_unary_sig(target))
    None => ()
  }
  match method_name {
    "lnot" => match receiver_ty {
      Int(_) | Byte => Some(scalar_unary_sig(receiver_ty))
      _ => None
    }
    "clz" | "ctz" | "popcnt" => match receiver_ty {
      Int(_) | Byte => Some(scalar_unary_sig(signed_int(Bits32)))
      _ => None
    }
    "abs" => match receiver_ty {
      Float(_) => Some(scalar_unary_sig(receiver_ty))
      Int(int_type) => if int_type.signedness is Signed &&
        int_type.width != Bits8 {
        Some(scalar_unary_sig(receiver_ty))
      } else {
        None
      }
      _ => None
    }
    "neg" => match receiver_ty {
      Float(_) => Some(scalar_unary_sig(receiver_ty))
      _ => None
    }
    "floor" | "ceil" | "trunc" | "sqrt" | "round" | "signum" => match receiver_ty {
      Float(_) => Some(scalar_unary_sig(receiver_ty))
      _ => None
    }
    "is_nan" | "is_inf" | "is_finite" | "is_pos_inf" | "is_neg_inf" => match receiver_ty {
      Float(_) => Some(scalar_unary_sig(Bool))
      _ => None
    }
    "pow" => match receiver_ty {
      Float(_) => Some(scalar_positional_sig([receiver_ty], receiver_ty))
      _ => None
    }
    "max" | "min" => match receiver_ty {
      Float(_) | Int(_) | Byte =>
        Some(scalar_positional_sig([receiver_ty], receiver_ty))
      _ => None
    }
    "mul_hi" => match receiver_ty {
      Int(int_type) => if int_type.signedness is Unsigned &&
        int_type.width is Bits64 {
        Some(scalar_positional_sig([receiver_ty], receiver_ty))
      } else {
        None
      }
      _ => None
    }
    "mod" | "add" | "sub" | "mul" | "div" => match receiver_ty {
      Float(_) => Some(scalar_positional_sig([receiver_ty], receiver_ty))
      _ => None
    }
    "clamp" => match receiver_ty {
      Float(_) => {
        let params : Array[Type] = [receiver_ty, receiver_ty]
        let labels : Array[String] = ["min", "max"]
        Some(scalar_labelled_sig(params, labels, receiver_ty))
      }
      _ => None
    }
    "lerp" => match receiver_ty {
      Float(_) => {
        let params : Array[Type] = [receiver_ty, receiver_ty]
        let labels : Array[String] = ["target", "t"]
        Some(scalar_labelled_sig(params, labels, receiver_ty))
      }
      _ => None
    }
    "is_close" => match receiver_ty {
      Float(_) => {
        let params : Array[Type] = [receiver_ty, receiver_ty, receiver_ty]
        let specs : Array[ParamSpec] = [
          {
            label: None,
            kind: @ast.ParamKind::Positional,
            default_value: None,
          },
          {
            label: Some("relative_tolerance"),
            kind: @ast.ParamKind::Default,
            default_value: None,
          },
          {
            label: Some("absolute_tolerance"),
            kind: @ast.ParamKind::Default,
            default_value: None,
          }
        ]
        Some({ params, specs, ret: Bool })
      }
      _ => None
    }
    "total_compare" => match receiver_ty {
      Float(_) => Some(scalar_positional_sig([receiver_ty], signed_int(Bits32)))
      _ => None
    }
    "to_be_bytes" | "to_le_bytes" => match receiver_ty {
      Float(Single) => Some(scalar_unary_sig(Bytes))
      _ => None
    }
    _ => None
  }
}

///|
/// 检查方法调用：先查实现方法表，再查内建类型的方法与特质对象方法。
fn Checker::check_method_call(
  self : Checker,
  receiver : @ast.Expr,
  method_name : String,
  args : Array[@ast.Expr],
  labels : Array[String?],
  meta : @ast.NodeMeta,
  expected : Type?,
) -> ExprInfo raise SemanticError {
  let receiver_info = self.check_expr(receiver, None)
  // &Trait 接收者按特质对象方法派发（引用不改变方法集合）。
  let receiver_ty = match self.subst.apply(receiver_info.ty) {
    Ref(inner) => match self.subst.apply(inner) {
      TraitObject(_) | TraitObjectInst(_, _) as found => found
      _ => self.subst.apply(receiver_info.ty)
    }
    found => found
  }
  // 字段持有函数值（如 `Iter` 的 `f`）时，`对象.字段(实参)` 按字段读取后调用；
  // 用已解析的对象类型判定，不再重查对象表达式。
  match self.layout_field_read_named(
    receiver_ty, method_name, receiver_info.effects,
  ) {
    Some(found) => match self.subst.apply(found.ty) {
      Func(func_type) => return self.check_function_call(
        func_type, args, labels, None, [], meta,
      )
      _ => ()
    }
    None => ()
  }
  let receiver_key = type_identity_key(receiver_ty)
  match self.impl_methods.get(receiver_key + "::" + method_name) {
    Some(impl_info) => {
      let all_args : Array[@ast.Expr] = [receiver]
      for arg in args {
        all_args.push(arg)
      }
      let all_labels : Array[String?] = [None]
      for label in labels {
        all_labels.push(label)
      }
      let mut func_type = impl_info.func_type
      let call_type_arguments = impl_info.trait_arguments.copy()
      // 加入接收者实参后再按期望统一返回类型：接收者通常已确定接收者级类型参，
      // 上下文可进一步补足纯返回位置的类型参。
      match expected {
        Some(expected_ty) => ignore(
          self.subst.unify(self.subst.apply(func_type.ret), expected_ty),
        )
        None => ()
      }
      if impl_info.type_params.length() > 0 {
        let type_args : Array[Type] = match self.pending_type_args {
          Some(explicit) => {
            self.pending_type_args = None
            if explicit.length() != impl_info.type_params.length() {
              raise SemanticError(
                meta_diagnostic(
                  meta, SE_ARGUMENT_COUNT,
                  "泛型方法“" + method_name + "”需要 " +
                  impl_info.type_params.length().to_string() +
                  " 个类型实参，实际为 " + explicit.length().to_string() + " 个",
                ),
              )
            }
            explicit
          }
          None => self.fresh_type_args(impl_info.type_params.length())
        }
        let mapping = build_type_mapping(impl_info.type_params, type_args)
        let mapped_params : Array[Type] = []
        for param_ty in func_type.params {
          mapped_params.push(self.instantiate_generic_type(param_ty, mapping))
        }
        func_type = FuncType::{
          params: mapped_params,
          ret: self.instantiate_generic_type(func_type.ret, mapping),
          errors: instantiate_type_array(self, func_type.errors, mapping),
        }
        for ty in type_args {
          call_type_arguments.push(self.subst.apply(ty))
        }
      }
      // 接收者已经求值过，先用它的实际类型统一方法首个形参（接收者形参），
      // 避免后续重查接收者表达式时用摘要里的泛型参数名把接收者级类型参定死。
      if func_type.params.length() > 0 {
        ignore(
          self.subst.unify(
            self.subst.apply(func_type.params[0]), receiver_info.ty,
          ),
        )
      }
      let result = self.check_function_call(
        func_type, all_args, all_labels, Some(impl_info.param_specs), [], meta,
      )
      let final_type_arguments : Array[Type] = []
      for argument in call_type_arguments {
        final_type_arguments.push(self.subst.apply(argument))
      }
      self.record_call_resolution({
        callee_symbol_key: impl_info.symbol_key,
        callee_display_name: method_name,
        is_builtin: false,
        type_arguments: final_type_arguments,
        trait_dispatch: impl_info.trait_id is Some(_),
        trait_id: impl_info.trait_id,
        trait_method_name: Some(method_name),
        impl_target: Some(impl_info.symbol_key),
      })
      self.record_field_resolution({
        owner_type_id: named_type_id_of_type(receiver_ty),
        owner_kind: FieldOwnerMethod,
        field_name: method_name,
        field_type: Some(self.subst.apply(impl_info.func_type.ret)),
        mutable: false,
        method_target: Some(impl_info.symbol_key),
      })
      return result
    }
    None => ()
  }
  match receiver_ty {
    Struct(id) | StructInst(id, _) => {
      let info = match self.structs.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：记录信息缺失")
      }
      let type_args : Array[Type] = match receiver_ty {
        StructInst(_, actual) => actual
        _ => []
      }
      let fields = self.instantiate_struct_fields(info, type_args)
      match find_field_info(fields, method_name) {
        Some(field) => {
          self.check_field_access_visibility(info, field, meta)
          let field_ty = self.subst.apply(field.ty)
          match field_ty {
            Func(func_type) => {
              let result = self.check_function_call(
                func_type, args, labels, None, [], meta,
              )
              self.record_call_resolution({
                callee_symbol_key: "",
                callee_display_name: id.display_name + "·" + method_name,
                is_builtin: false,
                type_arguments: [],
                trait_dispatch: false,
                trait_id: None,
                trait_method_name: Some(method_name),
                impl_target: None,
              })
              self.record_field_resolution({
                owner_type_id: Some(id),
                owner_kind: FieldOwnerRecord,
                field_name: method_name,
                field_type: Some(field_ty),
                mutable: field.mutable,
                method_target: None,
              })
              let effects = merge_effects(receiver_info.effects, result.effects)
              return { ty: result.ty, effects: effects }
            }
            _ => ()
          }
        }
        None => ()
      }
    }
    _ => ()
  }
  match receiver_ty {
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
      for trait_id in constraints {
        match self.traits.get(trait_id.key()) {
          Some(trait_info) => {
            let mut found : TraitMethodInfo? = None
            for method in trait_info.methods {
              if method.name == method_name {
                found = Some(method)
              }
            }
            match found {
              Some(method) => {
                let all_args : Array[@ast.Expr] = [receiver]
                for arg in args {
                  all_args.push(arg)
                }
                let all_labels : Array[String?] = [None]
                for label in labels {
                  all_labels.push(label)
                }
                let param_types : Array[Type] = []
                for param_ty in method.func_type.params {
                  param_types.push(substitute_self_type(param_ty, receiver_ty))
                }
                let instantiated = FuncType::{
                  params: param_types,
                  ret: substitute_self_type(method.func_type.ret, receiver_ty),
                  errors: method.func_type.errors,
                }
                let result = self.check_function_call(
                  instantiated, all_args, all_labels, None, [], meta,
                )
                let trait_method_key = trait_id.key() + "::" + method_name
                self.record_call_resolution({
                  callee_symbol_key: trait_method_key,
                  callee_display_name: trait_id.display_name + "·" +
                  method_name,
                  is_builtin: false,
                  type_arguments: [],
                  trait_dispatch: true,
                  trait_id: Some(trait_id),
                  trait_method_name: Some(method_name),
                  impl_target: None,
                })
                self.record_field_resolution({
                  owner_type_id: Some(trait_id),
                  owner_kind: FieldOwnerMethod,
                  field_name: method_name,
                  field_type: Some(self.subst.apply(instantiated.ret)),
                  mutable: false,
                  method_target: Some(trait_method_key),
                })
                return result
              }
              None => ()
            }
          }
          None => ()
        }
      }
    }
    _ => ()
  }
  let scalar_method : (String, ScalarMethodSig)? = match receiver_ty {
    Text | StringView | Bytes | BytesView | Char | Bool | Byte |
    Int(_) | Float(_) =>
      match method_name {
        "to_string" => Some(("to_string", scalar_unary_sig(Text)))
        "hash" => Some(("hash", scalar_unary_sig(signed_int(Bits32))))
        "equal" => Some(
          ("equal", scalar_positional_sig([receiver_ty], Bool)),
        )
        "compare" => Some(
          ("compare", scalar_positional_sig([receiver_ty], signed_int(Bits32))),
        )
        "unsafe_to_char" => match receiver_ty {
          Int(_) | Byte => Some(("unsafe_to_char", scalar_unary_sig(Char)))
          _ => None
        }
        "to_char" => match receiver_ty {
          Byte => Some(("to_char", scalar_unary_sig(Char)))
          _ => None
        }
        "unsafe_get" => match receiver_ty {
          BytesView =>
            Some(
              (
                "unsafe_get",
                scalar_positional_sig([signed_int(Bits32)], Byte),
              ),
            )
          StringView =>
            Some(
              (
                "unsafe_get",
                scalar_positional_sig(
                  [signed_int(Bits32)], unsigned_int(Bits16),
                ),
              ),
            )
          _ => None
        }
        _ => match scalar_numeric_method_types(receiver_ty, method_name) {
          Some(sig) => Some((method_name, sig))
          None => None
        }
      }
    _ => None
  }
  match scalar_method {
    Some((name, sig)) => {
      let mut effects = receiver_info.effects
      if sig.params.length() == 0 && args.length() != 0 {
        raise SemanticError(
          meta_diagnostic(
            meta, SE_ARGUMENT_COUNT,
            "标量方法“" + name + "”不接受实参",
          ),
        )
      }
      let call_type : FuncType = {
        params: sig.params,
        ret: sig.ret,
        errors: [],
      }
      let call_info = self.check_function_call(
        call_type, args, labels, Some(sig.specs), [], meta,
      )
      effects = merge_effects(effects, call_info.effects)
      self.record_call_resolution({
        callee_symbol_key: name,
        callee_display_name: name,
        is_builtin: true,
        type_arguments: [],
        trait_dispatch: false,
        trait_id: None,
        trait_method_name: Some(name),
        impl_target: None,
      })
      return { ty: call_info.ty, effects }
    }
    None => ()
  }
  match receiver_ty {
    TraitObject(id) | TraitObjectInst(id, _) => match self.traits.get(id.key()) {
      Some(trait_info) => {
        let mut found : TraitMethodInfo? = None
        for method in trait_info.methods {
          if method.name == method_name {
            found = Some(method)
          }
        }
        match found {
          Some(method) => {
            let all_args : Array[@ast.Expr] = [receiver]
            for arg in args {
              all_args.push(arg)
            }
            let type_args : Array[Type] = match receiver_ty {
              TraitObjectInst(_, actual_args) => actual_args
              _ => []
            }
            let mapping = build_type_mapping(trait_info.type_params, type_args)
            let param_types : Array[Type] = []
            for param_ty in method.func_type.params {
              param_types.push(
                self.instantiate_generic_type(param_ty, mapping),
              )
            }
            let instantiated = FuncType::{
              params: param_types,
              ret: self.instantiate_generic_type(method.func_type.ret, mapping),
              errors: instantiate_type_array(self, method.func_type.errors, mapping),
            }
            let all_labels : Array[String?] = [None]
            for label in labels {
              all_labels.push(label)
            }
            let result = self.check_function_call(
              instantiated, all_args, all_labels, None, [], meta,
            )
            let trait_method_key = id.key() + "::" + method_name
            self.record_call_resolution({
              callee_symbol_key: trait_method_key,
              callee_display_name: id.display_name + "·" + method_name,
              is_builtin: false,
              type_arguments: type_args,
              trait_dispatch: true,
              trait_id: Some(id),
              trait_method_name: Some(method_name),
              impl_target: None,
            })
            self.record_field_resolution({
              owner_type_id: Some(id),
              owner_kind: FieldOwnerMethod,
              field_name: method_name,
              field_type: Some(self.subst.apply(instantiated.ret)),
              mutable: false,
              method_target: Some(trait_method_key),
            })
            return result
          }
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_MEMBER_ERROR,
              "特质“" + id.display_name + "”没有方法“" + method_name + "”",
            ),
          )
        }
      }
      None => abort("内部错误：特质信息缺失（" + id.key() + "）")
    }
    _ => ()
  }
  if method_name == "unsafe_reinterpret_as_bytes" && args.length() == 0 {
    match receiver_ty {
      FixedArray(Byte) => {
        self.record_call_resolution({
          callee_symbol_key: "UninitializedArray::unsafe_reinterpret_as_bytes",
          callee_display_name: "unsafe_reinterpret_as_bytes",
          is_builtin: true,
          type_arguments: [],
          trait_dispatch: false,
          trait_id: None,
          trait_method_name: Some("unsafe_reinterpret_as_bytes"),
          impl_target: None,
        })
        return { ty: Bytes, effects: receiver_info.effects }
      }
      _ => ()
    }
  }
  let category : String? = match receiver_ty {
    Array(_) => Some("表")
    FixedArray(_) => Some("定长表")
    ArrayView(_) => Some("表视图")
    ArrayViewMut(_) => Some("可变表视图")
    Text => Some("文本")
    StringView => Some("文本视图")
    Bytes => Some("字节串")
    BytesView => Some("字节视图")
    Int(_) | Byte => Some("整数")
    Float(_) => Some("数值")
    _ => None
  }
  match category {
    Some(name) => match resolve_builtin_method(name, method_name) {
      Some(func_kind) => {
        let all_args : Array[@ast.Expr] = [receiver]
        for arg in args {
          all_args.push(arg)
        }
        let result = self.check_builtin_call(
          func_kind, builtin_function_rule_name(func_kind), all_args, meta,
          expected,
        )
        self.record_field_resolution({
          owner_type_id: None,
          owner_kind: FieldOwnerMethod,
          field_name: method_name,
          field_type: Some(result.ty),
          mutable: false,
          method_target: Some(builtin_function_rule_name(func_kind)),
        })
        result
      }
      // 内建容器没有该名字的编译器内建方法时，还可能是核心库为它实现的
      // 特质方法（如 `Array` 的 `Show::to_string`、`Hash::hash`），按特质默认
      // 方法分派；都不成立才报未支持。
      None => match self.check_trait_default_method_call(
        receiver, receiver_info, method_name, args, labels, meta,
      ) {
        Some(result) => return result
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNSUPPORTED,
            "当前版本尚未支持方法调用“" + type_text(receiver_ty) + "·" +
            method_name + "”（trait 方法尚未支持）",
          ),
        )
      }
    }
    None => match receiver_ty {
      TraitObject(_) => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNSUPPORTED,
          "当前版本尚未支持 trait 方法调用“" + method_name + "”",
        ),
      )
      _ => match self.check_trait_default_method_call(
        receiver, receiver_info, method_name, args, labels, meta,
      ) {
        Some(result) => return result
        None => raise SemanticError(
          if self.implemented_trait_declares_method(receiver_ty, method_name) {
            meta_diagnostic(
              meta, SE_UNSUPPORTED,
              "当前版本尚未支持方法调用“" + type_text(receiver_ty) + "·" +
              method_name + "”（trait 方法尚未支持）",
            )
          } else {
            meta_diagnostic(
              meta, SE_MEMBER_ERROR,
              "类型“" + type_text(receiver_ty) + "”没有方法“" + method_name + "”",
            )
          },
        )
      }
    }
  }
}

///|
/// 检查成员访问表达式：包限定成员、枚举案例值、引用字段或记录字段。
fn Checker::check_member(
  self : Checker,
  member_expr : @ast.MemberExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  // `包::类型::构造子`：对象是包限定的类型名时按构造子解析，
  // 否则 `@pkg.Enum::Variant` 会先把类型名当值解析而报错。
  match member_expr.object.kind {
    @ast.ExprKind::Member(inner) => match inner.object.kind {
      @ast.ExprKind::PackageRef(surface_alias) => {
        let target = match self.table.resolve_package_alias(
          self.current_pkg, surface_alias,
        ) {
          Some(found) => found
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_UNDEFINED_NAME,
              "未定义的包别名：“" + surface_alias + "”",
            ),
          )
        }
        let actual = self.table.resolve_member_target(
          self.current_pkg, surface_alias, inner.member_name,
        )
        match self.table.resolve_in_package(target, actual, self.current_pkg) {
          Found(type_symbol) => match type_symbol.kind {
            EnumType | ErrorType => match self.table.resolve_constructor(
              self.current_pkg,
              member_expr.member_name,
              Some(surface_alias + "::" + inner.member_name),
            ) {
              Found(ctor) => self.constructor_value_type(ctor, meta)
              Invisible(ctor) => raise SemanticError(
                meta_diagnostic(
                  meta, SE_MEMBER_ERROR,
                  "构造子“" + ctor.display_name + "”在当前包不可见",
                ),
              )
              NotFound | QualifierNotFound => raise SemanticError(
                meta_diagnostic(
                  meta, SE_UNDEFINED_NAME,
                  "类型“" + type_symbol.display_name + "”没有构造子“" +
                  member_expr.member_name + "”",
                ),
              )
            }
            _ => self.check_value_symbol(type_symbol, meta)
          }
          Invisible(type_symbol) | NotAType(type_symbol) =>
            self.check_value_symbol(type_symbol, meta)
          NotFound => raise SemanticError(
            meta_diagnostic(
              meta, SE_UNDEFINED_NAME,
              "包“" + surface_alias + "”中未定义成员“" + inner.member_name + "”",
            ),
          )
        }
      }
      _ => self.check_member_plain(member_expr, meta)
    }
    _ => self.check_member_plain(member_expr, meta)
  }
}

///|
/// 成员访问的常规解析：包限定成员、枚举案例值、引用字段或记录字段。
fn Checker::check_member_plain(
  self : Checker,
  member_expr : @ast.MemberExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  match member_expr.object.kind {
    @ast.ExprKind::PackageRef(surface_alias) => {
      let target = match self.table.resolve_package_alias(self.current_pkg, surface_alias) {
        Some(found) => found
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "未定义的包别名：“" + surface_alias + "”",
          ),
        )
      }
      let actual = self.table.resolve_member_target(
        self.current_pkg, surface_alias, member_expr.member_name,
      )
      match self.table.resolve_in_package(target, actual, self.current_pkg) {
        Found(symbol) => self.check_value_symbol(symbol, meta)
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            meta, SE_MEMBER_ERROR,
            "包“" + surface_alias + "”中的成员“" + member_expr.member_name + "”对当前包不可见",
          ),
        )
        NotAType(symbol) => self.check_value_symbol(symbol, meta)
        NotFound => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "包“" + surface_alias + "”中未定义成员“" + member_expr.member_name + "”",
          ),
        )
      }
    }
    @ast.ExprKind::Var(qualifier) => if !self.name_is_value(qualifier) {
      match self.table.resolve_type(self.current_pkg, qualifier, None) {
        Found(type_symbol) => match type_symbol.kind {
          EnumType | ErrorType => match self.table.resolve_constructor(
            self.current_pkg, member_expr.member_name, Some(qualifier),
          ) {
            Found(ctor) => self.constructor_value_type(ctor, meta)
            Invisible(ctor) => raise SemanticError(
              meta_diagnostic(
                meta, SE_MEMBER_ERROR,
                "构造子“" + ctor.display_name + "”在当前包不可见",
              ),
            )
            NotFound | QualifierNotFound => raise SemanticError(
              meta_diagnostic(
                meta, SE_UNDEFINED_NAME,
                "类型“" + type_symbol.display_name + "”没有构造子“" +
                member_expr.member_name + "”",
              ),
            )
          }
          _ => self.check_field_access(member_expr, meta)
        }
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            meta, SE_MEMBER_ERROR,
            "类型“" + symbol.display_name + "”在当前包不可见",
          ),
        )
        _ => self.check_field_access(member_expr, meta)
      }
    } else {
      self.check_field_access(member_expr, meta)
    }
    _ => self.check_field_access(member_expr, meta)
  }
}

///|
/// 检查字段访问可见性。
fn Checker::check_field_access_visibility(
  self : Checker,
  info : StructInfo,
  field : FieldInfo,
  meta : @ast.NodeMeta,
) -> Unit raise SemanticError {
  if info.id.pkg != self.current_pkg {
    match field.visibility {
      @ast.Visibility::Private => raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "字段“" + field.name + "”在当前包不可见",
        ),
      )
      _ => ()
    }
  }
}

///|
/// 检查记录字段读取与引用 val 字段读取。
fn Checker::check_field_access(
  self : Checker,
  member_expr : @ast.MemberExpr,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let object_info = self.check_expr(member_expr.object, None)
  let object_ty = self.strip_refined(object_info.ty)
  // `Hasher`、`Iter` 一类内建映射类型的字段布局取自本包源码结构体声明，
  // 名称解析仍走内建规则，因此先按布局解析字段读取。
  match self.layout_field_read(object_ty, member_expr, object_info.effects) {
    Some(found) => return found
    None => ()
  }
  match object_ty {
    Type::Any => {
      self.record_field_resolution({
        owner_type_id: None,
        owner_kind: FieldOwnerBuiltin,
        field_name: member_expr.member_name,
        field_type: Some(Type::Any),
        mutable: true,
        method_target: None,
      })
      return { ty: Type::Any, effects: object_info.effects }
    }
    ErrorType => match member_expr.member_name {
      "代码" | "说明" => {
        self.record_field_resolution({
          owner_type_id: None,
          owner_kind: FieldOwnerError,
          field_name: member_expr.member_name,
          field_type: Some(Text),
          mutable: false,
          method_target: None,
        })
        { ty: Text, effects: object_info.effects }
      }
      _ => raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "错误值只有字段“代码”与“说明”，不存在字段“" +
          member_expr.member_name + "”",
        ),
      )
    }
    NamedError(id) | NamedErrorInst(id, _) => match member_expr.member_name {
      "代码" | "说明" => {
        self.record_field_resolution({
          owner_type_id: Some(id),
          owner_kind: FieldOwnerError,
          field_name: member_expr.member_name,
          field_type: Some(Text),
          mutable: false,
          method_target: None,
        })
        { ty: Text, effects: object_info.effects }
      }
      _ => {
        let info = match self.enums.get(id.key()) {
          Some(found) => found
          None => abort("内部错误：错误类型信息缺失")
        }
        let type_args : Array[Type] = match object_ty {
          NamedErrorInst(_, args) => args
          _ => []
        }
        let payload_fields = self.instantiate_variant_payload_field(info, type_args)
        match find_field_info(payload_fields, member_expr.member_name) {
          Some(field) => {
            let field_ty = self.subst.apply(field.ty)
            self.record_field_resolution({
              owner_type_id: Some(id),
              owner_kind: FieldOwnerError,
              field_name: field.name,
              field_type: Some(field_ty),
              mutable: field.mutable,
              method_target: None,
            })
            { ty: field_ty, effects: object_info.effects }
          }
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_MEMBER_ERROR,
              "错误类型“" + id.display_name + "”不存在字段“" +
              member_expr.member_name + "”",
            ),
          )
        }
      }
    }
    Enum(id) | EnumInst(id, _) => match member_expr.member_name {
      "枚举名" => {
        self.record_field_resolution({
          owner_type_id: Some(id),
          owner_kind: FieldOwnerEnum,
          field_name: member_expr.member_name,
          field_type: Some(Text),
          mutable: false,
          method_target: None,
        })
        { ty: Text, effects: object_info.effects }
      }
      "枚举序" => {
        self.record_field_resolution({
          owner_type_id: Some(id),
          owner_kind: FieldOwnerEnum,
          field_name: member_expr.member_name,
          field_type: Some(signed_int(Bits32)),
          mutable: false,
          method_target: None,
        })
        { ty: signed_int(Bits32), effects: object_info.effects }
      }
      _ => {
        // `Hasher` 一类内建映射类型的字段布局取自本包源码结构体声明。
        match self.layout_field_read(object_ty, member_expr, object_info.effects) {
          Some(found) => return found
          None => ()
        }
        let info = match self.enums.get(id.key()) {
          Some(found) => found
          None => abort("内部错误：枚举信息缺失")
        }
        let type_args : Array[Type] = match object_ty {
          EnumInst(_, args) => args
          _ => []
        }
        let payload_fields = self.instantiate_variant_payload_field(info, type_args)
        match find_field_info(payload_fields, member_expr.member_name) {
          Some(field) => {
            let field_ty = self.subst.apply(field.ty)
            self.record_field_resolution({
              owner_type_id: Some(id),
              owner_kind: FieldOwnerEnum,
              field_name: field.name,
              field_type: Some(field_ty),
              mutable: field.mutable,
              method_target: None,
            })
            { ty: field_ty, effects: object_info.effects }
          }
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_MEMBER_ERROR,
              "枚举“" + id.display_name + "”不存在字段“" +
              member_expr.member_name + "”",
            ),
          )
        }
      }
    }
    Ref(inner) => if member_expr.member_name == "val" {
      let field_ty = self.subst.apply(inner)
      self.record_field_resolution({
        owner_type_id: None,
        owner_kind: FieldOwnerRef,
        field_name: "val",
        field_type: Some(field_ty),
        mutable: true,
        method_target: None,
      })
      { ty: field_ty, effects: object_info.effects }
    } else {
      raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "引用类型只有字段“val”，不存在字段“" + member_expr.member_name + "”",
        ),
      )
    }
    Struct(id) | StructInst(id, _) => {
      let info = match self.structs.get(id.key()) {
        Some(found) => found
        None => abort("内部错误：记录信息缺失")
      }
      let type_args : Array[Type] = match object_ty {
        StructInst(_, args) => args
        _ => []
      }
      let fields = self.instantiate_struct_fields(info, type_args)
      match find_field_info(fields, member_expr.member_name) {
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_MEMBER_ERROR,
            "记录“" + id.display_name + "”没有字段“" + member_expr.member_name + "”",
          ),
        )
        Some(field) => {
          self.check_field_access_visibility(info, field, meta)
          let field_ty = self.subst.apply(field.ty)
          self.record_field_resolution({
            owner_type_id: Some(id),
            owner_kind: FieldOwnerRecord,
            field_name: field.name,
            field_type: Some(field_ty),
            mutable: field.mutable,
            method_target: None,
          })
          { ty: field_ty, effects: object_info.effects }
        }
      }
    }
    Array(_) | FixedArray(_) | ArrayView(_) | ArrayViewMut(_) | Map(_, _) |
    Option(_) | Result(_, _) | Ref(_) =>
      // 内建容器类型的名称由内建规则解析，字段布局取自本包源码结构体声明。
      match self.builtin_source_layout(object_ty) {
        Some(info) => {
          let fields = self.instantiate_struct_fields(
            info, builtin_source_type_args(object_ty),
          )
          match find_field_info(fields, member_expr.member_name) {
            None => raise SemanticError(
              meta_diagnostic(
                meta, SE_MEMBER_ERROR,
                "类型“" + type_text(object_ty) + "”不存在字段“" +
                member_expr.member_name + "”",
              ),
            )
            Some(field) => {
              let field_ty = self.subst.apply(field.ty)
              self.record_field_resolution({
                owner_type_id: Some(info.id),
                owner_kind: FieldOwnerRecord,
                field_name: field.name,
                field_type: Some(field_ty),
                mutable: field.mutable,
                method_target: None,
              })
              { ty: field_ty, effects: object_info.effects }
            }
          }
        }
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_MEMBER_ERROR,
            "类型“" + type_text(object_ty) + "”不存在字段“" +
            member_expr.member_name + "”",
          ),
        )
      }
    Tuple(elements) => {
      match member_decimal_index(member_expr.member_name) {
        Some(found) => if found >= 0 && found < elements.length() {
          let field_ty = self.subst.apply(elements[found])
          self.record_field_resolution({
            owner_type_id: None,
            owner_kind: FieldOwnerBuiltin,
            field_name: member_expr.member_name,
            field_type: Some(field_ty),
            mutable: false,
            method_target: None,
          })
          { ty: field_ty, effects: object_info.effects }
        } else {
          raise SemanticError(
            meta_diagnostic(
              meta, SE_MEMBER_ERROR,
              "元组下标“" + member_expr.member_name + "”超出长度 " +
              elements.length().to_string(),
            ),
          )
        }
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_MEMBER_ERROR,
            "类型“" + type_text(object_ty) + "”不存在字段“" +
            member_expr.member_name + "”",
          ),
        )
      }
    }
    TypeVar(_) => raise SemanticError(
      meta_diagnostic(
        meta, SE_MEMBER_ERROR,
        "无法确定字段访问对象的类型，实际类型为“" + type_text(object_ty) + "”",
      ),
    )
    _ => raise SemanticError(
      meta_diagnostic(
        meta, SE_MEMBER_ERROR,
        "类型“" + type_text(object_ty) + "”不存在字段“" + member_expr.member_name + "”",
      ),
    )
  }
}

///|
/// 解析数字成员名（元组的 `.0`、`.1` 等）；非十进制数字时返回 `None`。
fn member_decimal_index(name : String) -> Int? {
  let chars = name.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut value = 0
  for i in 0..<chars.length() {
    let code = chars[i].to_int()
    if code < 48 || code > 57 {
      return None
    }
    value = value * 10 + (code - 48)
  }
  Some(value)
}
