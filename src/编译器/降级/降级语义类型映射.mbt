///|
/// 降级语义类型映射：布局缓存与语义类型到中间表示类型的转换。

///|
/// 获取未定错误类型布局，用于未声明具体错误类型的错误效应。
fn LowerCtx::ensure_untyped_error_layout(self : LowerCtx) -> @ir.TypeId {
  if self.untyped_error_layout.is_valid() {
    return self.untyped_error_layout
  }
  let mut next_id = 0
  for desc in self.module.types {
    if desc.id.to_int() >= next_id {
      next_id = desc.id.to_int() + 1
    }
  }
  let id = @ir.TypeId::from_int(next_id)
  let desc = error_type_desc(
    self.module.layout, id, "__未定错误", [], "",
  )
  ignore(self.module.add_type(desc))
  self.untyped_error_layout = id
  id
}

///|
/// 将语义错误类型转换为错误布局编号。
fn LowerCtx::semantic_error_type_id(
  self : LowerCtx,
  ty : @sem.Type,
) -> @ir.TypeId {
  match ty {
    @sem.Type::NamedError(id) => match self.imported_base_for_semantic(id) {
      Some(base) => self.ensure_imported_layout(base, [])
      None => self.semantic_named_id(id)
    }
    @sem.Type::NamedErrorInst(id, args) => {
      let ir_args : Array[Ty] = []
      for arg in args {
        ir_args.push(self.semantic_ty_to_ir(arg))
      }
      match self.imported_base_for_semantic(id) {
        Some(base) => self.ensure_imported_layout(base, ir_args)
        None => self.semantic_named_id(id)
      }
    }
    @sem.Type::ErrorType => self.ensure_untyped_error_layout()
    @sem.Type::GenericParam(_) => self.ensure_untyped_error_layout()
    _ => self.ensure_untyped_error_layout()
  }
}

///|
/// 将语义错误类型集合转换为去重后的错误布局编号集合。
fn LowerCtx::semantic_error_type_ids(
  self : LowerCtx,
  errors : Array[@sem.Type],
) -> Array[@ir.TypeId] {
  let ids : Array[@ir.TypeId] = []
  for error_ty in errors {
    match error_ty {
      @sem.Type::ErrorType | @sem.Type::GenericParam(_) => continue
      _ => ()
    }
    let id = self.semantic_error_type_id(error_ty)
    let mut exists = false
    for existing in ids {
      if existing == id {
        exists = true
      }
    }
    if !exists {
      ids.push(id)
    }
  }
  ids
}

///|
/// 将类型表达式错误效果转换为错误布局编号集合。
fn LowerCtx::effect_spec_error_ids(
  self : LowerCtx,
  effect : @sem.EffectSpec?,
  meta : @sem.NodeMeta,
) -> (Bool, Array[@ir.TypeId]) {
  match effect {
    None | Some(@sem.EffectSpec::NoRaise) => (false, [])
    Some(@sem.EffectSpec::RaiseAny) | Some(@sem.EffectSpec::RaisePolymorphic) =>
      (true, [])
    Some(@sem.EffectSpec::RaiseTypes(types)) => {
      let ids : Array[@ir.TypeId] = []
      for te in types {
        let id = match self.resolve_type(te) {
          @ir.TError(Some(found)) => found
          @ir.TError(None) => @ir.TypeId::from_int(-1)
          _ => {
            self.report(te.meta, "错误效应类型必须为错误类型。")
            self.ensure_untyped_error_layout()
          }
        }
        if id.is_valid() {
          let mut exists = false
          for existing in ids {
            if existing == id {
              exists = true
            }
          }
          if !exists {
            ids.push(id)
          }
        }
      }
      let _ = meta
      (true, ids)
    }
  }
}

///|
/// 按错误布局编号给出承载错误值的类型；未定错误保持无类型标识。
fn LowerCtx::error_value_ty_for_id(self : LowerCtx, id : @ir.TypeId) -> Ty {
  if id == self.untyped_error_layout {
    @ir.TError(None)
  } else {
    @ir.TError(Some(id))
  }
}

///|
/// 抽象核心类型的规范全名：跨包按该名复用同一 `TypeId`。
fn core_abstract_layout_name(short_name : String) -> String {
  "moonbitlang/core/builtin::" + short_name
}

///|
/// 补齐抽象核心类型的字段登记：短名、规范全名与布局自身名三个键都可查。
fn LowerCtx::register_core_abstract_fields(
  self : LowerCtx,
  id : @ir.TypeId,
  short_name : String,
  names : Array[String],
  tys : Array[Ty],
) -> Unit {
  let keys : Array[String] = [
    short_name, core_abstract_layout_name(short_name),
  ]
  let layout_name = self.layout_type_name(id)
  if layout_name.length() > 0 && !keys.contains(layout_name) {
    keys.push(layout_name)
  }
  for key in keys {
    if self.struct_fields.get(key) is None {
      self.struct_fields[key] = names
      self.struct_field_types[key] = tys
    }
  }
}

fn LowerCtx::ensure_hasher_layout(self : LowerCtx) -> @ir.TypeId {
  if self.hasher_layout.is_valid() {
    return self.hasher_layout
  }
  let full_name = core_abstract_layout_name("Hasher")
  let field_names : Array[String] = ["acc"]
  let field_tys : Array[Ty] = [@ir.TInt(@ir.I32, @ir.Unsigned)]
  // 已登记的同名布局（本包源码、导入声明或先前创建）直接复用。
  match self.struct_ids.get(full_name) {
    Some(existing) => if existing.is_valid() {
      self.hasher_layout = existing
      self.register_core_abstract_fields(
        existing, "Hasher", field_names, field_tys,
      )
      return existing
    }
    None => ()
  }
  match self.struct_ids.get("Hasher") {
    Some(existing) => if self.struct_decls.get("Hasher") is Some(_) {
      self.struct_ids[full_name] = existing
      self.hasher_layout = existing
      self.register_core_abstract_fields(
        existing, "Hasher", field_names, field_tys,
      )
      return existing
    }
    None => ()
  }
  let mut next_id = 0
  for desc in self.module.types {
    if desc.id.to_int() >= next_id {
      next_id = desc.id.to_int() + 1
    }
  }
  let id = @ir.TypeId::from_int(next_id)
  let desc = struct_type_desc(
    self.module.layout,
    id,
    full_name,
    [{ name: "acc", ty: @ir.TInt(@ir.I32, @ir.Unsigned), mutable: true }],
    "moonbitlang/core/builtin",
  )
  ignore(self.module.add_type(desc))
  self.struct_ids[full_name] = id
  self.struct_ids["Hasher"] = id
  self.layout_package[id] = "moonbitlang/core/builtin"
  self.hasher_layout = id
  self.register_core_abstract_fields(id, "Hasher", field_names, field_tys)
  id
}


fn LowerCtx::imported_layout_ty(
  self : LowerCtx,
  base : String,
  args : Array[Ty],
) -> Ty {
  let layout_id = self.ensure_imported_layout(base, args)
  match self.imported_types.get(base) {
    Some(item) => match item.kind {
      @sem.TopItemKind::Struct(_) => @ir.TStruct(layout_id)
      @sem.TopItemKind::ErrorType(_) => @ir.TError(Some(layout_id))
      _ => @ir.TEnum(layout_id)
    }
    None => @ir.TEnum(layout_id)
  }
}

///|
/// 按语义类型标识解析枚举布局，优先本包声明，其次导入声明，最后按类型实参特化。
fn LowerCtx::semantic_enum_owner(
  self : LowerCtx,
  id : @sem.NamedTypeId,
  args : Array[Ty],
) -> @ir.TypeId? {
  if id.pkg == self.current_package_path || id.pkg.length() == 0 {
    let local_key = match self.enum_ids.get(id.display_name) {
      Some(_) => id.display_name
      None => match self.enum_ids.get(id.name) {
        Some(_) => id.name
        None => ""
      }
    }
    if local_key.length() > 0 {
      if args.length() > 0 {
        match self.enum_decls.get(local_key) {
          Some(decl) => if decl.type_params.length() == args.length() {
            return Some(self.specialize_enum_type(local_key, args))
          }
          None => ()
        }
      }
      return self.enum_ids.get(local_key)
    }
  }
  let base = match self.imported_base_for_semantic(id) {
    Some(found) => found
    None => id.pkg + "::" + id.display_name
  }
  if self.imported_types.get(base) is None {
    return None
  }
  let layout = self.ensure_imported_layout(base, args)
  if layout.to_int() > 0 {
    Some(layout)
  } else {
    None
  }
}

///|
/// 判断语义类型实参中是否仍含有泛型参数。
fn semantic_args_contain_generic(args : Array[@sem.Type]) -> Bool {
  for arg in args {
    match arg {
      @sem.Type::GenericParam(_) | @sem.Type::TypeVar(_) => return true
      @sem.Type::Array(inner) | @sem.Type::FixedArray(inner) |
      @sem.Type::ArrayView(inner) | @sem.Type::ArrayViewMut(inner) |
      @sem.Type::Option(inner) | @sem.Type::Range(inner) |
      @sem.Type::Ref(inner) =>
        if semantic_args_contain_generic([inner]) {
          return true
        }
      @sem.Type::Map(key, value) | @sem.Type::Result(key, value) =>
        if semantic_args_contain_generic([key, value]) {
          return true
        }
      @sem.Type::Tuple(items) =>
        if semantic_args_contain_generic(items) {
          return true
        }
      @sem.Type::StructInst(_, nested) | @sem.Type::EnumInst(_, nested) |
      @sem.Type::NamedErrorInst(_, nested) |
      @sem.Type::TraitObjectInst(_, nested) =>
        if semantic_args_contain_generic(nested) {
          return true
        }
      _ => ()
    }
  }
  false
}

fn LowerCtx::semantic_ty_to_ir(self : LowerCtx, ty : @sem.Type) -> Ty {
  match ty {
    @sem.Type::Unit => @ir.TUnit
    @sem.Type::Bool => @ir.TBool
    @sem.Type::Int(int_ty) => {
      let width = match int_ty.width {
        @sem.IntWidth::Bits8 => @ir.I8
        @sem.IntWidth::Bits16 => @ir.I16
        @sem.IntWidth::Bits32 => @ir.I32
        @sem.IntWidth::Bits64 => @ir.I64
      }
      let signedness = match int_ty.signedness {
        @sem.IntSignedness::Signed => @ir.Signed
        @sem.IntSignedness::Unsigned => @ir.Unsigned
      }
      @ir.TInt(width, signedness)
    }
    @sem.Type::Float(width) => match width {
      @sem.FloatWidth::Single => @ir.TFloat(@ir.F32)
      @sem.FloatWidth::Double => @ir.TFloat(@ir.F64)
    }
    @sem.Type::Char => @ir.TChar
    @sem.Type::Text => @ir.TText
    @sem.Type::Byte => @ir.TInt(@ir.I8, @ir.Unsigned)
    @sem.Type::Bytes => @ir.TBytes
    @sem.Type::Address => @ir.TRawPtr
    @sem.Type::Json => {
      match self.enum_ids.get("Json") {
        Some(id) => @ir.TEnum(id)
        None => match self.imported_types.get("moonbitlang/core/json::Json") {
          Some(_) => @ir.TEnum(
            self.ensure_imported_layout("moonbitlang/core/json::Json", []),
          )
          None => @ir.TRawPtr
        }
      }
    }
    @sem.Type::ErrorType => @ir.TError(None)
    @sem.Type::NamedError(id) => {
      @ir.TError(Some(self.semantic_error_type_id(ty)))
    }
    @sem.Type::NamedErrorInst(id, args) => {
      match self.imported_base_for_semantic(id) {
        Some(base) => {
          let ir_args : Array[Ty] = []
          for arg in args {
            ir_args.push(self.semantic_ty_to_ir(arg))
          }
          @ir.TError(Some(self.ensure_imported_layout(base, ir_args)))
        }
        None => {
          let base = self.local_specialized_base(id)
          let ir_args : Array[Ty] = []
          for arg in args {
            ir_args.push(self.semantic_ty_to_ir(arg))
          }
          if base.length() > 0 && self.type_args_concrete(ir_args) {
            @ir.TError(Some(self.specialize_enum_type(base, ir_args)))
          } else {
            @ir.TError(Some(self.semantic_error_type_id(ty)))
          }
        }
      }
    }
    @sem.Type::Ref(inner) => @ir.TRefCell(self.semantic_ty_to_ir(inner))
    @sem.Type::Array(elem) => @ir.TArray(self.semantic_ty_to_ir(elem))
    @sem.Type::ArrayView(elem) =>
      @ir.TArrayView(self.semantic_ty_to_ir(elem), @ir.ViewReadOnly)
    @sem.Type::ArrayViewMut(elem) =>
      @ir.TArrayView(self.semantic_ty_to_ir(elem), @ir.ViewMutable)
    @sem.Type::BytesView => @ir.TBytesView
    @sem.Type::StringView => @ir.TStringView
    @sem.Type::Regex => @ir.TText
    @sem.Type::V128 => @ir.TVector(@ir.V128Bits)
    @sem.Type::BigInt => @ir.TRawPtr
    @sem.Type::FixedArray(elem) => @ir.TFixedArray(self.semantic_ty_to_ir(elem), 0)
    @sem.Type::Range(inner) => self.semantic_ty_to_ir(inner)
    @sem.Type::Map(key, value) => {
      let key_ty = self.semantic_ty_to_ir(key)
      let value_ty = self.semantic_ty_to_ir(value)
      // 与命名类型解析保持一致：有源码 `struct Map[K,V]` 声明时按源码布局，
      // 否则同一类型会在 `resolve_type` 与语义类型映射之间裂成两种表示。
      match self.lower_map_source_struct_by_args("Map", [key_ty, value_ty]) {
        Some(found) => found
        None => @ir.TMap(key_ty, value_ty)
      }
    }
    @sem.Type::Option(elem) => @ir.TOption(self.semantic_ty_to_ir(elem))
    @sem.Type::Result(ok, _err) => @ir.TErrorResult(self.semantic_ty_to_ir(ok), [])
    @sem.Type::Tuple(items) => {
      let out : Array[Ty] = []
      for item in items {
        out.push(self.semantic_ty_to_ir(item))
      }
      @ir.TTuple(out)
    }
    @sem.Type::Func(func_ty) => {
      let ps : Array[Ty] = []
      for p in func_ty.params {
        ps.push(self.semantic_ty_to_ir(p))
      }
      let errs = self.semantic_error_type_ids(func_ty.errors)
      @ir.TFunc(ps, self.semantic_ty_to_ir(func_ty.ret), errs)
    }
    @sem.Type::Struct(id) => {
      match self.imported_base_for_semantic(id) {
        Some(base) => self.imported_layout_ty(base, [])
        None => @ir.TStruct(self.semantic_named_id(id))
      }
    }
    @sem.Type::StructInst(id, args) => {
      let ir_args : Array[Ty] = []
      for arg in args {
        ir_args.push(self.semantic_ty_to_ir(arg))
      }
      match self.imported_base_for_semantic(id) {
        Some(base) => {
          if self.type_args_concrete(ir_args) {
            self.imported_layout_ty(base, ir_args)
          } else if semantic_args_contain_generic(args) {
            // 泛型定义体中的类型实参仍是泛型参数；记录为原始指针占位，
            // 实际调用点按单态化实参重新映射布局。
            @ir.TRawPtr
          } else {
            self.diagnostics.push(lower_diag(
              "<类型布局>", 1, 1,
              "导入泛型结构体“" + base + "”的实例化实参尚未具体化。",
            ))
            @ir.TStruct(0)
          }
        }
        None => if ir_args.length() > 0 {
          let base = self.local_specialized_base(id)
          if base.length() > 0 && self.type_args_concrete(ir_args) {
            @ir.TStruct(self.specialize_struct_type(base, ir_args))
          } else {
            @ir.TStruct(self.semantic_named_id(id))
          }
        } else {
          match self.imported_base_for_semantic(id) {
            Some(base) => self.imported_layout_ty(base, [])
            None => @ir.TStruct(self.semantic_named_id(id))
          }
        }
      }
    }
    @sem.Type::Enum(id) => {
      if id.name == "UnsafeMaybeUninit" || id.display_name == "UnsafeMaybeUninit" {
        return @ir.TRawPtr
      }
      if is_builtin_iter2(id) {
        return self.iter_value_ty(@ir.TTuple([ty_i32(), @ir.TRawPtr]))
      }
      if is_builtin_string_builder(id) && self.string_builder_layout_id().is_valid() {
        return @ir.TStruct(self.string_builder_layout_id())
      }
      if is_builtin_hasher(id) {
        return @ir.TStruct(self.ensure_hasher_layout())
      }
      if id.name == "SourceLoc" || id.display_name == "SourceLoc" {
        return @ir.TText
      }
      if is_builtin_iter(id) {
        return self.iter_value_ty(@ir.TRawPtr)
      }
      if is_builtin_string_builder(id) && self.string_builder_layout_id().is_valid() {
        return @ir.TStruct(self.string_builder_layout_id())
      }
      if is_builtin_hasher(id) {
        return @ir.TStruct(self.ensure_hasher_layout())
      }
      match self.imported_base_for_semantic(id) {
        Some(base) => self.imported_layout_ty(base, [])
        None => @ir.TEnum(self.semantic_named_id(id))
      }
    }
    @sem.Type::EnumInst(id, args) => {
      if id.name == "UnsafeMaybeUninit" || id.display_name == "UnsafeMaybeUninit" {
        // 抽象 `priv type UnsafeMaybeUninit[_]`：IR 里按元素自身类型表示。
        return if args.length() > 0 {
          self.semantic_ty_to_ir(args[0])
        } else {
          @ir.TRawPtr
        }
      }
      if is_builtin_iter(id) {
        let elem = if args.length() > 0 {
          self.semantic_ty_to_ir(args[0])
        } else {
          @ir.TRawPtr
        }
        return self.iter_value_ty(elem)
      }
      if is_builtin_iter2(id) {
        let idx = if args.length() > 0 {
          self.semantic_ty_to_ir(args[0])
        } else {
          ty_i32()
        }
        let elem = if args.length() > 1 {
          self.semantic_ty_to_ir(args[1])
        } else {
          @ir.TRawPtr
        }
        return self.iter_value_ty(@ir.TTuple([idx, elem]))
      }
      if is_builtin_string_builder(id) && self.string_builder_layout_id().is_valid() {
        return @ir.TStruct(self.string_builder_layout_id())
      }
      if is_builtin_hasher(id) {
        return @ir.TStruct(self.ensure_hasher_layout())
      }
      let ir_args : Array[Ty] = []
      for arg in args {
        ir_args.push(self.semantic_ty_to_ir(arg))
      }
      match self.imported_base_for_semantic(id) {
        Some(base) => {
          if self.type_args_concrete(ir_args) {
            self.imported_layout_ty(base, ir_args)
          } else if semantic_args_contain_generic(args) {
            // 泛型定义体中的类型实参仍是泛型参数；记录为原始指针占位，
            // 实际调用点按单态化实参重新映射布局。
            @ir.TRawPtr
          } else {
            self.diagnostics.push(lower_diag(
              "<类型布局>", 1, 1,
              "导入泛型枚举“" + base + "”的实例化实参尚未具体化。",
            ))
            @ir.TEnum(0)
          }
        }
        None => if ir_args.length() > 0 {
          let base = self.local_specialized_base(id)
          if base.length() > 0 && self.type_args_concrete(ir_args) {
            @ir.TEnum(self.specialize_enum_type(base, ir_args))
          } else {
            @ir.TEnum(self.semantic_named_id(id))
          }
        } else {
          match self.imported_base_for_semantic(id) {
            Some(base) => self.imported_layout_ty(base, [])
            None => @ir.TEnum(self.semantic_named_id(id))
          }
        }
      }
    }
    @sem.Type::Any => @ir.TAny
    @sem.Type::TraitObject(id) | @sem.Type::TraitObjectInst(id, _) => {
      // Logger 在中间表示中按 StringBuilder 记录器布局承载，可生成可链接源码函数。
      if @sem.is_core_logger_type(id) && self.string_builder_layout_id().is_valid() {
        return @ir.TStruct(self.string_builder_layout_id())
      }
      // 其他特质对象以闭包/函数值承载：调用方按实例化现场特化。
      let _ = id
      @ir.TRawPtr
    }
    @sem.Type::Refined(_, base) => self.semantic_ty_to_ir(base)
    @sem.Type::GenericParam(name) => match self.specialization_types.get(name) {
      Some(ty) => ty
      None => @ir.TRawPtr
    }
    _ => @ir.TRawPtr
  }
}
