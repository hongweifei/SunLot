///|
/// 降级类型布局：类型收集、泛型特化、导入布局与实现类型键。

fn LowerCtx::collect_types(self : LowerCtx, items : Array[@sem.TopItem]) -> Unit {
  // 第一遍：收集类型名称与类型别名。
  let mut next_id = 0
  for item in items {
    match item.kind {
      @sem.TopItemKind::Struct(decl) =>
        // 内建容器名（Array/FixedArray/ArrayView/Map…）在 IR 里是内建表示，
        // 不登记成源码结构体，避免结构体字面量路径拿到源码结构体 id。
        if !lower_is_builtin_container_name(decl.name) {
          self.struct_ids[decl.name] = next_id
          // 分配 id 时即登记所属包：泛型实例名按「包::类型」取实参名，须全局一致。
          self.layout_package[@ir.TypeId::from_int(next_id)] = self.current_package_path
          next_id = next_id + 1
        }
      @sem.TopItemKind::Enum(decl) =>
        // 抽象 `type ArrayView[T]` 等内建视图名会以空枚举形态出现：按内建表示解析，不登记。
        if !lower_is_builtin_container_name(decl.name) {
          self.enum_ids[decl.name] = next_id
          self.layout_package[@ir.TypeId::from_int(next_id)] = self.current_package_path
          next_id = next_id + 1
        }
      @sem.TopItemKind::ErrorType(decl) => {
        self.enum_ids[decl.name] = next_id
        self.error_ids[decl.name] = next_id
        self.layout_package[@ir.TypeId::from_int(next_id)] = self.current_package_path
        next_id = next_id + 1
      }
      @sem.TopItemKind::TypeAlias(decl) =>
        // 内建容器视图名按内建表示解析，不登记成别名。
        if !lower_is_builtin_container_name(decl.name) {
          self.aliases[decl.name] = decl.target
        }
      @sem.TopItemKind::RefinedType(decl) =>
        if !lower_is_builtin_container_name(decl.name) {
          self.aliases[decl.name] = decl.base_type
        }
      @sem.TopItemKind::Using(decl) => {
        let alias_name = match decl.package_alias {
          Some(found) => found
          None => decl.path
        }
        for type_name in decl.types {
          self.aliases[type_name] = {
            kind: @sem.TypeKind::Named(type_name, Some(alias_name), []),
            meta: decl.meta,
          }
        }
      }
      _ => ()
    }
  }
  // 先为本地命名类型预留布局编号，确保字段解析期间生成的导入或特化布局排在本地类型之后。
  for item in items {
    match item.kind {
      @sem.TopItemKind::Struct(decl) => match self.struct_ids.get(decl.name) {
        Some(id) => ignore(self.module.add_type(struct_type_desc(
          self.module.layout, id, decl.name, [], self.current_package_path,
        )))
        None => ()
      }
      @sem.TopItemKind::Enum(decl) => match self.enum_ids.get(decl.name) {
        Some(id) => ignore(self.module.add_type(enum_type_desc(
          self.module.layout, id, decl.name, [], self.current_package_path,
        )))
        None => ()
      }
      @sem.TopItemKind::ErrorType(decl) => match self.error_ids.get(decl.name) {
        Some(id) => ignore(self.module.add_type(error_type_desc(
          self.module.layout, id, decl.name, [], self.current_package_path,
        )))
        None => ()
      }
      _ => ()
    }
  }
  // 第二遍：建立类型描述与字段/构造子表。
  for item in items {
    match item.kind {
      @sem.TopItemKind::Struct(decl) => {
        if lower_is_builtin_container_name(decl.name) {
          continue
        }
        self.struct_decls[decl.name] = decl
        self.generic_params = Map([])
        for param in decl.type_params {
          self.generic_params[param.name] = true
        }
        let id = match self.struct_ids.get(decl.name) {
          Some(v) => v
          None => 0
        }
        let field_names : Array[String] = []
        let field_tys : Array[Ty] = []
        let desc_fields : Array[StructFieldDesc] = []
        for f in decl.fields {
          let ty = self.resolve_type(f.type_expr)
          field_names.push(f.name)
          field_tys.push(ty)
          desc_fields.push({ name: f.name, ty, mutable: f.is_mut })
        }
        self.struct_fields[decl.name] = field_names
        self.struct_field_types[decl.name] = field_tys
        self.module.replace_type(
          id,
          struct_type_desc(
            self.module.layout, id, decl.name, desc_fields,
            self.current_package_path,
          ),
        )
      }
      @sem.TopItemKind::Enum(decl) => {
        if lower_is_builtin_container_name(decl.name) {
          continue
        }
        self.enum_decls[decl.name] = decl
        self.generic_params = Map([])
        for param in decl.type_params {
          self.generic_params[param.name] = true
        }
        let id = match self.enum_ids.get(decl.name) {
          Some(v) => v
          None => 0
        }
        let case_descs : Array[EnumCaseDesc] = []
        let variant_names : Array[String] = []
        let variant_tags : Array[Int] = []
        for i in 0..<decl.variants.length() {
          let variant = decl.variants[i]
          let payload_types : Array[Ty] = []
          let field_names : Array[String] = []
          match variant.payload {
            @sem.EnumPayload::Unit => ()
            @sem.EnumPayload::Tuple(types) => {
              for t in types {
                payload_types.push(self.resolve_type(t))
              }
            }
            @sem.EnumPayload::Record(fields) => {
              for f in fields {
                payload_types.push(self.resolve_type(f.type_expr))
                field_names.push(f.name)
              }
            }
          }
          case_descs.push({ name: variant.name, tag: i, payload: payload_types })
          self.enum_payload_types[variant.name] = payload_types
          self.enum_payload_types_by_owner[
            self.current_package_path + "::" + decl.name + "::" + variant.name
          ] = payload_types
          self.specialized_enum_payload_types[decl.name + "::" + variant.name] =
            payload_types
          self.variant_fields_by_type[decl.name + "::" + variant.name] = field_names
          variant_names.push(variant.name)
          variant_tags.push(i)
          self.ctor_owner[variant.name] = id
          self.ctor_tag[variant.name] = i
          self.ctor_fields[variant.name] = field_names
          self.enum_variant_owner[variant.name] = id
          self.enum_variant_tags[variant.name] = i
          self.enum_variant_fields[variant.name] = field_names
        }
        self.enum_variants[decl.name] = variant_names
        self.module.replace_type(
          id,
          enum_type_desc(
            self.module.layout, id, decl.name, case_descs,
            self.current_package_path,
          ),
        )
      }
      @sem.TopItemKind::ErrorType(decl) => {
        self.enum_decls[decl.name] = decl
        self.generic_params = Map([])
        for param in decl.type_params {
          self.generic_params[param.name] = true
        }
        let id = match self.error_ids.get(decl.name) {
          Some(v) => v
          None => 0
        }
        let variant_names : Array[String] = []
        let case_descs : Array[EnumCaseDesc] = []
        for i in 0..<decl.variants.length() {
          let variant = decl.variants[i]
          let payload_types : Array[Ty] = []
          let field_names : Array[String] = []
          match variant.payload {
            @sem.EnumPayload::Unit => ()
            @sem.EnumPayload::Tuple(types) => {
              for t in types {
                payload_types.push(self.resolve_type(t))
              }
            }
            @sem.EnumPayload::Record(fields) => {
              for f in fields {
                payload_types.push(self.resolve_type(f.type_expr))
                field_names.push(f.name)
              }
            }
          }
          case_descs.push({
            name: variant.name,
            tag: i,
            payload: payload_types.copy(),
          })
          self.enum_payload_types[variant.name] = payload_types
          self.enum_payload_types_by_owner[
            self.current_package_path + "::" + decl.name + "::" + variant.name
          ] = payload_types
          self.specialized_enum_payload_types[decl.name + "::" + variant.name] =
            payload_types
          self.variant_fields_by_type[decl.name + "::" + variant.name] = field_names
          variant_names.push(variant.name)
          self.ctor_owner[variant.name] = id
          self.ctor_tag[variant.name] = i
          self.ctor_fields[variant.name] = field_names
          self.enum_variant_owner[variant.name] = id
          self.enum_variant_tags[variant.name] = i
          self.enum_variant_fields[variant.name] = field_names
        }
        self.enum_variants[decl.name] = variant_names
        self.module.replace_type(
          id,
          error_type_desc(
            self.module.layout, id, decl.name, case_descs,
            self.current_package_path,
          ),
        )
      }
      _ => ()
    }
  }
}

fn LowerCtx::canonical_generic_base(self : LowerCtx, base : String) -> String {
  if base.contains("::") {
    return base
  }
  // 短名统一成已登记的全名（包路径::类型名），让不同写法落到同一个泛型实例键。
  let suffix = "::" + base
  let mut found = ""
  for key in self.struct_ids.keys() {
    if found.length() == 0 && @pub.text_ends_with(key, suffix) &&
      self.struct_decls.get(key) is Some(_) {
      found = key
    }
  }
  if found.length() == 0 {
    for key in self.enum_ids.keys() {
      if found.length() == 0 && @pub.text_ends_with(key, suffix) &&
        self.enum_decls.get(key) is Some(_) {
        found = key
      }
    }
  }
  if found.length() == 0 {
    // 导入类型键（`包路径::类型名`）兜底：让短名与导入键落到同一实例键，
    // 避免同一结构体在 `specialize_struct_type` 与 `ensure_imported_layout`
    // 两处得到不同布局编号。
    for key in self.imported_types.keys() {
      if found.length() == 0 && @pub.text_ends_with(key, suffix) {
        found = key
      }
    }
  }
  if found.length() > 0 {
    found
  } else {
    base
  }
}

///|
/// 记录布局创建时的所属包：优先布局基名里的包路径，其次类型上下文包，最后当前包。
fn LowerCtx::record_layout_package(self : LowerCtx, id : @ir.TypeId, base : String) -> Unit {
  let from_base = canonical_package_of(base)
  let package = if from_base.length() > 0 {
    from_base
  } else if self.type_context_package.length() > 0 {
    self.type_context_package
  } else {
    self.current_package_path
  }
  self.layout_package[id] = package
}

///|
/// 泛型实例名用的结构体/枚举名：优先特化基名（`包::类型`），否则取布局创建包 +
/// 布局名，使本包名（`Repr`）与导入名（`包::Repr`）归一。
fn LowerCtx::type_arg_key_name(self : LowerCtx, id : @ir.TypeId) -> String {
  match self.specialized_type_base.get(id) {
    Some(base) if base.length() > 0 => base
    _ => {
      let name = self.layout_type_name(id)
      if name.contains("::") {
        name
      } else {
        let source = match self.layout_package.get(id) {
          Some(package) if package.length() > 0 => package
          _ => match self.module.find_type(id) {
            Some(desc) => desc.module_source
            None => ""
          }
        }
        // `layout_package`/`module_source` 存放的是包路径；兼容历史写入的
        // 「包::类型」写法，统一归一成包路径后再拼布局名。
        let package = if source.contains("::") {
          canonical_package_of(source)
        } else {
          source
        }
        if package.length() > 0 {
          package + "::" + name
        } else {
          name
        }
      }
    }
  }
}

///|
/// 泛型实例名与实例键使用的类型名：`结构体#N`/`枚举#N` 换成布局名，
/// 避免同一实例因内层类型编号不同而得到不同的键或名字。
fn LowerCtx::spec_arg_name(self : LowerCtx, ty : Ty) -> String {
  match ty {
    @ir.TStruct(id) => self.type_arg_key_name(id)
    @ir.TEnum(id) => self.type_arg_key_name(id)
    @ir.TOption(inner) => "可选[" + self.spec_arg_name(inner) + "]"
    @ir.TArray(inner) => "数组[" + self.spec_arg_name(inner) + "]"
    @ir.TFixedArray(inner, _) => "定长数组[" + self.spec_arg_name(inner) + ",0]"
    @ir.TArrayView(inner, _) => "表视图[" + self.spec_arg_name(inner) + "]"
    @ir.TRefCell(inner) => "引用单元[" + self.spec_arg_name(inner) + "]"
    @ir.TErrorResult(ok, _) => "错误结果[" + self.spec_arg_name(ok) + "]"
    @ir.TTuple(items) => {
      let mut text = "元组["
      for i in 0..<items.length() {
        if i > 0 {
          text = text + ","
        }
        text = text + self.spec_arg_name(items[i])
      }
      text + "]"
    }
    _ => ty_name(ty)
  }
}

/// 泛型实例键的唯一构造点：规范名（包路径::类型名）+ 类型实参名。
fn LowerCtx::spec_type_args_key(self : LowerCtx, base : String, args : Array[Ty]) -> String {
  let key = StringBuilder::new()
  key.write_string(self.canonical_generic_base(base))
  for ty in args {
    key.write_string("|")
    key.write_string(self.spec_arg_name(ty))
  }
  key.to_string()
}

fn LowerCtx::spec_type_name(self : LowerCtx, base : String, args : Array[Ty]) -> String {
  let name = StringBuilder::new()
  name.write_string(base)
  name.write_string("<")
  for i in 0..<args.length() {
    if i > 0 {
      name.write_string(",")
    }
    name.write_string(self.spec_arg_name(args[i]))
  }
  name.write_string(">")
  name.to_string()
}

///|
/// 为泛型结构体生成具体字段布局与类型描述。
fn LowerCtx::specialize_struct_type(
  self : LowerCtx,
  base : String,
  args : Array[Ty],
) -> @ir.TypeId {
  let key = self.spec_type_args_key(base, args)
  match self.specialized_structs.get(key) {
    Some(id) => return id
    None => ()
  }
  let base_id = match self.struct_ids.get(base) {
    Some(id) => id
    None => return @ir.TypeId::from_int(0)
  }
  let decl = match self.struct_decls.get(base) {
    Some(found) => found
    None => return base_id
  }
  if decl.type_params.length() != args.length() {
    return base_id
  }
  let id = self.next_layout_type_id()
  let spec_name = self.spec_type_name(base, args)
  // 先登记占位和缓存，避免字段中的嵌套泛型实例抢占同一编号或递归重复特化。
  self.struct_ids[spec_name] = id
  self.specialized_structs[key] = id
  self.record_layout_package(id, base)
  self.specialized_type_base[id] = base
  self.specialized_type_args[id] = args
  let base_short = last_type_name_segment(base)
  if (base_short == "Iter" || base_short == "Iterator" ||
    base_short == "MutIterator") && args.length() > 0 {
    // `Iter[E]` 的元素类型登记（不管该特化是从 `iter_value_ty` 还是类型解析创建的）。
    self.iter_struct_elems[id] = args[0]
  }
  ignore(self.module.add_type(struct_type_desc(
    self.module.layout, id, spec_name, [], "",
  )))
  let saved = self.specialization_types
  let mapping : Map[String, Ty] = Map([])
  for i in 0..<decl.type_params.length() {
    mapping[decl.type_params[i].name] = args[i]
  }
  self.specialization_types = mapping
  let field_names : Array[String] = []
  let field_tys : Array[Ty] = []
  let desc_fields : Array[StructFieldDesc] = []
  for field in decl.fields {
    let ty = self.resolve_type(field.type_expr)
    field_names.push(field.name)
    field_tys.push(ty)
    desc_fields.push({ name: field.name, ty, mutable: field.is_mut })
  }
  self.specialization_types = saved
  self.struct_fields[spec_name] = field_names
  self.struct_field_types[spec_name] = field_tys
  self.module.replace_type(
    id,
    struct_type_desc(self.module.layout, id, spec_name, desc_fields, ""),
  )
  id
}

///|
/// 为泛型枚举生成具体载荷布局与类型描述。
fn LowerCtx::specialize_enum_type(
  self : LowerCtx,
  base : String,
  args : Array[Ty],
) -> @ir.TypeId {
  let key = self.spec_type_args_key(base, args)
  match self.specialized_enums.get(key) {
    Some(id) => return id
    None => ()
  }
  let base_id = match self.enum_ids.get(base) {
    Some(id) => id
    None => return @ir.TypeId::from_int(0)
  }
  let decl = match self.enum_decls.get(base) {
    Some(found) => found
    None => return base_id
  }
  if decl.type_params.length() != args.length() {
    return base_id
  }
  let id = self.next_layout_type_id()
  let spec_name = self.spec_type_name(base, args)
  // 先登记占位和缓存，避免载荷中的嵌套泛型实例抢占同一编号或递归重复特化。
  self.enum_ids[spec_name] = id
  if decl.is_error {
    self.error_ids[spec_name] = id
  }
  self.specialized_enums[key] = id
  self.record_layout_package(id, base)
  self.specialized_type_base[id] = base
  self.specialized_type_args[id] = args
  if decl.is_error {
    ignore(self.module.add_type(error_type_desc(
      self.module.layout, id, spec_name, [], "",
    )))
  } else {
    ignore(self.module.add_type(enum_type_desc(
      self.module.layout, id, spec_name, [], "",
    )))
  }
  let saved = self.specialization_types
  let mapping : Map[String, Ty] = Map([])
  for i in 0..<decl.type_params.length() {
    mapping[decl.type_params[i].name] = args[i]
  }
  self.specialization_types = mapping
  let case_descs : Array[EnumCaseDesc] = []
  let variant_names : Array[String] = []
  for i in 0..<decl.variants.length() {
    let variant = decl.variants[i]
    let payload_types : Array[Ty] = []
    let field_names : Array[String] = []
    match variant.payload {
      @sem.EnumPayload::Unit => ()
      @sem.EnumPayload::Tuple(types) => for item in types {
        payload_types.push(self.resolve_type(item))
      }
      @sem.EnumPayload::Record(fields) => for field in fields {
        payload_types.push(self.resolve_type(field.type_expr))
        field_names.push(field.name)
      }
    }
    variant_names.push(variant.name)
    self.specialized_enum_payload_types[spec_name + "::" + variant.name] = payload_types
    self.variant_fields_by_type[spec_name + "::" + variant.name] = field_names
    case_descs.push({ name: variant.name, tag: i, payload: payload_types })
  }
  self.specialization_types = saved
  self.enum_variants[spec_name] = variant_names
  if decl.is_error {
    self.module.replace_type(
      id,
      error_type_desc(self.module.layout, id, spec_name, case_descs, ""),
    )
  } else {
    self.module.replace_type(
      id,
      enum_type_desc(self.module.layout, id, spec_name, case_descs, ""),
    )
  }
  id
}

fn canonical_package_of(base : String) -> String {
  let chars = base.to_array()
  let mut cut = -1
  let mut i = chars.length() - 2
  while i >= 0 {
    if chars[i] == ':' && chars[i + 1] == ':' {
      cut = i
      break
    }
    i = i - 1
  }
  if cut < 0 {
    ""
  } else {
    String::from_array(chars[0:cut])
  }
}

///|
/// 为跨包导入的结构体或枚举生成共享规范布局。
///|
/// 分配下一个类型布局编号：按现有最大编号递增，避免从 0 起跳时与
/// 已分配的布局编号冲突（例如导入布局延迟创建）。
fn LowerCtx::next_layout_type_id(self : LowerCtx) -> @ir.TypeId {
  // 零号类型编号保留给错误哨兵；首个导入/特化布局从 1 开始。
  let mut next_id = 1
  for desc in self.module.types {
    if desc.id.to_int() >= next_id {
      next_id = desc.id.to_int() + 1
    }
  }
  @ir.TypeId::from_int(next_id)
}

fn LowerCtx::ensure_imported_layout(
  self : LowerCtx,
  base : String,
  args : Array[Ty],
) -> @ir.TypeId {
  let item = match self.imported_types.get(base) {
    Some(found) => found
    None => {
      self.diagnostics.push(lower_diag(
        "<类型布局>", 1, 1, "未找到导入类型“" + base + "”的声明。",
      ))
      return @ir.TypeId::from_int(0)
    }
  }
  match item.kind {
    @sem.TopItemKind::Struct(decl) => {
      let key = self.spec_type_args_key(base, args)
      match self.specialized_structs.get(key) {
        Some(id) => return id
        None => ()
      }
      if decl.type_params.length() != args.length() {
        self.diagnostics.push(lower_diag(
          "<类型布局>", 1, 1,
          "导入结构体“" + base + "”需要 " +
          decl.type_params.length().to_string() + " 个类型实参，实际为 " +
          args.length().to_string() + " 个。",
        ))
        return @ir.TypeId::from_int(0)
      }
      let spec_name = if args.length() > 0 {
        self.spec_type_name(base, args)
      } else {
        base
      }
      // 环境中已有同名结构布局（随源码或摘要登记）时直接复用，避免同名字类型重复分配编号。
      match self.struct_ids.get(spec_name) {
        Some(existing) => if existing.is_valid() &&
          (match self.module.find_type(existing) {
            Some(desc) => desc.name == spec_name
            None => false
          }) {
          self.specialized_structs[key] = existing
          self.struct_decls[base] = decl
          return existing
        }
        None => ()
      }
      let id = self.next_layout_type_id()
      let saved_spec = self.specialization_types
      let saved_pkg = self.type_context_package
      let mapping : Map[String, Ty] = Map([])
      for i in 0..<decl.type_params.length() {
        mapping[decl.type_params[i].name] = args[i]
      }
      self.specialization_types = mapping
      self.type_context_package = canonical_package_of(base)
      self.struct_decls[base] = decl
      self.struct_ids[spec_name] = id
      self.specialized_structs[key] = id
      self.record_layout_package(id, base)
      self.specialized_type_base[id] = base
      self.specialized_type_args[id] = args
      ignore(self.module.add_type(struct_type_desc(
        self.module.layout, id, spec_name, [], canonical_package_of(base),
      )))
      let field_names : Array[String] = []
      let field_tys : Array[Ty] = []
      let desc_fields : Array[StructFieldDesc] = []
      for field in decl.fields {
        let ty = self.resolve_type(field.type_expr)
        field_names.push(field.name)
        field_tys.push(ty)
        desc_fields.push({ name: field.name, ty, mutable: field.is_mut })
      }
      self.specialization_types = saved_spec
      self.type_context_package = saved_pkg
      self.struct_fields[spec_name] = field_names
      self.struct_field_types[spec_name] = field_tys
      self.module.replace_type(
        id,
        struct_type_desc(
          self.module.layout, id, spec_name, desc_fields, canonical_package_of(base),
        ),
      )
      id
    }
    @sem.TopItemKind::Enum(decl) => {
      let key = self.spec_type_args_key(base, args)
      match self.specialized_enums.get(key) {
        Some(id) => return id
        None => ()
      }
      if decl.type_params.length() != args.length() {
        self.diagnostics.push(lower_diag(
          "<类型布局>", 1, 1,
          "导入枚举“" + base + "”需要 " +
          decl.type_params.length().to_string() + " 个类型实参，实际为 " +
          args.length().to_string() + " 个。",
        ))
        return 0
      }
      let id = self.next_layout_type_id().to_int()
      let spec_name = if args.length() > 0 {
        self.spec_type_name(base, args)
      } else {
        base
      }
      let saved_spec = self.specialization_types
      let saved_pkg = self.type_context_package
      let mapping : Map[String, Ty] = Map([])
      for i in 0..<decl.type_params.length() {
        mapping[decl.type_params[i].name] = args[i]
      }
      self.specialization_types = mapping
      self.type_context_package = canonical_package_of(base)
      self.enum_decls[base] = decl
      self.enum_ids[spec_name] = id
      self.specialized_enums[key] = id
      self.record_layout_package(id, base)
      self.specialized_type_base[id] = base
      self.specialized_type_args[id] = args
      ignore(self.module.add_type(enum_type_desc(
        self.module.layout, id, spec_name, [], canonical_package_of(base),
      )))
      let case_descs : Array[EnumCaseDesc] = []
      let variant_names : Array[String] = []
      for i in 0..<decl.variants.length() {
        let variant = decl.variants[i]
        let payload_types : Array[Ty] = []
        let field_names : Array[String] = []
        match variant.payload {
          @sem.EnumPayload::Unit => ()
          @sem.EnumPayload::Tuple(types) => for item in types {
            payload_types.push(self.resolve_type(item))
          }
          @sem.EnumPayload::Record(fields) => for field in fields {
            payload_types.push(self.resolve_type(field.type_expr))
            field_names.push(field.name)
          }
        }
        variant_names.push(variant.name)
        self.specialized_enum_payload_types[spec_name + "::" + variant.name] = payload_types
        self.variant_fields_by_type[spec_name + "::" + variant.name] = field_names
        self.enum_payload_types[variant.name] = payload_types
        self.ctor_owner[variant.name] = id
        self.ctor_tag[variant.name] = i
        self.ctor_fields[variant.name] = field_names
        self.enum_variant_owner[variant.name] = id
        self.enum_variant_tags[variant.name] = i
        self.enum_variant_fields[variant.name] = field_names
        case_descs.push({ name: variant.name, tag: i, payload: payload_types })
      }
      self.specialization_types = saved_spec
      self.type_context_package = saved_pkg
      self.enum_variants[spec_name] = variant_names
      self.module.replace_type(
        id,
        enum_type_desc(
          self.module.layout, id, spec_name, case_descs, canonical_package_of(base),
        ),
      )
      id
    }
    @sem.TopItemKind::ErrorType(decl) => {
      let key = self.spec_type_args_key(base, args)
      match self.specialized_enums.get(key) {
        Some(id) => return id
        None => ()
      }
      if decl.type_params.length() != args.length() {
        self.diagnostics.push(lower_diag(
          "<类型布局>", 1, 1,
          "导入错误类型“" + base + "”需要 " +
          decl.type_params.length().to_string() + " 个类型实参，实际为 " +
          args.length().to_string() + " 个。",
        ))
        return 0
      }
      let id = self.next_layout_type_id().to_int()
      let spec_name = if args.length() > 0 {
        self.spec_type_name(base, args)
      } else {
        base
      }
      let saved_spec = self.specialization_types
      let saved_pkg = self.type_context_package
      let mapping : Map[String, Ty] = Map([])
      for i in 0..<decl.type_params.length() {
        mapping[decl.type_params[i].name] = args[i]
      }
      self.specialization_types = mapping
      self.type_context_package = canonical_package_of(base)
      self.enum_decls[base] = decl
      self.enum_ids[spec_name] = id
      self.error_ids[spec_name] = id
      self.specialized_enums[key] = id
      self.record_layout_package(id, base)
      self.specialized_type_base[id] = base
      self.specialized_type_args[id] = args
      // 先占位登记，避免解析载荷时递归导入的其他类型抢占同一编号。
      ignore(self.module.add_type(
        error_type_desc(self.module.layout, id, spec_name, [], canonical_package_of(base)),
      ))
      let variant_names : Array[String] = []
      let error_case_descs : Array[EnumCaseDesc] = []
      for i in 0..<decl.variants.length() {
        let variant = decl.variants[i]
        let payload_types : Array[Ty] = []
        let field_names : Array[String] = []
        match variant.payload {
          @sem.EnumPayload::Unit => ()
          @sem.EnumPayload::Tuple(types) => for item in types {
            payload_types.push(self.resolve_type(item))
          }
          @sem.EnumPayload::Record(fields) => for field in fields {
            payload_types.push(self.resolve_type(field.type_expr))
            field_names.push(field.name)
          }
        }
        error_case_descs.push({
          name: variant.name,
          tag: i,
          payload: payload_types.copy(),
        })
        variant_names.push(variant.name)
        self.specialized_enum_payload_types[spec_name + "::" + variant.name] =
          payload_types
        self.variant_fields_by_type[spec_name + "::" + variant.name] = field_names
        self.enum_payload_types[variant.name] = payload_types
        self.ctor_owner[variant.name] = id
        self.ctor_tag[variant.name] = i
        self.ctor_fields[variant.name] = field_names
        self.enum_variant_owner[variant.name] = id
        self.enum_variant_tags[variant.name] = i
        self.enum_variant_fields[variant.name] = field_names
      }
      self.specialization_types = saved_spec
      self.type_context_package = saved_pkg
      self.enum_variants[spec_name] = variant_names
      self.module.replace_type(
        id,
        error_type_desc(
          self.module.layout,
          id,
          spec_name,
          error_case_descs,
          canonical_package_of(base),
        ),
      )
      let short_name = match last_segment_after_slash(base) {
        Some(found) => found
        None => base
      }
      if self.enum_ids.get(short_name) is None && self.error_ids.get(short_name) is None {
        self.enum_ids[short_name] = id
        self.error_ids[short_name] = id
      }
      // 导入枚举的命名变体无需按短名覆盖全局构造子表，仅在布局名与短名处登记变体以便模式解析。
      if self.enum_variants.get(short_name) is None {
        self.enum_variants[short_name] = variant_names
      }
      id
    }
    _ => 0
  }
}

fn last_segment_after_slash(name : String) -> String? {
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
    Some(String::from_array(chars[(cut + 2):chars.length()]))
  } else {
    None
  }
}

fn LowerCtx::imported_base_for_semantic(
  self : LowerCtx,
  id : @sem.NamedTypeId,
) -> String? {
  if id.pkg == self.current_package_path {
    return None
  }
  let canonical = id.pkg + "::" + id.display_name
  if self.imported_types.get(canonical) is Some(_) {
    Some(canonical)
  } else {
    let mapped = id.pkg + "::" + id.name
    if mapped != canonical && self.imported_types.get(mapped) is Some(_) {
      Some(mapped)
    } else {
      None
    }
  }
}

fn LowerCtx::layout_type_name(self : LowerCtx, id : @ir.TypeId) -> String {
  match self.module.find_type(id) {
    Some(desc) => desc.name
    None => ""
  }
}

fn LowerCtx::variant_names_for(self : LowerCtx, id : @ir.TypeId) -> Array[String] {
  let name = self.layout_type_name(id)
  match self.enum_variants.get(name) {
    Some(found) => found
    None => match self.enum_variants.get(self.enum_name_of(id)) {
      Some(found) => found
      None => []
    }
  }
}

fn LowerCtx::variant_fields_for(
  self : LowerCtx,
  id : @ir.TypeId,
  variant : String,
) -> Array[String] {
  let name = self.layout_type_name(id)
  match self.variant_fields_by_type.get(name + "::" + variant) {
    Some(found) => found
    None => match self.ctor_fields.get(variant) {
      Some(found) => found
      None => []
    }
  }
}

fn LowerCtx::enum_payload_types_for(
  self : LowerCtx,
  id : @ir.TypeId,
  variant : String,
) -> Array[Ty] {
  let name = self.layout_type_name(id)
  match self.specialized_enum_payload_types.get(name + "::" + variant) {
    Some(types) => types
    None => match self.enum_payload_types.get(variant) {
      Some(types) => types
      None => []
    }
  }
}

fn LowerCtx::generic_type_origin(
  self : LowerCtx,
  ty : Ty,
) -> (String, Array[Ty])? {
  match ty {
    @ir.TStruct(id) | @ir.TEnum(id) =>
      match self.specialized_type_base.get(id) {
        Some(base) => match self.specialized_type_args.get(id) {
          Some(args) => Some((base, args))
          None => None
        }
        None => None
      }
    @ir.TTuple(items) => Some(("Tuple" + items.length().to_string(), items))
    _ => None
  }
}


///|
/// 把类型表达式中的 Self 替换为实现目标类型。
fn lower_subst_self_type(
  te : @sem.TypeExpr,
  self_te : @sem.TypeExpr,
) -> @sem.TypeExpr {
  let recurse = fn(inner : @sem.TypeExpr) -> @sem.TypeExpr {
    lower_subst_self_type(inner, self_te)
  }
  match te.kind {
    @sem.TypeKind::SelfType => self_te
    @sem.TypeKind::Named(name, alias, args) => {
      let mapped : Array[@sem.TypeExpr] = []
      for arg in args {
        mapped.push(recurse(arg))
      }
      { ..te, kind: @sem.TypeKind::Named(name, alias, mapped) }
    }
    @sem.TypeKind::Tuple(items) => {
      let mapped : Array[@sem.TypeExpr] = []
      for item in items {
        mapped.push(recurse(item))
      }
      { ..te, kind: @sem.TypeKind::Tuple(mapped) }
    }
    @sem.TypeKind::Array(elem) =>
      { ..te, kind: @sem.TypeKind::Array(recurse(elem)) }
    @sem.TypeKind::FixedArray(elem) =>
      { ..te, kind: @sem.TypeKind::FixedArray(recurse(elem)) }
    @sem.TypeKind::Map(key, value) =>
      { ..te, kind: @sem.TypeKind::Map(recurse(key), recurse(value)) }
    @sem.TypeKind::Option(elem) =>
      { ..te, kind: @sem.TypeKind::Option(recurse(elem)) }
    @sem.TypeKind::Result(ok, err) =>
      { ..te, kind: @sem.TypeKind::Result(recurse(ok), recurse(err)) }
    @sem.TypeKind::Ref(elem) =>
      { ..te, kind: @sem.TypeKind::Ref(recurse(elem)) }
    @sem.TypeKind::Function(params, ret, effect) => {
      let mapped : Array[@sem.TypeExpr] = []
      for param in params {
        mapped.push(recurse(param))
      }
      let mapped_ret : @sem.TypeExpr? = match ret {
        Some(found) => Some(recurse(found))
        None => None
      }
      { ..te, kind: @sem.TypeKind::Function(mapped, mapped_ret, effect) }
    }
    _ => te
  }
}

///|
/// 把声明参数与返回类型中的 Self 替换为具体类型。
fn lower_bind_impl_self(
  decl : @sem.FunctionDecl,
  self_te : @sem.TypeExpr,
) -> @sem.FunctionDecl {
  let params : Array[@sem.Param] = []
  for index in 0..<decl.params.length() {
    let param = decl.params[index]
    let type_expr : @sem.TypeExpr? = match param.type_expr {
      Some(found) => Some(lower_subst_self_type(found, self_te))
      None => if index == 0 && param.name == "self" {
        Some(self_te)
      } else {
        None
      }
    }
    params.push({ ..param, type_expr })
  }
  let return_type : @sem.TypeExpr? = match decl.return_type {
    Some(found) => Some(lower_subst_self_type(found, self_te))
    None => None
  }
  { ..decl, params, return_type }
}

///|
/// 取实现目标类型在降级层的类型键。
fn lower_impl_type_key(type_expr : @sem.TypeExpr) -> String {
  match type_expr.kind {
    @sem.TypeKind::Named(name, _, _) => name
    @sem.TypeKind::Array(_) => "Array"
    @sem.TypeKind::FixedArray(_) => "FixedArray"
    @sem.TypeKind::Map(_, _) => "Map"
    @sem.TypeKind::Option(_) => "Option"
    @sem.TypeKind::Result(_, _) => "Result"
    @sem.TypeKind::Tuple(_) => "Tuple"
    @sem.TypeKind::Function(_, _, _) => "Function"
    @sem.TypeKind::SelfType => "Self"
    _ => "Any"
  }
}

///|
/// 取中间表示类型在降级层的类型键。
fn LowerCtx::lower_value_type_key(self : LowerCtx, ty : Ty) -> String {
  match ty {
    @ir.TStruct(id) => self.struct_name_of(id)
    @ir.TEnum(id) => self.enum_name_of(id)
    @ir.TBool => "Bool"
    @ir.TChar => "Char"
    @ir.TText => "String"
    @ir.TBytes => "Bytes"
    @ir.TVector(_) => "V128"
    @ir.TStringView => "StringView"
    @ir.TBytesView => "BytesView"
    @ir.TArrayView(_, _) => "ArrayView"
    @ir.TOption(_) => "Option"
    @ir.TRefCell(_) => "Ref"
    @ir.TInt(@ir.I8, @ir.Signed) => "Int8"
    @ir.TInt(@ir.I16, @ir.Signed) => "Int16"
    @ir.TInt(@ir.I32, @ir.Signed) => "Int"
    @ir.TInt(@ir.I64, @ir.Signed) => "Int64"
    @ir.TInt(@ir.I8, @ir.Unsigned) => "Byte"
    @ir.TInt(@ir.I16, @ir.Unsigned) => "UInt16"
    @ir.TInt(@ir.I32, @ir.Unsigned) => "UInt"
    @ir.TInt(@ir.I64, @ir.Unsigned) => "UInt64"
    @ir.TFloat(@ir.F32) => "Float"
    @ir.TFloat(@ir.F64) => "Double"
    @ir.TUnit => "Unit"
    @ir.TError(_) => "Error"
    _ => ty_name(ty)
  }
}

fn lower_is_builtin_container_name(name : String) -> Bool {
  match name {
    "Array" | "表" | "FixedArray" | "定长表" | "UninitializedArray" |
    "Iter2" | "Iterator2" | "UnsafeMaybeUninit" |
    "未初始化数组" | "ArrayView" | "ReadOnlyArray" |
    "只读表视图" | "ArrayViewMut" | "MutArrayView" | "可变表视图" | "可变数组视图" |
    "Map" | "映射" => true
    _ => false
  }
}
