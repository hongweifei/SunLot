///|
/// SunLot 顶层声明的规范文本输出。

///|
fn visibility_prefix(visibility : @ast.Visibility) -> String {
  match visibility {
    @ast.Visibility::Private => ""
    _ => "公开"
  }
}

///|
fn is_implicit_any(type_expr : @ast.TypeExpr) -> Bool {
  match type_expr.kind {
    @ast.TypeKind::Named(name, package_alias, args) =>
      name == "任意" && package_alias is None && args.length() == 0
    _ => false
  }
}

///|
fn param_text(param : @ast.Param) -> String {
  match param.type_expr {
    Some(ty) =>
      if is_implicit_any(ty) {
        param.name
      } else {
        param.name + "（" + type_text(ty) + "）"
      }
    None => param.name
  }
}

///|
fn params_decl_clause(params : Array[@ast.Param]) -> String {
  if params.length() == 0 {
    return ""
  }
  let rendered : Array[String] = []
  for param in params {
    rendered.push(param_text(param))
  }
  "接受" + rendered.join("、")
}

///|
fn effect_clause(effect : @ast.EffectSpec?) -> String {
  match effect {
    None => ""
    Some(@ast.EffectSpec::NoRaise) => ""
    Some(@ast.EffectSpec::RaiseAny) => "可能失败"
    Some(@ast.EffectSpec::RaisePolymorphic) => "可能失败"
    Some(@ast.EffectSpec::RaiseTypes(types)) =>
      if types.length() == 0 {
        "可能失败"
      } else {
        "可能失败于" + type_text(types[0])
      }
  }
}

///|
fn function_header_text(
  ctx : FormatContext,
  decl : @ast.FunctionDecl,
  level : Int,
) -> String {
  let _ = ctx
  let _ = level
  let prefix = visibility_prefix(decl.visibility)
  let type_clause = type_params_clause(decl.type_params)
  let pieces : Array[String] = []
  let params = params_decl_clause(decl.params)
  if params.length() > 0 {
    pieces.push(params)
  }
  let effect = effect_clause(decl.effect)
  if effect.length() > 0 {
    pieces.push(effect)
  }
  match decl.return_type {
    Some(ty) => pieces.push("返回类型为" + type_text(ty))
    None => ()
  }
  let head = prefix + decl.name + "函数"
  if type_clause.length() == 0 {
    if pieces.length() == 0 {
      head
    } else {
      head + pieces.join("，")
    }
  } else if pieces.length() == 0 {
    head + type_clause
  } else {
    head + type_clause + "，" + pieces.join("，")
  }
}

///|
fn extern_function_text(
  ctx : FormatContext,
  decl : @ast.FunctionDecl,
  level : Int,
) -> String {
  let _ = ctx
  let _ = level
  let prefix = visibility_prefix(decl.visibility)
  let builder = StringBuilder()
  builder.write_string(prefix)
  builder.write_string(decl.name)
  builder.write_string("由外部提供")
  let params = params_decl_clause(decl.params)
  if params.length() > 0 {
    builder.write_string("，")
    builder.write_string(params)
  }
  match decl.return_type {
    Some(ty) => {
      builder.write_string("，返回")
      builder.write_string(type_text(ty))
    }
    None => ()
  }
  match decl.extern_symbols {
    symbols if symbols.length() == 2 =>
      builder.write_string(
        "，外部名是" + string_plain_literal(symbols[0] + "!" + symbols[1]),
      )
    symbols if symbols.length() == 1 =>
      if symbols[0] != decl.name {
        builder.write_string(
          "，外部名是" + string_plain_literal(symbols[0]),
        )
      }
    _ => ()
  }
  builder.write_string("。")
  builder.to_string()
}

///|
fn single_return_body(block : @ast.Block) -> @ast.Expr? {
  if block.stmts.length() == 1 && block.tail is None {
    match block.stmts[0].kind {
      @ast.StmtKind::Return(Some(value)) => Some(value)
      _ => None
    }
  } else {
    None
  }
}

///|
fn append_function_item_lines(
  ctx : FormatContext,
  decl : @ast.FunctionDecl,
  level : Int,
  lines : Array[String],
) -> Unit {
  match decl.kind {
    @ast.FunctionKind::Extern =>
      lines.push(line_text(level, extern_function_text(ctx, decl, level)))
    _ => {
      let header = function_header_text(ctx, decl, level)
      match decl.body {
        Some(body) => {
          if body.stmts.length() == 0 && body.tail is None {
            lines.push(line_text(level, header + "。"))
          } else {
            lines.push(line_text(level, header + "："))
            append_block_lines(ctx, body, level + 1, lines)
          }
        }
        None => lines.push(line_text(level, header + "。"))
      }
    }
  }
}

///|
fn append_impl_method_lines(
  ctx : FormatContext,
  method : @ast.FunctionDecl,
  level : Int,
  lines : Array[String],
  is_last : Bool,
) -> Unit {
  let header = function_header_text(ctx, method, level)
  match method.body {
    Some(body) => match single_return_body(body) {
      Some(value) => {
        let terminator = if is_last { "。" } else { "；" }
        lines.push(
          line_text(
            level,
            header + "，返回" + expr_text(ctx, value, level) + terminator,
          ),
        )
      }
      None => {
        lines.push(line_text(level, header + "："))
        append_block_lines(ctx, body, level + 1, lines)
        if !is_last {
          append_group_terminator(lines, "；")
        }
      }
    }
    None => lines.push(line_text(level, header + "。"))
  }
}

///|
fn trait_method_text(method : @ast.MethodSig) -> String {
  let rendered = method.name + "函数" + params_decl_clause(method.params)
  match method.return_type {
    Some(ty) => rendered + "，返回" + type_text(ty)
    None => rendered
  }
}

///|
fn struct_decl_text(ctx : FormatContext, decl : @ast.StructDecl) -> String {
  for field in decl.fields {
    remember_field(ctx, field.name)
  }
  let prefix = visibility_prefix(decl.visibility)
  let type_clause = type_params_clause(decl.type_params)
  let head = if type_clause.length() == 0 {
    prefix + decl.name
  } else {
    prefix + decl.name + type_clause + "，"
  }
  if decl.fields.length() == 0 {
    head + "没有字段。"
  } else {
    let fields : Array[String] = []
    for field in decl.fields {
      fields.push(
        if is_implicit_any(field.type_expr) {
          field.name
        } else {
          field.name + "（" + type_text(field.type_expr) + "）"
        },
      )
    }
    head + "由" + fields.join("、") + "组成。"
  }
}

///|
fn enum_variant_names_text(decl : @ast.EnumDecl) -> String {
  let names : Array[String] = []
  for variant in decl.variants {
    names.push(variant.name)
  }
  names.join("、")
}

///|
fn append_enum_lines(
  ctx : FormatContext,
  decl : @ast.EnumDecl,
  is_error : Bool,
  level : Int,
  lines : Array[String],
) -> Unit {
  for variant in decl.variants {
    match variant.payload {
      @ast.EnumPayload::Record(fields) =>
        for field in fields {
          remember_field(ctx, field.name)
        }
      _ => ()
    }
  }
  let type_clause = type_params_clause(decl.type_params)
  if is_error {
    let prefix = visibility_prefix(decl.visibility)
    let head = if type_clause.length() == 0 {
      prefix + "错误类型" + decl.name
    } else {
      prefix + "错误类型" + decl.name + type_clause + "，"
    }
    lines.push(
      line_text(
        level,
        head + "分为" + enum_variant_names_text(decl) + "。",
      ),
    )
  } else {
    let prefix = visibility_prefix(decl.visibility)
    let head = if type_clause.length() == 0 {
      prefix + decl.name
    } else {
      prefix + decl.name + type_clause + "，"
    }
    lines.push(
      line_text(
        level,
        head + "分为" + enum_variant_names_text(decl) + "。",
      ),
    )
  }
  for variant in decl.variants {
    let fields : Array[@ast.FieldDecl] = match variant.payload {
      @ast.EnumPayload::Record(values) => values
      @ast.EnumPayload::Unit => []
      @ast.EnumPayload::Tuple(_) =>
        abort(formatter_failure_text(decl.meta, "SunLot 枚举载荷只支持记录字段。"))
    }
    if fields.length() > 0 {
      flush_trivia_before(
        ctx,
        lines,
        variant.meta.span.start.line,
        level,
      )
      let rendered : Array[String] = []
      for field in fields {
        rendered.push(
          if is_implicit_any(field.type_expr) {
            field.name
          } else {
            field.name + "（" + type_text(field.type_expr) + "）"
          },
        )
      }
      lines.push(
        line_text(
          level,
          variant.name + "带有" + rendered.join("、") + "。",
        ),
      )
    }
  }
}

///|
fn append_trait_lines(
  ctx : FormatContext,
  decl : @ast.TraitDecl,
  level : Int,
  lines : Array[String],
) -> Unit {
  let prefix = visibility_prefix(decl.visibility)
  let type_clause = type_params_clause(decl.type_params)
  let header = if type_clause.length() == 0 {
    prefix + decl.name + "特质要求："
  } else {
    prefix + decl.name + "特质" + type_clause + "要求："
  }
  lines.push(line_text(level, header))
  if decl.methods.length() == 0 {
    lines.push(line_text(level + 1, "。"))
    return
  }
  for index, method in decl.methods {
    let suffix = if index + 1 == decl.methods.length() { "。" } else { "；" }
    lines.push(
      line_text(level + 1, trait_method_text(method) + suffix),
    )
  }
  let _ = ctx
}

///|
fn append_impl_lines(
  ctx : FormatContext,
  decl : @ast.ImplDecl,
  level : Int,
  lines : Array[String],
) -> Unit {
  let for_type = type_text(decl.for_type)
  let header = match decl.trait_type {
    Some(trait_type) =>
      "为" + for_type + "实现" + type_text(trait_type) + "如下："
    None => "为" + for_type + "实现如下："
  }
  lines.push(line_text(level, header))
  for index, method in decl.methods {
    append_impl_method_lines(
      ctx,
      method,
      level + 1,
      lines,
      index + 1 == decl.methods.length(),
    )
  }
  if decl.methods.length() == 0 {
    lines.push(line_text(level, "。"))
  }
}

///|
fn append_refined_type_lines(
  ctx : FormatContext,
  decl : @ast.RefinedTypeDecl,
  level : Int,
  lines : Array[String],
) -> Unit {
  let timing = if decl.compile_time { "编译时校验" } else { "运行时校验" }
  lines.push(
    line_text(
      level,
      decl.name + "基于" + type_text(decl.base_type) + "，" + decl.value_name +
      "在" + timing + "：",
    ),
  )
  append_block_lines(ctx, decl.body, level + 1, lines)
}

///|
fn append_test_decl_lines(
  ctx : FormatContext,
  decl : @ast.TestDecl,
  level : Int,
  lines : Array[String],
) -> Unit {
  let builder = StringBuilder()
  builder.write_string("测试")
  builder.write_string(string_plain_literal(decl.name))
  if decl.filter.ignored {
    builder.write_string("，忽略，")
  } else if decl.filter.expects_failure {
    builder.write_string("，期望失败，")
  }
  builder.write_string("如下：")
  if decl.body.stmts.length() == 0 && decl.body.tail is None {
    builder.write_string("。")
    lines.push(line_text(level, builder.to_string()))
  } else {
    lines.push(line_text(level, builder.to_string()))
    append_block_lines(ctx, decl.body, level + 1, lines)
  }
}

///|
fn append_type_alias_lines(
  decl : @ast.TypeAliasDecl,
  level : Int,
  lines : Array[String],
) -> Unit {
  let prefix = visibility_prefix(decl.visibility)
  match decl.target.kind {
    @ast.TypeKind::Map(key, value) =>
      lines.push(
        line_text(
          level,
          prefix + decl.name + "将" + type_text(key) + "映射到" +
          type_text(value) + "。",
        ),
      )
    _ => abort(formatter_failure_text(decl.meta, "SunLot 类型别名只支持映射类型。"))
  }
}

///|
fn append_top_item_lines(
  ctx : FormatContext,
  item : @ast.TopItem,
  level : Int,
  lines : Array[String],
) -> Unit {
  flush_trivia_before(ctx, lines, item.meta.span.start.line, level)
  match item.kind {
    @ast.TopItemKind::Import(decl) => {
      let path = decl.path.replace_all(old="/", new="·")
      let alias = match decl.package_alias {
        Some(name) => "为" + name
        None => ""
      }
      lines.push(line_text(level, "引入《" + path + "》" + alias + "。"))
    }
    @ast.TopItemKind::Function(decl) =>
      append_function_item_lines(ctx, decl, level, lines)
    @ast.TopItemKind::Struct(decl) =>
      lines.push(line_text(level, struct_decl_text(ctx, decl)))
    @ast.TopItemKind::Enum(decl) =>
      append_enum_lines(ctx, decl, false, level, lines)
    @ast.TopItemKind::ErrorType(decl) =>
      append_enum_lines(ctx, decl, true, level, lines)
    @ast.TopItemKind::Trait(decl) =>
      append_trait_lines(ctx, decl, level, lines)
    @ast.TopItemKind::Impl(decl) =>
      append_impl_lines(ctx, decl, level, lines)
    @ast.TopItemKind::TypeAlias(decl) =>
      append_type_alias_lines(decl, level, lines)
    @ast.TopItemKind::VarDecl(decl) => {
      let prefix = visibility_prefix(decl.visibility)
      let annotation = if decl.pattern is None {
        annotation_suffix(decl.type_expr)
      } else {
        ""
      }
      let value = match decl.value {
        Some(expr) => expr_text(ctx, expr, level)
        None => ""
      }
      if decl.pattern is None && decl.value is Some(_) {
        lines.push(
          line_text(level, prefix + decl.name + annotation + "为" + value + "。"),
        )
      }
    }
    @ast.TopItemKind::ConstDecl(decl) => {
      let prefix = visibility_prefix(decl.visibility)
      lines.push(
        line_text(
          level,
          prefix + "固定" + decl.name + annotation_suffix(decl.type_expr) +
          "为" + expr_text(ctx, decl.value, level) + "。",
        ),
      )
    }
    @ast.TopItemKind::Statement(stmt) =>
      append_statement_lines(ctx, stmt, level, lines, "。")
    @ast.TopItemKind::PublicList(names) =>
      lines.push(line_text(level, "本模块公开" + names.join("、") + "。"))
    @ast.TopItemKind::ModuleInit(block) => {
      lines.push(line_text(level, "模块初始化："))
      append_block_lines(ctx, block, level + 1, lines)
    }
    @ast.TopItemKind::RefinedType(decl) =>
      append_refined_type_lines(ctx, decl, level, lines)
    @ast.TopItemKind::Test(decl) =>
      append_test_decl_lines(ctx, decl, level, lines)
    @ast.TopItemKind::Using(decl) =>
      lines.push(line_text(level, "再导出：" + using_decl_text(decl) + "。"))
  }
}

///|
fn using_decl_text(decl : @ast.UsingDecl) -> String {
  let parts : Array[String] = []
  for name in decl.values {
    parts.push(name)
  }
  for name in decl.types {
    parts.push("类型 " + name)
  }
  for name in decl.traits {
    parts.push("特质 " + name)
  }
  "从“" + decl.path + "”再导出 " + parts.join("、")
}
