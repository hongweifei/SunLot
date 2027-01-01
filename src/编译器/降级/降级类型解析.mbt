///|
/// 降级类型解析：类型表达式求值、导入类型候选与命名类型标识。

fn LowerCtx::canonical_imported_type_key(
  self : LowerCtx,
  key : String,
) -> String? {
  // 再导出名字先按再导出目标回溯：再导出包自身可能登记了同名别名条目，
  // 直接命中会把类型定位到再导出包而非声明包。
  let mut current = key
  for _ in 0..<8 {
    match self.type_reexports.get(current) {
      Some(next) =>
        if self.imported_types.get(next) is Some(_) {
          return Some(next)
        } else {
          current = next
        }
      None => if self.imported_types.get(current) is Some(_) {
        return Some(current)
      } else {
        return None
      }
    }
  }
  None
}

fn LowerCtx::find_imported_type_by_path_alias(
  self : LowerCtx,
  name : String,
  alias : String,
) -> String? {
  let suffix = "::" + name
  for key in self.imported_types.keys() {
    if @pub.text_ends_with(key, suffix) {
      let chars = key.to_array()
      let path = String::from_array(chars[0:chars.length() - suffix.length()])
      if @pub.path_last_segment(path) == alias {
        return self.canonical_imported_type_key(key)
      }
    }
  }
  for key in self.type_reexports.keys() {
    if @pub.text_ends_with(key, suffix) {
      let chars = key.to_array()
      let path = String::from_array(chars[0:chars.length() - suffix.length()])
      if @pub.path_last_segment(path) == alias {
        if self.canonical_imported_type_key(key) is Some(found) {
          return Some(found)
        }
      }
    }
  }
  None
}

fn LowerCtx::imported_type_candidate(
  self : LowerCtx,
  name : String,
  surface_alias : String?,
) -> String? {
  let local_visible = self.type_context_package.length() == 0 ||
    (self.current_package_path.length() > 0 &&
      self.type_context_package == self.current_package_path)
  let local_declared = self.struct_ids.get(name) is Some(_) ||
    self.enum_ids.get(name) is Some(_) ||
    self.error_ids.get(name) is Some(_) ||
    self.aliases.get(name) is Some(_)
  if surface_alias is None && local_visible && local_declared {
    return None
  }
  match surface_alias {
    Some(alias) => {
      let candidate = match self.lookup_package_alias(alias) {
        Some(target) => Some(target + "::" + name)
        None => Some(alias + "::" + name)
      }
      match candidate {
        Some(found) => match self.canonical_imported_type_key(found) {
          Some(key) => Some(key)
          None => self.find_imported_type_by_path_alias(name, alias)
        }
        None => None
      }
    }
    None => if local_visible && local_declared {
      None
    } else {
      if self.type_context_package.length() > 0 {
        // 单态化切到声明包后，未限定名先在声明包内解析；声明包未声明该名时
        // 仍可能是其可见的内建或导入类型（如 `Iter`），按全局导入仓库回落。
        let candidate = self.type_context_package + "::" + name
        match self.canonical_imported_type_key(candidate) {
          Some(key) => return Some(key)
          None => ()
        }
      } else if self.current_package_path.length() > 0 {
        let local_key = self.current_package_path + "::" + name
        match self.canonical_imported_type_key(local_key) {
          Some(found) => return Some(found)
          None => ()
        }
      }
      self.global_imported_type_candidate(name)
    }
  }
}

///|
/// 在未限定名不属于声明包自身时，按「内建优先，其余按登记顺序」在导入类型仓库中查找。
fn LowerCtx::global_imported_type_candidate(
  self : LowerCtx,
  name : String,
) -> String? {
  let mut found : String? = None
  let mut builtin_found : String? = None
  for key in self.imported_types.keys() {
    if @pub.text_ends_with(key, "::" + name) {
      let accepted = match self.imported_types.get(key) {
        Some(item) => match item.kind {
          @sem.TopItemKind::Struct(_) | @sem.TopItemKind::Enum(_) |
          @sem.TopItemKind::ErrorType(_) | @sem.TopItemKind::TypeAlias(_) =>
            true
          _ => false
        }
        None => false
      }
      if accepted {
        if @pub.text_starts_with(key, "moonbitlang/core/builtin::") {
          if builtin_found is None {
            builtin_found = Some(key)
          }
        } else if found is None {
          found = Some(key)
        }
      }
    }
  }
  match builtin_found {
    Some(key) => Some(key)
    None => found
  }
}

///|
/// 把 `Map[K, V]` 解析为源码结构体：当前包或导入包里存在 `struct Map[K,V]` 声明时
/// （如 `core/builtin/linked_hash_map.mbt`）按源码布局降级，成员访问、模式解构与
/// 方法分派都走源码实现；没有声明时返回空，由调用方按内建 `TMap` 处理。
fn LowerCtx::lower_map_source_struct(
  self : LowerCtx,
  name : String,
  args : Array[@sem.TypeExpr],
) -> Ty? {
  let resolved_args : Array[Ty] = []
  for arg in args {
    resolved_args.push(self.resolve_type(arg))
  }
  self.lower_map_source_struct_by_args(name, resolved_args)
}

///|
/// 按已解析的类型实参取 `Map[K, V]` 的源码结构体布局；无源码声明时返回空。
fn LowerCtx::lower_map_source_struct_by_args(
  self : LowerCtx,
  name : String,
  resolved_args : Array[Ty],
) -> Ty? {
  // 本包源码结构体优先；其次按导入键（限定名直接查，短名按后缀扫）。
  match self.struct_ids.get(name) {
    Some(id) =>
      if resolved_args.length() > 0 {
        return Some(@ir.TStruct(self.specialize_struct_type(name, resolved_args)))
      } else {
        return Some(@ir.TStruct(id))
      }
    None => ()
  }
  if name.contains("::") {
    return self.lower_map_source_struct_from_key(name, resolved_args)
  }
  let suffix = "::" + name
  for key in self.imported_types.keys() {
    if @pub.text_ends_with(key, suffix) {
      match self.lower_map_source_struct_from_key(key, resolved_args) {
        Some(found) => return Some(found)
        None => ()
      }
    }
  }
  None
}

/// 导入键对应项是源码结构体声明时按其建布局。
fn LowerCtx::lower_map_source_struct_from_key(
  self : LowerCtx,
  key : String,
  resolved_args : Array[Ty],
) -> Ty? {
  match self.imported_types.get(key) {
    Some(item) => match item.kind {
      @sem.TopItemKind::Struct(_) => {
        let id = self.ensure_imported_layout(key, resolved_args)
        Some(@ir.TStruct(id))
      }
      _ => None
    }
    None => None
  }
}

fn LowerCtx::resolve_type(self : LowerCtx, te : @sem.TypeExpr) -> Ty {
  match te.kind {
    @sem.TypeKind::Named(name, surface_alias, args) => {
      // 源码 `Map[K,V]` 结构体优先：`Map` 一律按 `struct Map[K,V]` 的源码表示降级，
      // 不因内建命名空间判定（`use_builtin_name`）或 `aliases` 回落退回内建 `TMap`。
      if last_type_name_segment(name) == "Map" || name == "映射" {
        let map_args : Array[Ty] = []
        for arg in args {
          map_args.push(self.resolve_type(arg))
        }
        match self.lower_map_source_struct_by_args(name, map_args) {
          Some(found) => return found
          None => ()
        }
      }
      // 内建别名只在内建命名空间生效：包限定的类型（如 `@ref.Ref`）
      // 与当前包声明的同名命名类型（如 core/ref 的 `Ref` 结构体）
      // 必须先按包内类型解析，不能按内建同名字典抢占；来自核心内建包
      // 的容器/迭代器声明（如 `Iter`、`Array`）仍按内建规则解析，
      // 不能被依赖接口中的同名声明抢占。
      let local_visible = surface_alias is None &&
        (self.type_context_package.length() == 0 ||
          self.type_context_package == self.current_package_path)
      let local_named_type = local_visible && (self.struct_ids.get(name) is Some(_) ||
        self.enum_ids.get(name) is Some(_) ||
        self.error_ids.get(name) is Some(_) ||
        self.aliases.get(name) is Some(_))
      let package_type_candidate = self.imported_type_candidate(name, surface_alias)
      let candidate_is_builtin = match package_type_candidate {
        Some(candidate) =>
          @pub.text_starts_with(candidate, "moonbitlang/core/builtin::")
        None => false
      }
      let use_builtin_name = surface_alias is None && !local_named_type &&
        (package_type_candidate is None || candidate_is_builtin)
      if use_builtin_name {
      if name == "空" || name == "单元" || name == "Unit" {
        return @ir.TUnit
      }
      if name == "布尔" || name == "真伪" || name == "Bool" {
        return @ir.TBool
      }
      if name == "字节" || name == "Byte" {
        return @ir.TInt(@ir.I8, @ir.Unsigned)
      }
      if name == "字符" || name == "Char" {
        return @ir.TChar
      }
      if name == "整数" || name == "整数32" || name == "Int" || name == "Int32" {
        return ty_i32()
      }
      if name == "长整数" || name == "整数64" || name == "Int64" {
        return ty_i64()
      }
      if name == "整数8" || name == "Int8" {
        return @ir.TInt(@ir.I8, @ir.Signed)
      }
      if name == "整数16" || name == "Int16" {
        return @ir.TInt(@ir.I16, @ir.Signed)
      }
      if name == "无符号整数8" || name == "UInt8" {
        return @ir.TInt(@ir.I8, @ir.Unsigned)
      }
      if name == "无符号整数16" || name == "UInt16" {
        return @ir.TInt(@ir.I16, @ir.Unsigned)
      }
      if name == "无符号整数32" || name == "UInt" || name == "UInt32" {
        return ty_u32()
      }
      if name == "无符号整数64" || name == "UInt64" {
        return ty_u64()
      }
      if name == "单精度浮点数" || name == "Float" {
        return @ir.TFloat(@ir.F32)
      }
      if name == "双精度浮点数" || name == "数值" || name == "浮点数" || name == "Double" {
        return ty_f64()
      }
      if name == "文本" || name == "字符串" || name == "String" {
        return @ir.TText
      }
      if name == "字节串" || name == "Bytes" {
        return @ir.TBytes
      }
      if name == "文本视图" || name == "StringView" {
        return @ir.TStringView
      }
      if name == "字节视图" || name == "BytesView" {
        return @ir.TBytesView
      }
      if name == "128 位向量" || name == "向量" || name == "V128" {
        return @ir.TVector(@ir.V128Bits)
      }
      if name == "表视图" || name == "只读表视图" || name == "ArrayView" ||
        name == "ReadOnlyArray" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TArrayView(elem, @ir.ViewReadOnly)
      }
      if name == "可变表视图" || name == "可变数组视图" || name == "ArrayViewMut" ||
        name == "MutArrayView" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TArrayView(elem, @ir.ViewMutable)
      }
      if name == "地址" || name == "原始指针" || name == "RawPtr" || name == "Address" {
        return @ir.TRawPtr
      }
      if name == "表" || name == "Array" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TAny }
        return @ir.TArray(elem)
      }
      if name == "定长表" || name == "FixedArray" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TFixedArray(elem, 0)
      }
      if name == "UnsafeMaybeUninit" {
        // 抽象 `priv type UnsafeMaybeUninit[_]`：元素槽包装，IR 里按元素自身类型表示。
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return elem
      }
      if name == "UninitializedArray" || name == "未初始化数组" {
        // 源码里是 `struct UninitializedArray[T](FixedArray[UnsafeMaybeUninit[T]])` 的
        // 单字段新类型，IR 里按定长数组表示（`%fixedarray.make_uninit` 的返回类型）。
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TFixedArray(elem, 0)
      }
      if name == "映射" || name == "Map" {
        match self.lower_map_source_struct(name, args) {
          Some(found) => return found
          None => ()
        }
        let key = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TAny }
        let value = if args.length() > 1 { self.resolve_type(args[1]) } else { @ir.TAny }
        return @ir.TMap(key, value)
      }
      if name == "Iter" || name == "Iterator" {
        if package_type_candidate is None && self.struct_ids.get(name) is None {
          let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
          return self.iter_value_ty(elem)
        }
      }
      if name == "Iter2" || name == "Iterator2" {
        let idx = if args.length() > 0 { self.resolve_type(args[0]) } else { ty_i32() }
        let elem = if args.length() > 1 { self.resolve_type(args[1]) } else { @ir.TRawPtr }
        return self.iter_value_ty(@ir.TTuple([idx, elem]))
      }
      if name == "选项" || name == "Option" {
        let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TAny }
        return @ir.TOption(elem)
      }
      if name == "结果" || name == "Result" {
        let ok = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TErrorResult(ok, [])
      }
      if name == "错误" || name == "Error" {
        return @ir.TError(None)
      }
      if name == "引用" || name == "Ref" {
        let inner = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
        return @ir.TRefCell(inner)
      }
      if name == "任意" || name == "Any" {
        return @ir.TAny
      }
      }
      match self.specialization_types.get(name) {
        Some(ty) => return ty
        None => ()
      }
      if self.generic_params.get(name) is Some(_) {
        return @ir.TRawPtr
      }
      if args.length() == 0 {
        if name == "Debug" {
          return @ir.TRawPtr
        }
        if name == "Logger" && self.string_builder_layout_id().is_valid() {
          // 记录器接口以字符串构建器为具体表示。
          return @ir.TStruct(self.string_builder_layout_id())
        }
        if name == "Hasher" {
          return @ir.TStruct(self.ensure_hasher_layout())
        }
        if name == "SourceLoc" {
          return @ir.TText
        }
      }
      if !local_named_type {
        match package_type_candidate {
          Some(base) => match self.imported_types.get(base) {
            Some(item) => {
              let resolved_args : Array[Ty] = []
              for arg in args {
                resolved_args.push(self.resolve_type(arg))
              }
              match item.kind {
                @sem.TopItemKind::Struct(_) =>
                  return @ir.TStruct(
                    self.ensure_imported_layout(base, resolved_args),
                  )
                @sem.TopItemKind::Enum(_) =>
                  return @ir.TEnum(
                    self.ensure_imported_layout(base, resolved_args),
                  )
                @sem.TopItemKind::ErrorType(_) =>
                  return @ir.TError(Some(
                    self.ensure_imported_layout(base, resolved_args),
                  ))
                @sem.TopItemKind::RefinedType(decl) => {
                  // 细化谓词属于声明包实现，消费包没有可调用的校验函数；
                  // 静态检查已按接口摘要完成，运行时校验无法跨包，明确拒绝。
                  self.report(
                    te.meta,
                    "跨包细化类型“" + decl.name + "”的运行时校验尚未支持",
                  )
                  return self.resolve_type(decl.base_type)
                }
                @sem.TopItemKind::TypeAlias(decl) => {
                  let saved_context = self.type_context_package
                  self.type_context_package = canonical_package_of(base)
                  let ty = self.resolve_type(decl.target)
                  self.type_context_package = saved_context
                  return ty
                }
                _ => ()
              }
            }
            None => ()
          }
          None => ()
        }
        match @sem.resolve_builtin_scalar_type(name) {
          Some(ty) => return self.semantic_ty_to_ir(ty)
          None => ()
        }
        match @sem.resolve_builtin_generic(name) {
          Some(@sem.BuiltinGeneric::ArrayKind) => {
            let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TAny }
            return @ir.TArray(elem)
          }
          Some(@sem.BuiltinGeneric::FixedArrayKind) => {
            let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TAny }
            return @ir.TFixedArray(elem, 0)
          }
          Some(@sem.BuiltinGeneric::ArrayViewKind) => {
            let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TAny }
            return @ir.TArrayView(elem, @ir.ViewReadOnly)
          }
          Some(@sem.BuiltinGeneric::ArrayViewMutKind) => {
            let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TAny }
            return @ir.TArrayView(elem, @ir.ViewMutable)
          }
          Some(@sem.BuiltinGeneric::MapKind) => {
            match self.lower_map_source_struct(name, args) {
              Some(found) => return found
              None => ()
            }
            let key = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TAny }
            let value = if args.length() > 1 { self.resolve_type(args[1]) } else { @ir.TAny }
            return @ir.TMap(key, value)
          }
          Some(@sem.BuiltinGeneric::OptionKind) => {
            let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
            return @ir.TOption(elem)
          }
          Some(@sem.BuiltinGeneric::ResultKind) => {
            let ok = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
            return @ir.TErrorResult(ok, [])
          }
          Some(@sem.BuiltinGeneric::RefKind) => {
            let elem = if args.length() > 0 { self.resolve_type(args[0]) } else { @ir.TRawPtr }
            return @ir.TRefCell(elem)
          }
          None => ()
        }
      }
      if name == "ArrayViewMut" || name == "可变数组视图" || name == "可变表视图" {
        return @ir.TArrayView(@ir.TRawPtr, @ir.ViewMutable)
      }
      match self.specialization_types.get(name) {
        Some(ty) => return ty
        None => ()
      }
      if self.generic_params.get(name) is Some(_) {
        return @ir.TRawPtr
      }
      let resolved_args_pre : Array[Ty] = []
      for arg in args {
        resolved_args_pre.push(self.resolve_type(arg))
      }
      if args.length() > 0 {
        match self.struct_ids.get(name) {
          Some(_) => {
            let spec_id = self.specialize_struct_type(name, resolved_args_pre)
            return @ir.TStruct(spec_id)
          }
          None => ()
        }
        match self.enum_ids.get(name) {
          Some(_) => {
            let spec_id = self.specialize_enum_type(name, resolved_args_pre)
            return @ir.TEnum(spec_id)
          }
          None => ()
        }
      }
      match self.aliases.get(name) {
        Some(target) => return self.resolve_type(target)
        None => ()
      }
      match self.struct_ids.get(name) {
        Some(id) => return @ir.TStruct(id)
        None => ()
      }
      match self.error_ids.get(name) {
        Some(id) => return @ir.TError(Some(id))
        None => ()
      }
      match self.enum_ids.get(name) {
        Some(id) => return @ir.TEnum(id)
        None => ()
      }
      if name == "Logger" && self.string_builder_layout_id().is_valid() {
        return @ir.TStruct(self.string_builder_layout_id())
      }
      if name == "Hasher" {
        return @ir.TStruct(self.ensure_hasher_layout())
      }
      // 前导调试类型：Repr 由 core/debug 提供，未显式导入时按预设布局解析。
      if name == "Repr" {
        return @ir.TEnum(self.ensure_repr_layout())
      }
      if self.trait_names.get(name) is Some(_) {
        return @ir.TRawPtr
      }
      self.report(te.meta, "无法解析类型“" + name + "”。")
      @ir.TRawPtr
    }
    @sem.TypeKind::Tuple(items) => {
      let tys : Array[Ty] = []
      for item in items {
        tys.push(self.resolve_type(item))
      }
      @ir.TTuple(tys)
    }
    @sem.TypeKind::Function(params, ret, effect) => {
      let ps : Array[Ty] = []
      for p in params {
        ps.push(self.resolve_type(p))
      }
      let r = match ret {
        Some(t) => self.resolve_type(t)
        None => @ir.TUnit
      }
      let errors = self.effect_spec_error_ids(effect, te.meta).1
      @ir.TFunc(ps, r, errors)
    }
    @sem.TypeKind::Array(elem) => @ir.TArray(self.resolve_type(elem))
    @sem.TypeKind::FixedArray(elem) => @ir.TFixedArray(self.resolve_type(elem), 0)
    @sem.TypeKind::Map(key, value) => {
      let key_ty = self.resolve_type(key)
      let value_ty = self.resolve_type(value)
      // `Map[K,V]` 的专用类型形态同样优先源码结构体表示。
      match self.lower_map_source_struct_by_args("Map", [key_ty, value_ty]) {
        Some(found) => found
        None => @ir.TMap(key_ty, value_ty)
      }
    }
    @sem.TypeKind::Option(elem) => @ir.TOption(self.resolve_type(elem))
    @sem.TypeKind::Result(ok, err) => @ir.TErrorResult(self.resolve_type(ok), [])
    @sem.TypeKind::Ref(elem) => @ir.TRefCell(self.resolve_type(elem))
    @sem.TypeKind::Unit => @ir.TUnit
    @sem.TypeKind::Infer | @sem.TypeKind::SelfType => @ir.TRawPtr
  }
}

fn LowerCtx::is_error_type_name(self : LowerCtx, name : String) -> Bool {
  match self.error_ids.get(name) {
    Some(_) => true
    None => false
  }
}

fn LowerCtx::semantic_named_id(
  self : LowerCtx,
  id : @sem.NamedTypeId,
) -> @ir.TypeId {
  match self.struct_ids.get(id.name) {
    Some(found) => return found
    None => ()
  }
  match self.struct_ids.get(id.display_name) {
    Some(found) => return found
    None => ()
  }
  match self.enum_ids.get(id.name) {
    Some(found) => return found
    None => ()
  }
  match self.enum_ids.get(id.display_name) {
    Some(found) => return found
    None => ()
  }
  match self.error_ids.get(id.name) {
    Some(found) => return found
    None => ()
  }
  match self.error_ids.get(id.display_name) {
    Some(found) => return found
    None => ()
  }
  @ir.TypeId::from_int(0)
}

fn LowerCtx::local_specialized_base(
  self : LowerCtx,
  id : @sem.NamedTypeId,
) -> String {
  if self.struct_ids.get(id.display_name) is Some(_) ||
    self.enum_ids.get(id.display_name) is Some(_) {
    id.display_name
  } else if self.struct_ids.get(id.name) is Some(_) ||
    self.enum_ids.get(id.name) is Some(_) {
    id.name
  } else {
    ""
  }
}

fn LowerCtx::type_args_concrete(self : LowerCtx, args : Array[Ty]) -> Bool {
  let mut concrete = true
  for arg in args {
    if ty_equal(arg, @ir.TRawPtr) {
      concrete = false
    }
  }
  concrete
}

fn is_builtin_iter(id : @sem.NamedTypeId) -> Bool {
  @sem.is_core_iter_type(id)
}

fn is_builtin_iter2(id : @sem.NamedTypeId) -> Bool {
  id.pkg == "moonbitlang/core/builtin" &&
    (id.name == "Iter2" || id.display_name == "Iter2" ||
      id.name == "Iterator2" || id.display_name == "Iterator2")
}

fn is_builtin_hasher(id : @sem.NamedTypeId) -> Bool {
  @sem.is_core_hasher_type(id)
}

fn is_builtin_string_builder(id : @sem.NamedTypeId) -> Bool {
  @sem.is_core_string_builder_type(id)
}
