///|
/// 类型声明登记：记录、枚举与类型别名声明检查。

///|
/// 检查并登记记录类型定义。
///|
/// 按源码记录声明构造布局信息（不登记符号表）。
fn Checker::struct_layout_of(
  self : Checker,
  pkg : String,
  decl : @ast.StructDecl,
) -> StructInfo raise SemanticError {
  let id : NamedTypeId = {
    pkg: pkg,
    name: map_type_name(decl.name),
    display_name: decl.name,
  }
  let saved_type_params = self.current_type_params
  let type_param_names = self.enter_type_params(decl.type_params)
  let fields : Array[FieldInfo] = []
  for field in decl.fields {
    for existing in fields {
      if existing.name == field.name {
        raise SemanticError(
          meta_diagnostic(
            field.meta, SE_DUPLICATE_DEFINITION,
            "记录“" + decl.name + "”重复声明字段“" + field.name + "”",
          ),
        )
      }
    }
    let field_ty = self.resolve_type_expr(field.type_expr, false)
    fields.push({
      name: field.name,
      ty: field_ty,
      mutable: field.is_mut,
      visibility: field.visibility,
      meta: field.meta,
    })
  }
  self.restore_type_params(saved_type_params)
  {
    id: id,
    fields: fields,
    visibility: decl.visibility,
    type_params: type_param_names,
    derives: decl.derives,
    meta: decl.meta,
  }
}

///|
/// 检查并登记记录类型定义。
fn Checker::register_struct_info(
  self : Checker,
  pkg : String,
  decl : @ast.StructDecl,
) -> Unit raise SemanticError {
  let info = self.struct_layout_of(pkg, decl)
  self.structs[info.id.key()] = info
  self.result_types[info.id.key()] = info.id
}

///|
/// 取内建映射类型的源码布局：名称解析仍走内建规则，这里只提供字段布局。
/// 当前包源码未声明该类型时返回无值。
fn Checker::source_builtin_struct_layout(
  self : Checker,
  name : String,
) -> StructInfo? raise SemanticError {
  match self.source_struct_layouts.get(name) {
    Some(found) => return Some(found)
    None => ()
  }
  let node = match self.source_package_nodes.get(self.current_pkg) {
    Some(found) => found
    None => match self.package_nodes.get(self.current_pkg) {
      Some(fallback) => fallback
      None => return None
    }
  }
  for item in node.items {
    match item.kind {
      @ast.TopItemKind::Struct(decl) => if map_type_name(decl.name) == name {
        let info = self.struct_layout_of(self.current_pkg, decl)
        self.source_struct_layouts[name] = info
        return Some(info)
      }
      _ => ()
    }
  }
  None
}

///|
/// 判断类型是否为接口摘要里的抽象核心类型（`Iter`、`StringBuilder`、`Hasher` 等）。
/// 这类类型只有源码结构体提供字段布局。
fn is_abstract_core_type(ty : Type) -> Bool {
  match ty {
    Enum(id) | EnumInst(id, _) | Struct(id) | StructInst(id, _) =>
      abstract_core_type_of_source_name(id, []) is Some(_)
    _ => false
  }
}

///|
/// 取内建容器类型在源码中的结构体布局：名称解析仍走内建规则，这里只提供字段布局。
fn Checker::builtin_source_layout(
  self : Checker,
  ty : Type,
) -> StructInfo? raise SemanticError {
  for name in builtin_type_source_names(ty) {
    match self.source_builtin_struct_layout(name) {
      Some(found) => return Some(found)
      None => ()
    }
  }
  None
}

///|
/// 按本包源码结构体布局解析内建映射类型的字段读取。
fn Checker::layout_field_read(
  self : Checker,
  object_ty : Type,
  member : @ast.MemberExpr,
  effects : Array[ErrorEffect],
) -> ExprInfo? raise SemanticError {
  self.layout_field_read_named(object_ty, member.member_name, effects)
}

///|
/// 按名取抽象核心类型的源码布局字段（供方法调用分派前的字段判定使用）。
fn Checker::layout_field_read_named(
  self : Checker,
  object_ty : Type,
  field_name : String,
  effects : Array[ErrorEffect],
) -> ExprInfo? raise SemanticError {
  // 只对摘要里的抽象核心类型（`Iter`、`StringBuilder`、`Hasher`）走源码布局：
  // 其余类型（如 `Ref`）的字段已由常规结构体登记提供，不应被布局覆盖。
  if !is_abstract_core_type(object_ty) {
    return None
  }
  match self.builtin_source_layout(object_ty) {
    Some(info) => {
      let fields = self.instantiate_struct_fields(
        info, builtin_source_type_args(object_ty),
      )
      match find_field_info(fields, field_name) {
        Some(field) => Some({
          ty: self.subst.apply(field.ty),
          effects: effects,
        })
        None => None
      }
    }
    None => None
  }
}

///|
/// 按本包源码结构体布局解析内建映射类型的字段改写目标。
/// `Hasher`、`Iter` 一类类型在语义层按摘要登记为抽象类型，字段布局取自源码结构体。
fn Checker::layout_field_target(
  self : Checker,
  object_ty : Type,
  member : @ast.MemberExpr,
  effects : Array[ErrorEffect],
) -> (Type, Array[ErrorEffect])? raise SemanticError {
  if !is_abstract_core_type(object_ty) {
    return None
  }
  match self.builtin_source_layout(object_ty) {
    Some(info) => {
      let fields = self.instantiate_struct_fields(
        info, builtin_source_type_args(object_ty),
      )
      match find_field_info(fields, member.member_name) {
        Some(field) => if field.mutable {
          Some((self.subst.apply(field.ty), effects))
        } else {
          raise SemanticError(
            meta_diagnostic(
              member.meta, SE_IMMUTABLE_BINDING,
              "记录“" + info.id.display_name + "”的字段“" + member.member_name +
              "”不可改写",
            ),
          )
        }
        None => None
      }
    }
    None => None
  }
}

///|
/// 按字段集合推断内建映射类型的源码布局：
/// 供没有期望类型、也没有类型名的记录字面量使用（结果类型随后映射为内建类型）。
fn Checker::infer_builtin_source_layout_by_fields(
  self : Checker,
  fields : Array[@ast.FieldInit],
) -> StructInfo? raise SemanticError {
  let node = match self.source_package_nodes.get(self.current_pkg) {
    Some(found) => found
    None => return None
  }
  let mut found : StructInfo? = None
  let mut count = 0
  for item in node.items {
    match item.kind {
      @ast.TopItemKind::Struct(decl) =>
        if is_builtin_mapped_type_name(map_type_name(decl.name)) {
          let info = self.struct_layout_of(self.current_pkg, decl)
          if struct_fields_match_literal(info, fields) {
            count = count + 1
            found = Some(info)
          }
        }
      _ => ()
    }
  }
  if count > 1 {
    abort("内部错误：内建映射类型的源码结构体字段集合不唯一")
  }
  found
}

///|
/// 取内建容器类型的类型实参，顺序与源码结构体的类型参数一致。
fn builtin_source_type_args(ty : Type) -> Array[Type] {
  match ty {
    Array(inner) | FixedArray(inner) | ArrayView(inner) | ArrayViewMut(inner) |
    Option(inner) | Ref(inner) => [inner]
    Map(key, value) | Result(key, value) => [key, value]
    _ => []
  }
}

///|
/// 把源码结构体名映射到接口摘要提供的核心抽象类型：
/// `Iter`、`StringBuilder`、`Hasher` 等在摘要里是抽象类型，按名与实参构造。
fn abstract_core_type_of_source_name(
  id : NamedTypeId,
  args : Array[Type],
) -> Type? {
  // 只有核心内建包里的这几个类型才映射为接口摘要里的抽象类型；
  // 用户自己声明的同名结构体（如用例里的 `Iter`）必须保持为普通结构体。
  if id.pkg != "moonbitlang/core/builtin" {
    return None
  }
  let name = id.name
  let mapped = match name {
    "Iter" | "Iterator" | "StringBuilder" | "Hasher" => name
    _ => ""
  }
  if mapped.length() == 0 {
    return None
  }
  let id : NamedTypeId = {
    pkg: "moonbitlang/core/builtin",
    name: mapped,
    display_name: mapped,
  }
  if args.length() == 0 {
    Some(Enum(id))
  } else {
    Some(EnumInst(id, args))
  }
}

///|
/// 把源码结构体名映射到对应内建类型；非内建映射类型时返回无值。
fn builtin_type_of_source_name(name : String, args : Array[Type]) -> Type? {
  match resolve_builtin_generic(name) {
    Some(kind) => Some(make_builtin_generic_type(kind, args))
    None => match resolve_builtin_generic(map_type_name(name)) {
      Some(kind) => Some(make_builtin_generic_type(kind, args))
      None => None
    }
  }
}

///|
/// 取内建容器类型在源码中的结构体名候选，按源码声明顺序匹配。
fn builtin_type_source_names(ty : Type) -> Array[String] {
  match ty {
    Array(_) => ["Array", "表"]
    FixedArray(_) => ["UninitializedArray", "FixedArray", "定长表"]
    ArrayView(_) => ["ArrayView", "表视图", "数组视图", "ReadOnlyArray"]
    ArrayViewMut(_) => ["MutArrayView", "ArrayViewMut", "可变数组视图", "可变表视图"]
    Map(_, _) => ["Map", "映射"]
    Option(_) => ["Option", "可选"]
    Result(_, _) => ["Result", "成败"]
    Ref(_) => ["Ref", "引用"]
    // `Hasher`、`Iter`、`StringBuilder` 一类按名解析的内建映射类型：语义层按摘要登记为
    // 抽象类型，字段布局取自本包源码结构体声明。
    Enum(id) | EnumInst(id, _) | Struct(id) | StructInst(id, _) =>
      if is_builtin_mapped_type_name(id.name) {
        [id.name, id.display_name]
      } else if is_builtin_mapped_type_name(id.display_name) {
        [id.name, id.display_name]
      } else {
        []
      }
    _ => []
  }
}

///|
/// 检查并登记枚举或错误类型定义。
fn Checker::register_enum_info(
  self : Checker,
  pkg : String,
  decl : @ast.EnumDecl,
  is_error : Bool,
) -> Unit raise SemanticError {
  let id : NamedTypeId = {
    pkg: pkg,
    name: map_type_name(decl.name),
    display_name: decl.name,
  }
  let saved_type_params = self.current_type_params
  let type_param_names = self.enter_type_params(decl.type_params)
  self.enums[id.key()] = {
    id: id,
    variants: [],
    visibility: decl.visibility,
    is_error: is_error,
    type_params: type_param_names,
    derives: decl.derives,
    meta: decl.meta,
  }
  let variants : Array[VariantInfo] = []
  for variant in decl.variants {
    let payload = match variant.payload {
      @ast.EnumPayload::Unit => VariantPayload::UnitPayload
      @ast.EnumPayload::Tuple(types) => {
        let payload_types : Array[Type] = []
        for type_expr in types {
          payload_types.push(self.resolve_type_expr(type_expr, false))
        }
        VariantPayload::TuplePayload(payload_types)
      }
      @ast.EnumPayload::Record(fields) => {
        let field_infos : Array[FieldInfo] = []
        for field in fields {
          for existing in field_infos {
            if existing.name == field.name {
              raise SemanticError(
                meta_diagnostic(
                  field.meta, SE_DUPLICATE_DEFINITION,
                  "枚举案例“" + variant.name + "”重复声明字段“" + field.name + "”",
                ),
              )
            }
          }
          let field_ty = self.resolve_type_expr(field.type_expr, false)
          field_infos.push({
            name: field.name,
            ty: field_ty,
            mutable: field.is_mut,
            visibility: field.visibility,
            meta: field.meta,
          })
        }
        VariantPayload::RecordPayload(field_infos)
      }
    }
    variants.push({
      name: map_constructor_name(variant.name),
      display_name: variant.name,
      payload: payload,
      meta: variant.meta,
    })
  }
  self.restore_type_params(saved_type_params)
  self.enums[id.key()] = {
    id: id,
    variants: variants,
    visibility: decl.visibility,
    is_error: is_error,
    type_params: type_param_names,
    derives: decl.derives,
    meta: decl.meta,
  }
  self.result_types[id.key()] = id
}

///|
/// 登记类型别名，泛型别名保留参数模板以便实例化时替换。
fn Checker::register_type_alias(
  self : Checker,
  pkg : String,
  decl : @ast.TypeAliasDecl,
) -> Unit raise SemanticError {
  let saved = self.current_type_params
  let params = self.enter_type_params(decl.type_params)
  let target = self.resolve_type_expr(decl.target, false)
  self.restore_type_params(saved)
  let mapped = map_type_name(decl.name)
  let key = full_key(pkg, mapped)
  self.aliases[key] = target
  self.alias_params[key] = params
  self.result_types[key] = NamedTypeId::{
    pkg: pkg,
    name: mapped,
    display_name: decl.name,
  }
}
