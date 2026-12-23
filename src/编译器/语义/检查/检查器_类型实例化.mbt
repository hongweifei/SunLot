///|
/// 类型实例化与错误效应辅助：记录/枚举实例化、效应合并与类型判定。

fn Checker::instantiate_struct_fields(
  self : Checker,
  info : StructInfo,
  args : Array[Type],
) -> Array[FieldInfo] {
  let mapping = build_type_mapping(info.type_params, args)
  let fields : Array[FieldInfo] = []
  for field in info.fields {
    fields.push({
      name: field.name,
      ty: self.instantiate_generic_type(field.ty, mapping),
      mutable: field.mutable,
      visibility: field.visibility,
      meta: field.meta,
    })
  }
  fields
}

///|
/// 实例化枚举案例载荷类型。
fn Checker::instantiate_variant_payload(
  self : Checker,
  info : EnumInfo,
  variant : VariantInfo,
  args : Array[Type],
) -> VariantPayload {
  let mapping = build_type_mapping(info.type_params, args)
  match variant.payload {
    UnitPayload => UnitPayload
    TuplePayload(types) => {
      let mapped : Array[Type] = []
      for ty in types {
        mapped.push(self.instantiate_generic_type(ty, mapping))
      }
      TuplePayload(mapped)
    }
    RecordPayload(fields) => {
      let mapped : Array[FieldInfo] = []
      for field in fields {
        mapped.push({
          name: field.name,
          ty: self.instantiate_generic_type(field.ty, mapping),
          mutable: field.mutable,
          visibility: field.visibility,
          meta: field.meta,
        })
      }
      RecordPayload(mapped)
    }
  }
}

///|
/// 实例化枚举全部案例的命名字段，供字段访问核对使用。
fn Checker::instantiate_variant_payload_field(
  self : Checker,
  info : EnumInfo,
  args : Array[Type],
) -> Array[FieldInfo] {
  let result : Array[FieldInfo] = []
  for variant in info.variants {
    match self.instantiate_variant_payload(info, variant, args) {
      RecordPayload(fields) => for field in fields {
        result.push(field)
      }
      _ => ()
    }
  }
  result
}

///|
/// 构造枚举实例类型或命名错误实例类型。
fn enum_value_type(info : EnumInfo, args : Array[Type]) -> Type {
  if info.is_error {
    make_named_error_type(info.id, args)
  } else {
    make_enum_type(info.id, args)
  }
}

///|
/// 从期望类型中取命名类型实例的类型实参；类型实参缺失时返回空值。
fn Checker::expected_named_args(
  self : Checker,
  expected : Type?,
  id : NamedTypeId,
) -> Array[Type]? {
  match expected {
    None => None
    Some(ty) => {
      let subject = match self.subst.apply(ty) {
        Refined(_, base) => self.subst.apply(base)
        other => other
      }
      match subject {
        Struct(actual) | Enum(actual) | TraitObject(actual) | NamedError(actual) =>
          if actual.key() == id.key() && self.named_type_arity(id) == 0 {
            Some([])
          } else {
            None
          }
        StructInst(actual, args) | EnumInst(actual, args) |
        TraitObjectInst(actual, args) | NamedErrorInst(actual, args) =>
          if actual.key() == id.key() && args.length() == self.named_type_arity(id) {
            Some(args)
          } else {
            None
          }
        _ => None
      }
    }
  }
}

///|
/// 取命名类型声明的类型参数数量。
fn Checker::named_type_arity(self : Checker, id : NamedTypeId) -> Int {
  match self.structs.get(id.key()) {
    Some(info) => info.type_params.length()
    None => match self.enums.get(id.key()) {
      Some(info) => info.type_params.length()
      None => match self.traits.get(id.key()) {
        Some(info) => info.type_params.length()
        None => 0
      }
    }
  }
}

///|
/// 将错误效应条目转换为错误类型集合。
fn effect_types(self : Checker, effects : Array[ErrorEffect]) -> Array[Type] {
  let result : Array[Type] = []
  for effect in effects {
    let ty = self.subst.apply(effect.ty)
    let mut exists = false
    for existing in result {
      if type_equal(existing, ty) {
        exists = true
      }
    }
    if !exists {
      result.push(ty)
    }
  }
  result
}

///|
/// 合并两个错误效应集合，按错误类型去重。
fn merge_effects(
  left : Array[ErrorEffect],
  right : Array[ErrorEffect],
) -> Array[ErrorEffect] {
  let result : Array[ErrorEffect] = []
  for item in left {
    result.push(item)
  }
  for item in right {
    let mut exists = false
    for existing in result {
      if type_equal(existing.ty, item.ty) {
        exists = true
      }
    }
    if !exists {
      result.push(item)
    }
  }
  result
}

///|
/// 为组合表达式追加单个错误效应。
fn with_error_effect(
  effects : Array[ErrorEffect],
  ty : Type,
  pos : @ast.NodeMeta,
) -> Array[ErrorEffect] {
  let extra : Array[ErrorEffect] = [{ ty: ty, pos: pos }]
  merge_effects(effects, extra)
}

///|
/// 判断类型是否为错误类型（基础错误或命名错误）。
fn is_error_type(ty : Type) -> Bool {
  match ty {
    ErrorType | NamedError(_) | NamedErrorInst(_, _) | GenericParam(_) => true
    _ => false
  }
}

///|
/// 声明错误类型是否接受实际错误类型。
fn error_accepts(declared : Type, actual : Type) -> Bool {
  if type_equal(declared, actual) {
    true
  } else {
    match (declared, actual) {
      (ErrorType, NamedError(_)) | (ErrorType, NamedErrorInst(_, _)) => true
      _ => false
    }
  }
}

///|
/// 判断类型是否为整数标量（含字节）。
fn is_integer_like(ty : Type) -> Bool {
  match ty {
    Int(_) | Byte => true
    _ => false
  }
}

///|
/// 判断类型是否为数值（整数、字节或浮点）。
fn is_numeric(ty : Type) -> Bool {
  match ty {
    Int(_) | Byte | Float(_) => true
    _ => false
  }
}
