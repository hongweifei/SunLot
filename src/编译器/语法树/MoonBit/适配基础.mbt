///|
/// MoonBit 前端适配层：把 @parser 产出的 MoonBit 抽象语法树转换为统一语法树。
/// 所有节点保留文件与源位置，并标记来源语言为 MoonBit。
/// 节点转换失败时抛出统一中文诊断，保持显式失败。

///|
/// 计算一行文本中指定 UTF-8 字节偏移左侧包含的 Unicode 标量数量，返回从 1 开始的列号。
fn scalar_column_at_byte(line_text : String, byte_offset : Int) -> Int {
  let chars = line_text.to_array()
  let mut index = 0
  let mut bytes = 0
  let mut scalars = 0
  while index < chars.length() && bytes < byte_offset {
    let code = chars[index].to_int()
    if code >= 0xD800 && code <= 0xDBFF && index + 1 < chars.length() {
      let low = chars[index + 1].to_int()
      if low >= 0xDC00 && low <= 0xDFFF {
        bytes = bytes + 4
        scalars = scalars + 1
        index = index + 2
        continue
      }
    }
    let width = if code <= 0x7F {
      1
    } else if code <= 0x7FF {
      2
    } else if code <= 0xFFFF {
      3
    } else {
      4
    }
    bytes = bytes + width
    scalars = scalars + 1
    index = index + 1
  }
  scalars + 1
}

///|
fn mb_position(source : String, position : @mb_basic.Position) -> @pub.SourcePos {
  let line = position.lnum.to_int()
  let line_text = @pub.source_line_text(source, line)
  let byte_offset = (position.cnum - position.bol).to_int()
  let safe_offset = if byte_offset < 0 {
    0
  } else {
    byte_offset
  }
  let column = scalar_column_at_byte(line_text, safe_offset)
  { line: if line < 1 { 1 } else { line }, column: column }
}

///|
fn mb_span(
  source : String,
  loc : @mb_basic.Location,
) -> @pub.Span {
  {
    start: mb_position(source, loc.start),
    end: mb_position(source, loc.end),
  }
}

///|
fn mb_meta(
  file : String,
  source : String,
  loc : @mb_basic.Location,
) -> @ast.NodeMeta {
  {
    file: file,
    lang: @ast.SourceLang::MoonBit,
    span: mb_span(source, loc),
  }
}

///|
fn[T] unsupported_node(
  file : String,
  source : String,
  loc : @mb_basic.Location,
  node_name : String,
) -> T raise @pub.CompileError {
  let pos = mb_position(source, loc.start)
  @pub.raise_error_in_source(
    file,
    source,
    pos,
    @pub.SL_UNSUPPORTED_SYNTAX,
    "MoonBit 语法节点「\{node_name}」尚未映射到统一语法树。",
  )
}

///|
fn mb_visibility(visibility : @mb_ast.Visibility) -> @ast.Visibility {
  match visibility {
    @mb_ast.Visibility::Default => @ast.Visibility::Private
    @mb_ast.Visibility::Priv(_) => @ast.Visibility::Private
    @mb_ast.Visibility::Pub(attr~, ..) =>
      match attr {
        Some("all") => @ast.Visibility::PublicAll
        Some("open") => @ast.Visibility::PublicOpen
        _ => @ast.Visibility::Public
      }
  }
}

///|
fn mb_long_ident_name(long_ident : @mb_ast.LongIdent) -> (String?, String) {
  match long_ident {
    @mb_ast.LongIdent::Ident(name~) => (None, name)
    @mb_ast.LongIdent::Dot(pkg~, id~) => (Some(pkg), id)
  }
}

///|
/// 判断名称是否属于 MoonBit 编译器内建标量类型。
fn is_builtin_scalar_type(name : String) -> Bool {
  match name {
    "Int32" | "Int64" | "UInt32" | "UInt64" | "Int16" | "UInt16" | "Byte" |
    "Double" | "Float" | "Char" | "Bool" => true
    _ => false
  }
}

fn mb_type_name_parts(
  type_name : @mb_ast.TypeName,
) -> (String?, String) {
  mb_long_ident_name(type_name.name)
}

///|
/// 把 MoonBit 类型表达式转换为统一语法树的类型表达式。
fn mb_type(
  file : String,
  source : String,
  ty : @mb_ast.Type,
) -> @ast.TypeExpr raise @pub.CompileError {
  match ty {
    @mb_ast.Type::Any(loc~) => {
      let meta = mb_meta(file, source, loc)
      let result : @ast.TypeExpr = { kind: @ast.TypeKind::Infer, meta: meta }
      result
    }
    @mb_ast.Type::Name(constr_id~, tys~, loc~) => {
      let (package_alias, name) = mb_long_ident_name(constr_id.id)
      let args : Array[@ast.TypeExpr] = []
      for item in tys.to_array() {
        args.push(mb_type(file, source, item))
      }
      let meta = mb_meta(file, source, loc)
      if package_alias is None && name == "Self" && args.length() == 0 {
        let result : @ast.TypeExpr = {
          kind: @ast.TypeKind::SelfType,
          meta: meta,
        }
        result
      } else {
        let result : @ast.TypeExpr = {
          kind: @ast.TypeKind::Named(name, package_alias, args),
          meta: meta,
        }
        result
      }
    }
    @mb_ast.Type::Tuple(tys~, loc~) => {
      let items : Array[@ast.TypeExpr] = []
      for item in tys.to_array() {
        items.push(mb_type(file, source, item))
      }
      let meta = mb_meta(file, source, loc)
      if items.length() == 0 {
        let result : @ast.TypeExpr = { kind: @ast.TypeKind::Unit, meta: meta }
        result
      } else {
        let result : @ast.TypeExpr = {
          kind: @ast.TypeKind::Tuple(items),
          meta: meta,
        }
        result
      }
    }
    @mb_ast.Type::Option(ty~, loc~, ..) => {
      let inner = mb_type(file, source, ty)
      let meta = mb_meta(file, source, loc)
      let result : @ast.TypeExpr = {
        kind: @ast.TypeKind::Option(inner),
        meta: meta,
      }
      result
    }
    @mb_ast.Type::Arrow(args~, res~, err~, loc~, ..) => {
      let args_exprs : Array[@ast.TypeExpr] = []
      for item in args.to_array() {
        args_exprs.push(mb_type(file, source, item))
      }
      let result_ty = mb_type(file, source, res)
      let is_plain_error = match err {
        @mb_ast.ErrorType::NoErrorType => true
        _ => false
      }
      if !is_plain_error {
        unsupported_node(
          file,
          source,
          loc,
          "带错误效应标注的函数类型",
        )
      }
      let meta = mb_meta(file, source, loc)
      let result : @ast.TypeExpr = {
        kind: @ast.TypeKind::Function(args_exprs, Some(result_ty)),
        meta: meta,
      }
      result
    }
    @mb_ast.Type::Object(constr_id) => {
      let (package_alias, name) = mb_long_ident_name(constr_id.id)
      let meta = mb_meta(file, source, constr_id.loc)
      let result : @ast.TypeExpr = {
        kind: @ast.TypeKind::Named(name, package_alias, []),
        meta: meta,
      }
      result
    }
  }
}

///|
fn mb_effect(
  file : String,
  source : String,
  error_type : @mb_ast.ErrorType,
) -> @ast.EffectSpec? raise @pub.CompileError {
  match error_type {
    @mb_ast.ErrorType::NoErrorType => None
    @mb_ast.ErrorType::DefaultErrorType(_) => Some(@ast.EffectSpec::RaiseAny)
    @mb_ast.ErrorType::Noraise(_) => Some(@ast.EffectSpec::NoRaise)
    @mb_ast.ErrorType::ErrorType(ty~) =>
      Some(@ast.EffectSpec::RaiseTypes([mb_type(file, source, ty)]))
    @mb_ast.ErrorType::MaybeError(..) =>
      Some(@ast.EffectSpec::RaisePolymorphic)
  }
}

///|
fn mb_type_params(
  file : String,
  source : String,
  binders : @list.List[@mb_ast.TypeVarBinder],
) -> Array[@ast.TypeParam] {
  let result : Array[@ast.TypeParam] = []
  for binder in binders.to_array() {
    let constraints : Array[@ast.TypeExpr] = []
    for constraint in binder.constraints.to_array() {
      let (package_alias, name) = mb_long_ident_name(constraint.trait_)
      let meta = mb_meta(file, source, constraint.loc)
      let ty : @ast.TypeExpr = {
        kind: @ast.TypeKind::Named(name, package_alias, []),
        meta: meta,
      }
      constraints.push(ty)
    }
    result.push({
      name: binder.name,
      constraints: constraints,
      meta: mb_meta(file, source, binder.name_loc),
    })
  }
  result
}

///|
fn mb_parameters(
  file : String,
  source : String,
  parameters : @mb_ast.Parameters?,
) -> Array[@ast.Param] raise @pub.CompileError {
  let result : Array[@ast.Param] = []
  match parameters {
    None => ()
    Some(params) =>
      for parameter in params.to_array() {
        match parameter {
          @mb_ast.Parameter::DiscardPositional(ty~, loc~) => {
            let ty_expr = match ty {
              None => None
              Some(value) => Some(mb_type(file, source, value))
            }
            result.push({
              name: "_",
              pattern: None,
              type_expr: ty_expr,
              is_mut: false,
              kind: @ast.ParamKind::Positional,
              label: None,
              default_value: None,
              meta: mb_meta(file, source, loc),
            })
          }
          @mb_ast.Parameter::Positional(binder~, ty~) => {
            let ty_expr = match ty {
              None => None
              Some(value) => Some(mb_type(file, source, value))
            }
            result.push({
              name: binder.name,
              pattern: None,
              type_expr: ty_expr,
              is_mut: false,
              kind: @ast.ParamKind::Positional,
              label: None,
              default_value: None,
              meta: mb_meta(file, source, binder.loc),
            })
          }
          @mb_ast.Parameter::Labelled(binder~, ty~) => {
            let ty_expr = match ty {
              None => None
              Some(value) => Some(mb_type(file, source, value))
            }
            result.push({
              name: binder.name,
              pattern: None,
              type_expr: ty_expr,
              is_mut: false,
              kind: @ast.ParamKind::Labelled,
              label: Some(binder.name),
              default_value: None,
              meta: mb_meta(file, source, binder.loc),
            })
          }
          @mb_ast.Parameter::Optional(binder~, default~, ty~) => {
            let ty_expr = match ty {
              None => None
              Some(value) => Some(mb_type(file, source, value))
            }
            result.push({
              name: binder.name,
              pattern: None,
              type_expr: ty_expr,
              is_mut: false,
              kind: @ast.ParamKind::Default,
              label: Some(binder.name),
              default_value: Some(mb_expr(file, source, default)),
              meta: mb_meta(file, source, binder.loc),
            })
          }
          @mb_ast.Parameter::QuestionOptional(binder~, ty~) => {
            let ty_expr = match ty {
              None => None
              Some(value) => {
                let inner = mb_type(file, source, value)
                let meta = mb_meta(file, source, value.loc())
                Some(@ast.TypeExpr::{
                  kind: @ast.TypeKind::Option(inner),
                  meta,
                })
              }
            }
            result.push({
              name: binder.name,
              pattern: None,
              type_expr: ty_expr,
              is_mut: false,
              kind: @ast.ParamKind::Optional,
              label: Some(binder.name),
              default_value: None,
              meta: mb_meta(file, source, binder.loc),
            })
          }
        }
      }
  }
  result
}
