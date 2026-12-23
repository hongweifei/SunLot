///|
/// 类型声明登记：记录、枚举与类型别名声明检查。

///|
/// 检查并登记记录类型定义。
fn Checker::register_struct_info(
  self : Checker,
  pkg : String,
  decl : @ast.StructDecl,
) -> Unit raise SemanticError {
  let id : NamedTypeId = {
    pkg: pkg,
    name: map_type_name(decl.name),
    display_name: decl.name,
  }
  let saved_type_params = self.current_type_params
  let type_param_names = self.enter_type_params(decl.type_params)
  self.structs[id.key()] = {
    id: id,
    fields: [],
    visibility: decl.visibility,
    type_params: type_param_names,
    derives: decl.derives,
    meta: decl.meta,
  }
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
  self.structs[id.key()] = {
    id: id,
    fields: fields,
    visibility: decl.visibility,
    type_params: type_param_names,
    derives: decl.derives,
    meta: decl.meta,
  }
  self.result_types[id.key()] = id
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
/// 登记无类型参数的类型别名。
fn Checker::register_type_alias(
  self : Checker,
  pkg : String,
  decl : @ast.TypeAliasDecl,
) -> Unit raise SemanticError {
  if decl.type_params.length() > 0 {
    raise SemanticError(
      meta_diagnostic(
        decl.meta, SE_UNSUPPORTED,
        "当前版本尚未支持泛型类型别名“" + decl.name + "”",
      ),
    )
  }
  let target = self.resolve_type_expr(decl.target, false)
  let mapped = map_type_name(decl.name)
  self.aliases[full_key(pkg, mapped)] = target
  self.result_types[full_key(pkg, mapped)] = NamedTypeId::{
    pkg: pkg,
    name: mapped,
    display_name: decl.name,
  }
}
