///|
/// 从 @syntax.FunDecl 构建统一函数声明；局部函数与闭包共用该入口。
fn mb_func_from_ast(
  file : String,
  source : String,
  name : String,
  func : @mb_ast.Func,
  loc : @mb_basic.Location,
  visibility : @ast.Visibility,
) -> @ast.FunctionDecl raise @pub.CompileError {
  let params = mb_parameters(file, source, Some(func.parameters))
  let return_type = match func.return_type {
    None => None
    Some(value) => Some(mb_type(file, source, value))
  }
  {
    name: name,
    kind: @ast.FunctionKind::Normal,
    type_params: [],
    params: params,
    return_type: return_type,
    body: Some(mb_block_of_expr(file, source, func.body)),
    visibility: visibility,
    is_async: func.is_async is Some(_),
    effect: mb_effect(file, source, func.error_type),
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    autofill_labels: [],
    meta: mb_meta(file, source, loc),
  }
}

///|
fn mb_type_name_expr(
  file : String,
  source : String,
  type_name : @mb_ast.TypeName,
) -> @ast.TypeExpr {
  let (package_alias, name) = mb_type_name_parts(type_name)
  let result : @ast.TypeExpr = {
    kind: @ast.TypeKind::Named(name, package_alias, []),
    meta: mb_meta(file, source, type_name.loc),
  }
  result
}

///|
fn mb_fun_stub_info(
  stubs : @mb_ast.FuncStubs,
) -> (String?, @ast.ExternName?) {
  match stubs {
    // MoonBit 双字符串形式 `= "库名" "符号名"`：第一段为动态库名，第二段为导入符号名；
    // 单字符串形式与内嵌代码只给出符号名，库名保持为空并交给目标默认库。
    @mb_ast.FuncStubs::Import(module_name~, func_name~, language~) => {
      let name : @ast.ExternName? = if func_name.length() > 0 {
        let value : @ast.ExternName = { library: module_name, symbol: func_name }
        Some(value)
      } else if module_name.length() > 0 {
        let value : @ast.ExternName = { library: "", symbol: module_name }
        Some(value)
      } else {
        None
      }
      (language, name)
    }
    @mb_ast.FuncStubs::Embedded(language~, code~) => {
      let name : @ast.ExternName? = match code {
        @mb_ast.EmbeddedCode::CodeString(symbol) =>
          if symbol.length() > 0 {
            let value : @ast.ExternName = { library: "", symbol }
            Some(value)
          } else {
            None
          }
        @mb_ast.EmbeddedCode::CodeMultilineString(_) => None
      }
      (language, name)
    }
  }
}

///|
fn mb_function_from_top(
  file : String,
  source : String,
  fun_decl : @mb_ast.FunDecl,
  decl_body : @mb_ast.DeclBody,
  loc : @mb_basic.Location,
) -> @ast.FunctionDecl raise @pub.CompileError {
  let name = fun_decl.name.name
  let base_kind = if name == "main" {
    @ast.FunctionKind::Main
  } else if name == "init" {
    @ast.FunctionKind::Init
  } else {
    @ast.FunctionKind::Normal
  }
  let type_params = mb_type_params(file, source, fun_decl.quantifiers)
  let params = mb_parameters(file, source, fun_decl.decl_params)
  let return_type = match fun_decl.return_type {
    None => None
    Some(value) => Some(mb_type(file, source, value))
  }
  let mut body : @ast.Block? = None
  let mut kind = base_kind
  let mut extern_platform : String? = None
  let mut extern_name : @ast.ExternName? = None
  match decl_body {
    @mb_ast.DeclBody::DeclBody(expr~) =>
      body = Some(mb_block_of_expr(file, source, expr))
    @mb_ast.DeclBody::DeclNone => ()
    @mb_ast.DeclBody::DeclStubs(stubs) => {
      match stubs {
        @mb_ast.FuncStubs::Import(..) => {
          kind = @ast.FunctionKind::Extern
          let (platform, stub_name) = mb_fun_stub_info(stubs)
          extern_platform = platform
          extern_name = stub_name
        }
        @mb_ast.FuncStubs::Embedded(code=@mb_ast.EmbeddedCode::CodeString(_), ..) => {
          kind = @ast.FunctionKind::Extern
          let (platform, stub_name) = mb_fun_stub_info(stubs)
          extern_platform = platform
          extern_name = stub_name
        }
        @mb_ast.FuncStubs::Embedded(..) =>
          unsupported_node(file, source, fun_decl.loc, "多行内嵌代码外部函数")
      }
    }
  }
  {
    name: name,
    kind: kind,
    type_params: type_params,
    params: params,
    return_type: return_type,
    body: body,
    visibility: mb_visibility(fun_decl.vis),
    is_async: fun_decl.is_async is Some(_),
    effect: mb_effect(file, source, fun_decl.error_type),
    extern_platform: extern_platform,
    extern_name: extern_name,
    intrinsic: mb_string_attribute(fun_decl.attrs, "intrinsic"),
    autofill_labels: mb_callsite_autofill_labels(fun_decl.attrs),
    meta: mb_meta(file, source, loc),
  }
}

///|
/// 读取 `#callsite(autofill(a, b))` 标注的自动填充标签名。
fn mb_callsite_autofill_labels(
  attrs : @list.List[@mb_attribute.Attribute],
) -> Array[String] {
  let result : Array[String] = []
  for attr in attrs.to_array() {
    match attr.parsed {
      Some(@mb_attribute.Expr::Apply(id, props)) =>
        if id.qual is None && id.name == "callsite" {
          for prop in props.to_array() {
            match prop {
              // `#callsite(autofill(loc))` 的参数是属性应用，取其中的标识名。
              @mb_attribute.Prop::Expr(@mb_attribute.Expr::Apply(inner_id, items)) =>
                if inner_id.qual is None && inner_id.name == "autofill" {
                  for item in items.to_array() {
                    match item {
                      @mb_attribute.Prop::Expr(expr) =>
                        match mb_derive_attribute_name(expr) {
                          Some(name) if name.length() > 0 => result.push(name)
                          _ => ()
                        }
                      _ => ()
                    }
                  }
                }
              _ => ()
            }
          }
        }
      _ => ()
    }
  }
  result
}

///|
fn mb_deriving_names(
  directives : @list.List[@mb_ast.DerivingDirective],
) -> Array[String] {
  let names : Array[String] = []
  for directive in directives.to_array() {
    let (package_alias, name) = mb_type_name_parts(directive.type_name)
    match package_alias {
      Some(alias) => names.push(alias + "::" + name)
      None => names.push(name)
    }
  }
  names
}

///|
/// 从属性表达式读取派生名称。
fn mb_derive_attribute_name(expr : @mb_attribute.Expr) -> String? {
  match expr {
    @mb_attribute.Expr::Ident(id) => match id.qual {
      Some(qual) => Some(qual + "::" + id.name)
      None => Some(id.name)
    }
    _ => None
  }
}

///|
/// 从属性列表读取指定名称的单字符串参数属性，例如 `#intrinsic("%array.length")`。
/// 同名属性出现多次时取最后一次，与属性覆盖语义一致。
fn mb_string_attribute(
  attrs : @list.List[@mb_attribute.Attribute],
  name : String,
) -> String? {
  let mut result : String? = None
  for attr in attrs.to_array() {
    match attr.parsed {
      Some(@mb_attribute.Expr::Apply(id, props)) =>
        if id.qual is None && id.name == name {
          for prop in props.to_array() {
            match prop {
              @mb_attribute.Prop::Expr(@mb_attribute.Expr::String(value)) =>
                result = Some(value)
              _ => ()
            }
          }
        }
      _ => ()
    }
  }
  result
}

///|
/// 从类型声明的属性列表提取 `#derive(...)` 名称。
fn mb_derive_attrs(
  attrs : @list.List[@mb_attribute.Attribute],
) -> Array[String] {
  let result : Array[String] = []
  for attr in attrs.to_array() {
    match attr.parsed {
      Some(@mb_attribute.Expr::Apply(id, props)) =>
        if id.qual is None && id.name == "derive" {
          for prop in props.to_array() {
            match prop {
              @mb_attribute.Prop::Expr(expr) => match mb_derive_attribute_name(expr) {
                Some(name) => result.push(name)
                None => ()
              }
              @mb_attribute.Prop::Labeled(_, _) => ()
            }
          }
        }
      _ => ()
    }
  }
  result
}

///|
fn mb_field_decl(
  file : String,
  source : String,
  field : @mb_ast.FieldDecl,
  owner_visibility : @ast.Visibility,
) -> @ast.FieldDecl raise @pub.CompileError {
  {
    name: field.name.label,
    type_expr: mb_type(file, source, field.ty),
    is_mut: field.mut_,
    visibility: mb_field_visibility(field.vis, owner_visibility),
    meta: mb_meta(file, source, field.loc),
  }
}

///|
/// 记录字段可见性：显式标注按原始标记转换，未标注时随所属类型的可见性。
fn mb_field_visibility(
  vis : @mb_ast.Visibility,
  owner_visibility : @ast.Visibility,
) -> @ast.Visibility {
  match vis {
    @mb_ast.Visibility::Default => owner_visibility
    other => mb_visibility(other)
  }
}

///|
fn mb_constr_variant(
  file : String,
  source : String,
  constr : @mb_ast.ConstrDecl,
) -> @ast.EnumVariantDecl raise @pub.CompileError {
  let payload : @ast.EnumPayload = match constr.args {
    None => @ast.EnumPayload::Unit
    Some(params) => {
      let list = params.to_array()
      let mut has_label = false
      let mut has_unlabelled = false
      for param in list {
        match param.label {
          Some(_) => has_label = true
          None => has_unlabelled = true
        }
      }
      if has_label {
        let fields : Array[@ast.FieldDecl] = []
        let mut positional_index = 0
        for param in list {
          let label_name = match param.label {
            Some(label) => label.name
            None => {
              let name = positional_index.to_string()
              positional_index = positional_index + 1
              name
            }
          }
          let field_meta = match param.label {
            Some(label) => mb_meta(file, source, label.loc)
            None => mb_meta(file, source, constr.loc)
          }
          fields.push({
            name: label_name,
            type_expr: mb_type(file, source, param.ty),
            is_mut: param.mut_,
            visibility: @ast.Visibility::Private,
            meta: field_meta,
          })
        }
        @ast.EnumPayload::Record(fields)
      } else {
        let types : Array[@ast.TypeExpr] = []
        for param in list {
          types.push(mb_type(file, source, param.ty))
        }
        @ast.EnumPayload::Tuple(types)
      }
    }
  }
  let tag : String? = match constr.tag {
    Some((text, _)) => Some(text)
    None => None
  }
  {
    name: constr.name.name,
    payload: payload,
    tag: tag,
    meta: mb_meta(file, source, constr.name.loc),
  }
}

///|
/// 读取 `#as_free_fn(...)` 导出的顶层自由函数别名。
fn mb_as_free_fn_names(
  method_name : String,
  attrs : @list.List[@mb_attribute.Attribute],
) -> Array[String] {
  let result : Array[String] = []
  for attr in attrs.to_array() {
    match attr.parsed {
      Some(@mb_attribute.Expr::Ident(id)) if id.qual is None &&
        id.name == "as_free_fn" => {
        result.push(method_name)
      }
      Some(@mb_attribute.Expr::Apply(id, props)) if id.qual is None &&
        id.name == "as_free_fn" => {
        let mut found_name = false
        for prop in props.to_array() {
          match prop {
            @mb_attribute.Prop::Expr(expr) => match expr {
              @mb_attribute.Expr::Ident(alias) if alias.qual is None &&
                alias.name != "deprecated" => {
                result.push(alias.name)
                found_name = true
              }
              _ => ()
            }
            @mb_attribute.Prop::Labeled(_, _) => ()
          }
        }
        if !found_name {
          result.push(method_name)
        }
      }
      _ => ()
    }
  }
  result
}

///|
/// 递归把类型表达式中的 `Self` 替换为接收者类型名称。
fn mb_replace_self_type_expr(
  ty : @ast.TypeExpr,
  receiver_name : String,
) -> @ast.TypeExpr {
  match ty.kind {
    @ast.TypeKind::SelfType => {
      ..ty,
      kind: @ast.TypeKind::Named(receiver_name, None, []),
    }
    @ast.TypeKind::Named(name, alias, args) => {
      let mapped : Array[@ast.TypeExpr] = []
      for arg in args {
        mapped.push(mb_replace_self_type_expr(arg, receiver_name))
      }
      { ..ty, kind: @ast.TypeKind::Named(name, alias, mapped) }
    }
    @ast.TypeKind::Tuple(items) => {
      let mapped : Array[@ast.TypeExpr] = []
      for item in items {
        mapped.push(mb_replace_self_type_expr(item, receiver_name))
      }
      { ..ty, kind: @ast.TypeKind::Tuple(mapped) }
    }
    @ast.TypeKind::Array(elem) => {
      ..ty,
      kind: @ast.TypeKind::Array(mb_replace_self_type_expr(elem, receiver_name)),
    }
    @ast.TypeKind::FixedArray(elem) => {
      ..ty,
      kind: @ast.TypeKind::FixedArray(
        mb_replace_self_type_expr(elem, receiver_name),
      ),
    }
    @ast.TypeKind::Map(key, value) => {
      ..ty,
      kind: @ast.TypeKind::Map(
        mb_replace_self_type_expr(key, receiver_name),
        mb_replace_self_type_expr(value, receiver_name),
      ),
    }
    @ast.TypeKind::Option(inner) => {
      ..ty,
      kind: @ast.TypeKind::Option(
        mb_replace_self_type_expr(inner, receiver_name),
      ),
    }
    @ast.TypeKind::Result(ok, err) => {
      ..ty,
      kind: @ast.TypeKind::Result(
        mb_replace_self_type_expr(ok, receiver_name),
        mb_replace_self_type_expr(err, receiver_name),
      ),
    }
    @ast.TypeKind::Ref(inner) => {
      ..ty,
      kind: @ast.TypeKind::Ref(
        mb_replace_self_type_expr(inner, receiver_name),
      ),
    }
    @ast.TypeKind::Function(params, ret, effect) => {
      let mapped : Array[@ast.TypeExpr] = []
      for param in params {
        mapped.push(mb_replace_self_type_expr(param, receiver_name))
      }
      let mapped_ret : @ast.TypeExpr? = match ret {
        Some(found) => Some(mb_replace_self_type_expr(found, receiver_name))
        None => None
      }
      { ..ty, kind: @ast.TypeKind::Function(mapped, mapped_ret, effect) }
    }
    _ => ty
  }
}

///|
/// 为 `#as_free_fn` 生成顶层自由函数声明：保留参数与函数体，替换 Self。
fn mb_free_fn_alias_decl(
  file : String,
  source : String,
  decl : @ast.FunctionDecl,
  type_name : @mb_ast.TypeName,
  alias_name : String,
) -> @ast.FunctionDecl raise @pub.CompileError {
  let (_, receiver_name) = mb_type_name_parts(type_name)
  let params : Array[@ast.Param] = []
  for param in decl.params {
    let type_expr : @ast.TypeExpr? = match param.type_expr {
      Some(found) => Some(mb_replace_self_type_expr(found, receiver_name))
      None => None
    }
    params.push({ ..param, type_expr })
  }
  let return_type : @ast.TypeExpr? = match decl.return_type {
    Some(found) => Some(mb_replace_self_type_expr(found, receiver_name))
    None => None
  }
  let _ = (file, source)
  { ..decl, name: alias_name, params, return_type }
}

///|
/// 从属性列表读取 #alias(...) 的替代名称。
fn mb_alias_names(
  attrs : @list.List[@mb_attribute.Attribute],
) -> Array[String] {
  let result : Array[String] = []
  for attr in attrs.to_array() {
    match attr.parsed {
      Some(@mb_attribute.Expr::Apply(id, props)) =>
        if id.qual is None && id.name == "alias" {
          for prop in props.to_array() {
            match prop {
              @mb_attribute.Prop::Expr(expr) => match expr {
                // `#alias(peek_exn, deprecated)` 中的 `deprecated` 是标记而非别名。
                @mb_attribute.Expr::String(name) if name != "deprecated" &&
                  name.length() > 0 => result.push(name)
                _ => match mb_derive_attribute_name(expr) {
                  Some(name) if name != "deprecated" => result.push(name)
                  _ => ()
                }
              }
              @mb_attribute.Prop::Labeled(_, _) => ()
            }
          }
        }
      _ => ()
    }
  }
  result
}


///|
/// 宿主平台名称，用于求值 `#cfg` 中的 `platform` 属性。
fn mb_cfg_platform_name() -> String {
  match @pub.default_host_target() {
    @pub.Target::WindowsX86_64 | @pub.Target::WindowsAarch64 => "windows"
    @pub.Target::LinuxX86_64 | @pub.Target::LinuxAarch64 => "linux"
    _ => "macos"
  }
}

///|
/// 取条件字面量的文本；非字面量返回空。
fn mb_cfg_text_value(value : @mb_attribute.Expr) -> String? {
  match value {
    @mb_attribute.Expr::String(text) => {
      let chars = text.to_array()
      if chars.length() >= 2 && chars[0] == '"' && chars[chars.length() - 1] == '"' {
        Some(String::from_array(chars[1:chars.length() - 1]))
      } else {
        Some(text)
      }
    }
    _ => None
  }
}

///|
/// 求值单个属性事实，例如 `target="native"`、`platform="windows"`。
/// 无法识别的属性名或非常量取值按适用处理。
fn mb_cfg_fact_matches(key : String, value : @mb_attribute.Expr) -> Bool {
  let expected = match mb_cfg_text_value(value) {
    Some(found) => found
    None => return true
  }
  let actual = match key {
    "target" => "native"
    "platform" => mb_cfg_platform_name()
    _ => return true
  }
  actual == expected
}

///|
/// 求值条件表达式，支持 `all`、`any`、`not` 的嵌套组合。
fn mb_cfg_expr_matches(expr : @mb_attribute.Expr) -> Bool {
  match expr {
    @mb_attribute.Expr::Apply(id, props) => {
      let items = props.to_array()
      match id.name {
        "all" => {
          for prop in items {
            if !mb_cfg_prop_matches(prop) {
              return false
            }
          }
          true
        }
        "any" => {
          for prop in items {
            if mb_cfg_prop_matches(prop) {
              return true
            }
          }
          false
        }
        "not" => if items.length() == 0 {
          true
        } else {
          !mb_cfg_prop_matches(items[0])
        }
        _ => true
      }
    }
    @mb_attribute.Expr::Bool(value) => value
    _ => true
  }
}

///|
/// 求值条件项：带标签的为属性事实，其余为嵌套表达式。
fn mb_cfg_prop_matches(prop : @mb_attribute.Prop) -> Bool {
  match prop {
    @mb_attribute.Prop::Labeled(key, value) => mb_cfg_fact_matches(key, value)
    @mb_attribute.Prop::Expr(expr) => mb_cfg_expr_matches(expr)
  }
}

///|
/// 判断属性列表中的 #cfg 条件是否适用于原生目标。
fn mb_attrs_target_enabled(
  attrs : @list.List[@mb_attribute.Attribute],
) -> Bool {
  for attr in attrs.to_array() {
    if attr.name() is Some(name) && name == "cfg" {
      match attr.parsed {
        // `#cfg(条件)` 的条件是属性应用的首个参数列表。
        Some(@mb_attribute.Expr::Apply(_, props)) => {
          for prop in props.to_array() {
            if !mb_cfg_prop_matches(prop) {
              return false
            }
          }
        }
        Some(expr) => if !mb_cfg_expr_matches(expr) {
          return false
        }
        None => ()
      }
    }
  }
  true
}

fn mb_has_attribute(
  attrs : @list.List[@mb_attribute.Attribute],
  expected : String,
) -> Bool {
  for attr in attrs.to_array() {
    if attr.name() is Some(name) && name == expected {
      return true
    }
  }
  false
}

fn mb_type_decl(
  file : String,
  source : String,
  decl : @mb_ast.TypeDecl,
) -> @ast.TopItem? raise @pub.CompileError {
  if !mb_attrs_target_enabled(decl.attrs) {
    return None
  }
  let meta = mb_meta(file, source, decl.loc)
  let visibility = mb_visibility(decl.type_vis)
  let derives = mb_deriving_names(decl.deriving)
  for name in mb_derive_attrs(decl.attrs) {
    let mut exists = false
    for existing in derives {
      if existing == name {
        exists = true
      }
    }
    if !exists {
      derives.push(name)
    }
  }
  let type_params : Array[@ast.TypeParam] = []
  for param in decl.params.to_array() {
    let name = match param.name {
      Some(value) => value
      None => "_"
    }
    type_params.push({
      name: name,
      constraints: [],
      meta: mb_meta(file, source, param.loc),
    })
  }
  match decl.components {
    @mb_ast.TypeDesc::Record(fields~, constr_decl~) => {
      if constr_decl is Some(_) {
        unsupported_node(file, source, decl.loc, "结构体自定义构造器")
      }
      let converted_fields : Array[@ast.FieldDecl] = []
      for field in fields.to_array() {
        converted_fields.push(mb_field_decl(file, source, field, visibility))
      }
      let struct_decl : @ast.StructDecl = {
        name: decl.tycon,
        type_params: type_params,
        fields: converted_fields,
        visibility: visibility,
        derives: derives,
        meta: meta,
      }
      Some({
        kind: @ast.TopItemKind::Struct(struct_decl),
        meta: meta,
      })
    }
    @mb_ast.TypeDesc::Variant(constrs) => {
      let variants : Array[@ast.EnumVariantDecl] = []
      for constr in constrs.to_array() {
        variants.push(mb_constr_variant(file, source, constr))
      }
      let enum_decl : @ast.EnumDecl = {
        name: decl.tycon,
        type_params: type_params,
        variants: variants,
        visibility: visibility,
        derives: derives,
        is_error: false,
        meta: meta,
      }
      Some({
        kind: @ast.TopItemKind::Enum(enum_decl),
        meta: meta,
      })
    }
    @mb_ast.TypeDesc::Error(exception_decl) => {
      let variants : Array[@ast.EnumVariantDecl] = []
      match exception_decl {
        @mb_ast.ExceptionDecl::NoPayload => ()
        @mb_ast.ExceptionDecl::EnumPayload(constrs) =>
          for constr in constrs.to_array() {
            variants.push(mb_constr_variant(file, source, constr))
          }
      }
      let enum_decl : @ast.EnumDecl = {
        name: decl.tycon,
        type_params: type_params,
        variants: variants,
        visibility: visibility,
        derives: derives,
        is_error: true,
        meta: meta,
      }
      Some({
        kind: @ast.TopItemKind::ErrorType(enum_decl),
        meta: meta,
      })
    }
    @mb_ast.TypeDesc::Alias(target) => {
      let alias_decl : @ast.TypeAliasDecl = {
        name: decl.tycon,
        type_params: type_params,
        target: mb_type(file, source, target),
        visibility: visibility,
        meta: meta,
      }
      Some({
        kind: @ast.TopItemKind::TypeAlias(alias_decl),
        meta: meta,
      })
    }
    @mb_ast.TypeDesc::Abstract =>
      if mb_has_attribute(decl.attrs, "builtin") {
        None
      } else {
        let enum_decl : @ast.EnumDecl = {
          name: decl.tycon,
          type_params: type_params,
          variants: [],
          visibility: visibility,
          derives: derives,
          is_error: false,
          meta: meta,
        }
        Some({
          kind: @ast.TopItemKind::Enum(enum_decl),
          meta: meta,
        })
      }
    @mb_ast.TypeDesc::TupleStruct(types) => {
      let converted_fields : Array[@ast.FieldDecl] = []
      for index, ty in types.to_array() {
        converted_fields.push({
          name: index.to_string(),
          type_expr: mb_type(file, source, ty),
          is_mut: false,
          // 位置字段与记录字段同规则：未标注时随所属类型的可见性，
          // 否则 `pub struct P(Int32, Int32)` 的 `.0` 会被摘要当成私有字段丢弃。
          visibility: visibility,
          meta: mb_meta(file, source, decl.loc),
        })
      }
      let struct_decl : @ast.StructDecl = {
        name: decl.tycon,
        type_params: type_params,
        fields: converted_fields,
        visibility: visibility,
        derives: derives,
        meta: meta,
      }
      Some({
        kind: @ast.TopItemKind::Struct(struct_decl),
        meta: meta,
      })
    }
    @mb_ast.TypeDesc::ExtensibleEnum(_) =>
      unsupported_node(file, source, decl.loc, "可扩展枚举声明")
    @mb_ast.TypeDesc::ExtendEnum(..) =>
      unsupported_node(file, source, decl.loc, "枚举扩展声明")
  }
}
