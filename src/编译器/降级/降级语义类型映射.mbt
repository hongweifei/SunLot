///|
/// 降级语义类型映射：布局缓存与语义类型到中间表示类型的转换。

fn LowerCtx::ensure_hasher_layout(self : LowerCtx) -> @ir.TypeId {
  if self.hasher_layout.is_valid() {
    return self.hasher_layout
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
    "Hasher",
    [{ name: "状态", ty: @ir.TInt(@ir.I64, @ir.Signed), mutable: true }],
    "",
  )
  ignore(self.module.add_type(desc))
  self.hasher_layout = id
  id
}

fn LowerCtx::ensure_string_builder_layout(self : LowerCtx) -> @ir.TypeId {
  if self.string_builder_layout.is_valid() {
    return self.string_builder_layout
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
    "StringBuilder",
    [{ name: "文本", ty: @ir.TText, mutable: true }],
    "",
  )
  ignore(self.module.add_type(desc))
  self.string_builder_layout = id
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
      _ => @ir.TEnum(layout_id)
    }
    None => @ir.TEnum(layout_id)
  }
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
    @sem.Type::ErrorType => @ir.TError(None)
    @sem.Type::NamedError(id) => {
      match self.imported_base_for_semantic(id) {
        Some(base) => @ir.TError(Some(self.ensure_imported_layout(base, [])))
        None => @ir.TError(Some(self.semantic_named_id(id)))
      }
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
        None => @ir.TError(Some(self.semantic_named_id(id)))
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
    @sem.Type::V128 => @ir.TVector(@ir.V128Bits)
    @sem.Type::BigInt => @ir.TRawPtr
    @sem.Type::FixedArray(elem) => @ir.TFixedArray(self.semantic_ty_to_ir(elem), 0)
    @sem.Type::Map(key, value) =>
      @ir.TMap(self.semantic_ty_to_ir(key), self.semantic_ty_to_ir(value))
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
      let errs : Array[@ir.TypeId] = []
      for e in func_ty.errors {
        match e {
          @sem.Type::NamedError(id) | @sem.Type::NamedErrorInst(id, _) =>
            errs.push(self.semantic_named_id(id))
          @sem.Type::ErrorType => errs.push(@ir.TypeId::from_int(0))
          _ => ()
        }
      }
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
          @ir.TStruct(self.semantic_named_id(id))
        }
      }
    }
    @sem.Type::Enum(id) => {
      if id.name == "StringBuilder" || id.display_name == "StringBuilder" {
        return @ir.TStruct(self.ensure_string_builder_layout())
      }
      if id.name == "Hasher" || id.display_name == "Hasher" {
        return @ir.TStruct(self.ensure_hasher_layout())
      }
      if id.name == "SourceLoc" || id.display_name == "SourceLoc" {
        return @ir.TText
      }
      if is_builtin_iter(id) {
        return @ir.TFunc([], @ir.TOption(@ir.TRawPtr), [])
      }
      if is_builtin_string_builder(id) {
        return @ir.TStruct(self.ensure_string_builder_layout())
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
      if is_builtin_iter(id) {
        let elem = if args.length() > 0 {
          self.semantic_ty_to_ir(args[0])
        } else {
          @ir.TRawPtr
        }
        return @ir.TFunc([], @ir.TOption(elem), [])
      }
      if is_builtin_string_builder(id) {
        return @ir.TStruct(self.ensure_string_builder_layout())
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
          @ir.TEnum(self.semantic_named_id(id))
        }
      }
    }
    @sem.Type::Refined(_, base) => self.semantic_ty_to_ir(base)
    _ => @ir.TRawPtr
  }
}
