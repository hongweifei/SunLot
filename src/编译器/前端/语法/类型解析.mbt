///|
fn Parser::parse_enum_decl_from_keyword(
  self : Parser,
  visibility : @ast.Visibility,
  is_error : Bool,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  if is_error {
    self.expect("错误类型", "此处应为「错误类型」。")
  }
  self.scanner.skip_trivia()
  let name_start = self.scanner.position()
  let name = self.scanner.parse_long_name(["具有类型参数", "分为", "。", "、", "，"])
  if name.length() == 0 {
    self.error_at(name_start, @pub.SL_SYNTAX, "类型定义缺少名称。")
  }
  let mut type_params : Array[@ast.TypeParam] = []
  if self.scanner.consume_text("具有类型参数") {
    type_params = self.parse_type_params()
    ignore(self.scanner.consume_char_if('，'))
  }
  self.parse_enum_decl_after_name(name, type_params, visibility, is_error, start)
}

///|
fn Parser::parse_enum_decl_rest(
  self : Parser,
  name : String,
  type_params : Array[@ast.TypeParam],
  visibility : @ast.Visibility,
  is_error : Bool,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  self.parse_enum_decl_after_name(name, type_params, visibility, is_error, start)
}

///|
fn Parser::parse_enum_decl_after_name(
  self : Parser,
  name : String,
  type_params : Array[@ast.TypeParam],
  visibility : @ast.Visibility,
  is_error : Bool,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  self.expect("分为", "枚举或错误类型定义缺少关键字「分为」。")
  let variant_names : Array[String] = []
  let mut running = true
  while running {
    let variant_start = self.scanner.position()
    self.scanner.skip_trivia()
    let variant_name = self.scanner.parse_long_name(["、", "。", "，", "；"])
    if variant_name.length() == 0 {
      self.error_at(variant_start, @pub.SL_SYNTAX, "枚举定义缺少案例名。")
    }
    variant_names.push(variant_name)
    let _ = variant_start
    if self.scanner.consume_char_if('、') {
      continue
    }
    if self.scanner.consume_char_if('，') {
      continue
    }
    if self.scanner.consume_char_if('；') {
      running = false
      // 同一句内直接声明载荷：`结果分为成功、失败；成功带有值（数值）；...。`
      let mut payload_running = true
      while payload_running {
        self.parse_inline_payload_clause(variant_names)
        if self.scanner.consume_char_if('；') {
          continue
        }
        payload_running = false
      }
      return self.build_enum_item(name, type_params, visibility, is_error, variant_names, start)
    }
    running = false
  }
  self.expect("。", "枚举或错误类型定义缺少收束句号「。」。")
  self.last_terminated = true
  self.build_enum_item(name, type_params, visibility, is_error, variant_names, start)
}

///|
fn Parser::parse_inline_payload_clause(
  self : Parser,
  variant_names : Array[String],
) -> Unit raise @pub.CompileError {
  let start = self.scanner.position()
  let name = self.parse_name(["带有", "、", "。", "；"], "枚举载荷子句缺少案例名。")
  let mut found = false
  for variant_name in variant_names {
    if variant_name == name {
      found = true
    }
  }
  if !found {
    self.error_at(
      start,
      @pub.SL_SYNTAX,
      "枚举载荷子句的案例「\{name}」未在枚举中声明。",
    )
  }
  if self.scanner.consume_text("带有") {
    ignore(self.parse_payload_fields())
  } else {
    self.error_here(@pub.SL_SYNTAX, "枚举载荷子句缺少关键字「带有」。")
  }
}

///|
fn Parser::build_enum_item(
  self : Parser,
  name : String,
  type_params : Array[@ast.TypeParam],
  visibility : @ast.Visibility,
  is_error : Bool,
  variant_names : Array[String],
  start : @pub.SourcePos,
) -> @ast.TopItem {
  let variants : Array[@ast.EnumVariantDecl] = []
  for variant_name in variant_names {
    let meta = self.meta_from(start)
    variants.push({
      name: variant_name,
      payload: @ast.EnumPayload::Unit,
      meta: meta,
    })
  }
  let meta = self.meta_from(start)
  let actual_visibility = if visibility == @ast.Visibility::Public {
    @ast.Visibility::PublicAll
  } else {
    visibility
  }
  self.enum_types.push(name)
  let enum_decl : @ast.EnumDecl = {
    name: name,
    type_params: type_params,
    variants: variants,
    visibility: actual_visibility,
    derives: [],
    is_error: is_error,
    meta: meta,
  }
  if is_error {
    {
      kind: @ast.TopItemKind::ErrorType(enum_decl),
      meta: meta,
    }
  } else {
    {
      kind: @ast.TopItemKind::Enum(enum_decl),
      meta: meta,
    }
  }
}

///|
fn Parser::parse_record_decl_rest(
  self : Parser,
  name : String,
  type_params : Array[@ast.TypeParam],
  visibility : @ast.Visibility,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  let fields : Array[@ast.FieldDecl] = []
  if self.scanner.consume_text("没有字段") {
    // 空记录
  } else if self.scanner.consume_text("由") {
    fields.append(self.parse_payload_fields())
    self.expect("组成", "记录定义缺少关键字「组成」。")
  } else if self.scanner.consume_text("有") {
    fields.append(self.parse_payload_fields())
  } else {
    self.expect("由", "记录定义缺少「由……组成」、「有」或「没有字段」。")
  }
  self.expect("。", "记录定义缺少收束句号「。」。")
  let meta = self.meta_from(start)
  self.last_terminated = true
  let actual_visibility = if visibility == @ast.Visibility::Public {
    @ast.Visibility::PublicAll
  } else {
    visibility
  }
  self.record_types.push(name)
  let struct_decl : @ast.StructDecl = {
    name: name,
    type_params: type_params,
    fields: fields,
    visibility: actual_visibility,
    derives: [],
    meta: meta,
  }
  {
    kind: @ast.TopItemKind::Struct(struct_decl),
    meta: meta,
  }
}

///|
fn Parser::parse_map_alias_from_name(
  self : Parser,
  name : String,
  visibility : @ast.Visibility,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  self.expect("将", "映射类型定义缺少关键字「将」。")
  let key_type = self.parse_type()
  self.expect("映射到", "映射类型定义缺少「映射到」。")
  let value_type = self.parse_type()
  self.expect("。", "映射类型定义缺少收束句号「。」。")
  let meta = self.meta_from(start)
  self.last_terminated = true
  let target : @ast.TypeExpr = {
    kind: @ast.TypeKind::Map(key_type, value_type),
    meta: meta,
  }
  self.map_types.push(name)
  let alias_decl : @ast.TypeAliasDecl = {
    name: name,
    type_params: [],
    target: target,
    visibility: visibility,
    meta: meta,
  }
  {
    kind: @ast.TopItemKind::TypeAlias(alias_decl),
    meta: meta,
  }
}

///|
fn Parser::parse_refined_type_decl(
  self : Parser,
  name : String,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  let base_indent = self.line_indent()
  self.expect("基于", "细化类型定义缺少关键字「基于」。")
  let base_type = self.parse_type()
  self.expect("，", "细化类型定义缺少逗号「，」。")
  let value_name = self.parse_name(["在"], "细化类型定义缺少受事名称。")
  self.expect("在", "细化类型定义缺少关键字「在」。")
  let compile_time = if self.scanner.consume_text("编译时校验") {
    true
  } else if self.scanner.consume_text("运行时校验") {
    false
  } else {
    self.error_here(@pub.SL_SYNTAX, "细化类型定义缺少校验时机「编译时校验」或「运行时校验」。")
  }
  self.expect("：", "细化类型定义缺少冒号「：」。")
  let body = self.parse_group_after_colon(base_indent)
  let meta = self.meta_from(start)
  self.last_terminated = true
  let decl : @ast.RefinedTypeDecl = {
    name: name,
    type_params: [],
    base_type: base_type,
    value_name: value_name,
    compile_time: compile_time,
    body: body,
    meta: meta,
  }
  {
    kind: @ast.TopItemKind::RefinedType(decl),
    meta: meta,
  }
}

///|
fn Parser::parse_type_params(self : Parser) -> Array[@ast.TypeParam] raise @pub.CompileError {
  let params : Array[@ast.TypeParam] = []
  let mut running = true
  while running {
    let start = self.scanner.position()
    self.scanner.skip_trivia()
    let name = self.scanner.parse_long_name([
      "属于", "、", "，", "接受", "返回", "如下", "分为", "由", "没有字段",
      "将", "基于", "返回类型为", "返回类型是", "可能失败", "：",
    ])
    if name.length() == 0 {
      self.error_at(start, @pub.SL_SYNTAX, "类型参数缺少名称。")
    }
    self.register_name(name)
    let constraints : Array[@ast.TypeExpr] = []
    if self.scanner.consume_text("属于") {
      let mut trait_running = true
      while trait_running {
        let (package_alias, trait_name) = self.parse_qualified_type_name()
        let ty : @ast.TypeExpr = {
          kind: @ast.TypeKind::Named(trait_name, package_alias, []),
          meta: self.meta_from(start),
        }
        constraints.push(ty)
        if self.scanner.consume_text("和") {
          continue
        }
        trait_running = false
      }
    }
    params.push({
      name: name,
      constraints: constraints,
      meta: self.meta_from(start),
    })
    if self.scanner.consume_char_if('、') {
      continue
    }
    running = false
  }
  params
}

///|
/// 解析类型名（可带模块限定 `模块名·类型名`）。
fn Parser::parse_qualified_type_name(self : Parser) -> (String?, String) raise @pub.CompileError {
  self.scanner.skip_trivia()
  let start = self.scanner.position()
  let stops = [
    "·", "、", "，", "。", "）", "：", "属于", "和", "映射到", "；", "】",
    "实现", "如下", "可能失败", "要求",
  ]
  let first = self.scanner.parse_long_name(stops)
  if first.length() == 0 {
    self.error_at(start, @pub.SL_SYNTAX, "此处应为类型名。")
  }
  if self.scanner.consume_char_if('·') {
    self.scanner.skip_trivia()
    let member_start = self.scanner.position()
    let member_name = self.scanner.parse_long_name(stops)
    if member_name.length() == 0 {
      self.error_at(member_start, @pub.SL_SYNTAX, "限定类型名缺少成员名称。")
    }
    (Some(first), member_name)
  } else {
    (None, first)
  }
}

///|
/// 解析类型表达式。
fn Parser::parse_type(self : Parser) -> @ast.TypeExpr raise @pub.CompileError {
  self.scanner.skip_trivia()
  let start = self.scanner.position()
  if self.scanner.consume_text("表") {
    if self.consume_paren_raw_if('（') {
      let inner = self.parse_type()
      self.expect_paren_raw('）', "表元素类型缺少右括号「）」。")
      let meta = self.meta_from(start)
      let ty : @ast.TypeExpr = {
        kind: @ast.TypeKind::Array(inner),
        meta: meta,
      }
      return ty
    }
    let meta = self.meta_from(start)
    let any_ty : @ast.TypeExpr = {
      kind: @ast.TypeKind::Named("表", None, []),
      meta: meta,
    }
    return any_ty
  }
  if self.scanner.consume_text("映射") {
    if self.consume_paren_raw_if('（') {
      let key_type = self.parse_type()
      self.expect("，", "映射类型缺少逗号「，」。")
      let value_type = self.parse_type()
      self.expect_paren_raw('）', "映射类型缺少右括号「）」。")
      let meta = self.meta_from(start)
      let ty : @ast.TypeExpr = {
        kind: @ast.TypeKind::Map(key_type, value_type),
        meta: meta,
      }
      return ty
    }
    let meta = self.meta_from(start)
    let any_ty : @ast.TypeExpr = {
      kind: @ast.TypeKind::Named("映射", None, []),
      meta: meta,
    }
    return any_ty
  }
  if self.scanner.consume_text("元组") {
    self.scanner.skip_space()
    let round_tuple = self.scanner.at_char_raw('（')
    if self.scanner.consume_char_raw('（') || self.scanner.consume_char_raw('【') {
      let items : Array[@ast.TypeExpr] = []
      let closing = if round_tuple {
        '）'
      } else {
        '】'
      }
      if !self.scanner.consume_char_raw(closing) {
        let mut running = true
        while running {
          items.push(self.parse_type())
          if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
            continue
          }
          self.expect_paren_raw(closing, "元组类型缺少右括号。")
          running = false
        }
      }
      let meta = self.meta_from(start)
      let ty : @ast.TypeExpr = {
        kind: @ast.TypeKind::Tuple(items),
        meta: meta,
      }
      return ty
    }
    let meta = self.meta_from(start)
    let any_ty : @ast.TypeExpr = {
      kind: @ast.TypeKind::Named("元组", None, []),
      meta: meta,
    }
    return any_ty
  }
  if self.scanner.consume_text("可选") {
    self.expect_paren_raw('（', "可选类型缺少左括号「（」。")
    let inner = self.parse_type()
    self.expect_paren_raw('）', "可选类型缺少右括号「）」。")
    let meta = self.meta_from(start)
    let ty : @ast.TypeExpr = {
      kind: @ast.TypeKind::Option(inner),
      meta: meta,
    }
    return ty
  }
  if self.scanner.consume_text("成败") {
    self.expect_paren_raw('（', "成败类型缺少左括号「（」。")
    let ok_type = self.parse_type()
    if !(self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，')) {
      self.error_here(@pub.SL_SYNTAX, "成败类型缺少类型分隔标点「、」或「，」。")
    }
    let err_type = self.parse_type()
    self.expect_paren_raw('）', "成败类型缺少右括号「）」。")
    let meta = self.meta_from(start)
    let ty : @ast.TypeExpr = {
      kind: @ast.TypeKind::Result(ok_type, err_type),
      meta: meta,
    }
    return ty
  }
  if self.scanner.consume_text("函数类型") {
    let params : Array[@ast.TypeExpr] = []
    if self.scanner.consume_text("接受") {
      let mut running = true
      while running {
        params.push(self.parse_type())
        self.scanner.skip_trivia()
        if self.scanner.at_text("返回") {
          running = false
        } else {
          let had_separator = self.scanner.consume_char_if('、') ||
            self.scanner.consume_char_if('，')
          self.scanner.skip_trivia()
          if !had_separator || self.scanner.at_text("返回") {
            running = false
          }
        }
      }
    } else if self.consume_paren_raw_if('（') {
      if !self.consume_paren_raw_if('）') {
        let mut running = true
        while running {
          params.push(self.parse_type())
          if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
            continue
          }
          self.expect_paren_raw('）', "函数类型参数缺少右括号「）」。")
          running = false
        }
      }
    }
    if !self.scanner.consume_text("返回") {
      ignore(self.scanner.consume_char_if('到'))
    }
    let ret = self.parse_type()
    let meta = self.meta_from(start)
    let ty : @ast.TypeExpr = {
      kind: @ast.TypeKind::Function(params, Some(ret)),
      meta: meta,
    }
    return ty
  }
  if self.consume_paren_raw_if('（') {
    if self.consume_paren_raw_if('）') {
      let meta = self.meta_from(start)
      let ty : @ast.TypeExpr = { kind: @ast.TypeKind::Unit, meta: meta }
      return ty
    }
    let first = self.parse_type()
    if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
      let items : Array[@ast.TypeExpr] = [first]
      let mut running = true
      while running {
        items.push(self.parse_type())
        if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
          continue
        }
        self.expect_paren_raw('）', "元组类型缺少右括号「）」。")
        running = false
      }
      let meta = self.meta_from(start)
      let ty : @ast.TypeExpr = {
        kind: @ast.TypeKind::Tuple(items),
        meta: meta,
      }
      return ty
    }
    self.expect_paren_raw('）', "类型缺少右括号「）」。")
    return first
  }
  let (package_alias, name) = self.parse_qualified_type_name()
  let args : Array[@ast.TypeExpr] = []
  if self.scanner.consume_char_if('【') {
    if !self.scanner.consume_char_if('】') {
      let mut running = true
      while running {
        args.push(self.parse_type())
        if self.scanner.consume_char_if('、') || self.scanner.consume_char_if('，') {
          continue
        }
        self.expect("】", "类型实参缺少右方括号「】」。")
        running = false
      }
    }
  }
  let meta = self.meta_from(start)
  if package_alias is None && args.length() == 0 && name == "自身类型" {
    let ty : @ast.TypeExpr = { kind: @ast.TypeKind::SelfType, meta: meta }
    return ty
  }
  let mapped = if package_alias is None && args.length() == 0 {
    match name {
      "空" => "Unit"
      "真伪" => "Bool"
      "数值" => "Double"
      "单精度数值" => "Float"
      "整数" => "Int32"
      "长整数" => "Int64"
      "字节" => "Byte"
      "文本" => "String"
      "字符" => "Char"
      "字节串" => "Bytes"
      "地址" => "Address"
      "任意" => "Any"
      "错误" => "Error"
      "数据" => "Json"
      "正则" => "Regex"
      "八位有符号整数" => "Int8"
      "八位无符号整数" => "Byte"
      "十六位有符号整数" => "Int16"
      "十六位无符号整数" => "UInt16"
      "三十二位有符号整数" => "Int32"
      "三十二位无符号整数" => "UInt32"
      "六十四位有符号整数" => "Int64"
      "六十四位无符号整数" => "UInt64"
      _ => name
    }
  } else {
    name
  }
  if package_alias is None && args.length() == 0 && mapped == "Unit" {
    let ty : @ast.TypeExpr = { kind: @ast.TypeKind::Unit, meta: meta }
    return ty
  }
  let ty : @ast.TypeExpr = {
    kind: @ast.TypeKind::Named(mapped, package_alias, args),
    meta: meta,
  }
  ty
}
