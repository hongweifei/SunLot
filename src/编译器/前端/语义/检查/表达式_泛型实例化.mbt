// SunLot 语义层 · 职责：泛型类型实参与类型参数替换。

///|
/// 按映射实例化类型中的泛型参数。
fn Checker::instantiate_generic_type(
  self : Checker,
  ty : Type,
  mapping : Map[String, Type],
) -> Type {
  match ty {
    GenericParam(name) => match mapping.get(name) {
      Some(found) => found
      None => ty
    }
    Range(inner) => Range(self.instantiate_generic_type(inner, mapping))
    Refined(id, base) => Refined(id, self.instantiate_generic_type(base, mapping))
    StructInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(self.instantiate_generic_type(arg, mapping))
      }
      StructInst(id, mapped)
    }
    EnumInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(self.instantiate_generic_type(arg, mapping))
      }
      EnumInst(id, mapped)
    }
    TraitObjectInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(self.instantiate_generic_type(arg, mapping))
      }
      TraitObjectInst(id, mapped)
    }
    NamedErrorInst(id, args) => {
      let mapped : Array[Type] = []
      for arg in args {
        mapped.push(self.instantiate_generic_type(arg, mapping))
      }
      NamedErrorInst(id, mapped)
    }
    Ref(inner) => Ref(self.instantiate_generic_type(inner, mapping))
    Array(elem) => Array(self.instantiate_generic_type(elem, mapping))
    FixedArray(elem) => FixedArray(
      self.instantiate_generic_type(elem, mapping),
    )
    ArrayView(elem) => ArrayView(
      self.instantiate_generic_type(elem, mapping),
    )
    ArrayViewMut(elem) => ArrayViewMut(
      self.instantiate_generic_type(elem, mapping),
    )
    Map(key, value) => Map(
      self.instantiate_generic_type(key, mapping),
      self.instantiate_generic_type(value, mapping),
    )
    Option(inner) => Option(self.instantiate_generic_type(inner, mapping))
    Result(ok, err) => Result(
      self.instantiate_generic_type(ok, mapping),
      self.instantiate_generic_type(err, mapping),
    )
    Tuple(items) => {
      let result : Array[Type] = []
      for item in items {
        result.push(self.instantiate_generic_type(item, mapping))
      }
      Tuple(result)
    }
    Func(ft) => {
      let params : Array[Type] = []
      for param in ft.params {
        params.push(self.instantiate_generic_type(param, mapping))
      }
      let errors : Array[Type] = []
      for err in ft.errors {
        errors.push(self.instantiate_generic_type(err, mapping))
      }
      Func({
        params: params,
        ret: self.instantiate_generic_type(ft.ret, mapping),
        errors: errors,
      })
    }
    _ => ty
  }
}

///|
/// 实例化类型数组。
fn instantiate_type_array(
  self : Checker,
  items : Array[Type],
  mapping : Map[String, Type],
) -> Array[Type] {
  let result : Array[Type] = []
  for item in items {
    result.push(self.instantiate_generic_type(item, mapping))
  }
  result
}
