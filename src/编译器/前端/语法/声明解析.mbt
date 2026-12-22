///|
fn Parser::parse_top_item(self : Parser) -> @ast.TopItem raise @pub.CompileError {
  self.scanner.skip_trivia()
  let start = self.scanner.position()
  self.last_terminated = false
  self.quote_terminal = false
  if self.scanner.at_text("引入") || (self.scanner.at_text("引") &&
    !self.scanner.at_text("引入")) {
    let decl = self.parse_import()
    let meta = decl.meta
    return {
      kind: @ast.TopItemKind::Import(decl),
      meta: meta,
    }
  }
  if self.scanner.at_text("本模块") {
    return self.parse_public_list()
  }
  if self.scanner.at_text("模块初始化") {
    return self.parse_module_init()
  }
  if self.scanner.at_text("测试") {
    return self.parse_test_decl(start)
  }
  if self.scanner.at_text("为") {
    return self.parse_impl_decl(start)
  }
  if self.scanner.at_text("按") {
    let stmt = self.parse_pattern_classification_stmt()
    let meta = stmt.meta
    self.last_terminated = true
    return {
      kind: @ast.TopItemKind::Statement(stmt),
      meta: meta,
    }
  }
  let mut visibility = @ast.Visibility::Private
  if self.scanner.consume_text("公开") {
    visibility = @ast.Visibility::Public
  }
  if self.scanner.at_text("错误类型") {
    return self.parse_enum_decl_from_keyword(visibility, true, start)
  }
  // 固定名称的前置写法：固定<名称>为值。
  if self.scanner.at_text("固定") {
    let fixed_start = self.scanner.position()
    ignore(self.scanner.consume_text("固定"))
    self.scanner.skip_trivia()
    let fixed_name = self.scanner.parse_long_name(["为", "（"])
    if fixed_name.length() == 0 {
      self.error_at(fixed_start, @pub.SL_SYNTAX, "固定名称声明缺少名称。")
    }
    let fixed_type = self.parse_type_annotation_after_name()
    self.register_name(fixed_name)
    self.expect("为", "固定名称声明缺少关键字「为」。")
    let fixed_value = self.parse_expression()
    self.expect("。", "固定名称声明缺少收束句号「。」。")
    self.last_terminated = true
    let fixed_meta = self.meta_from(fixed_start)
    let fixed_decl : @ast.ConstDecl = {
      name: fixed_name,
      type_expr: fixed_type,
      value: fixed_value,
      visibility: visibility,
      meta: fixed_meta,
    }
    return {
      kind: @ast.TopItemKind::ConstDecl(fixed_decl),
      meta: fixed_meta,
    }
  }
  // 顶层字面量、数字或引语注释语句直接从表达式入口解析。
  self.scanner.skip_trivia()
  let direct_statement = match self.scanner.peek_raw() {
    Some(ch) => @lex.is_ascii_digit(ch) || ch == '“' || ch == '‘'
    None => false
  }
  if direct_statement {
    let stmt = self.parse_statement()
    let meta = stmt.meta
    return {
      kind: @ast.TopItemKind::Statement(stmt),
      meta: meta,
    }
  }
  // 名称开头的声明或语句：顶层名称按声明结构关键字定界。
  let top_mark = self.scanner.mark()
  self.scanner.skip_trivia()
  let name = self.scanner.parse_long_name([
    "函数", "由外部提供", "特质", "具有类型参数", "由", "分为", "将", "基于",
    "没有字段", "固定", "变为", "增加", "加上", "追加", "末尾", "成为", "为",
    "没有",
  ])
  if name.length() == 0 {
    self.error_at(start, @pub.SL_SYNTAX, "顶层项缺少名称或声明关键字。")
  }
  // 名称后的圆括号类型标注只属于变量与固定名称声明；先于关键字跳过读取。
  let annotation_mark = self.scanner.mark()
  let early_type_ann = self.parse_type_annotation_after_name()
  if self.scanner.at_text("固定") {
    return self.parse_const_decl_rest(name, early_type_ann, visibility, start)
  }
  if self.scanner.at_text("为") {
    return self.parse_global_var_from_name(name, early_type_ann, visibility, start)
  }
  self.scanner.restore(annotation_mark)
  if self.scanner.at_text("函数") {
    ignore(self.scanner.consume_text("函数"))
    let mut function_type_params : Array[@ast.TypeParam] = []
    if self.scanner.consume_text("具有类型参数") {
      function_type_params = self.parse_type_params()
      ignore(self.scanner.consume_char_if('，'))
    }
    return self.parse_function_decl_rest(
      name,
      function_type_params,
      visibility,
      start,
      @ast.FunctionKind::Normal,
    )
  }
  if self.scanner.at_text("由外部提供") {
    return self.parse_extern_function_rest(name, visibility, start)
  }
  if self.scanner.at_text("特质") {
    return self.parse_trait_decl_rest(name, visibility, start)
  }
  let mut type_params : Array[@ast.TypeParam] = []
  if self.scanner.consume_text("具有类型参数") {
    type_params = self.parse_type_params()
    ignore(self.scanner.consume_char_if('，'))
    if self.scanner.at_text("函数") {
      ignore(self.scanner.consume_text("函数"))
      return self.parse_function_decl_rest(name, type_params, visibility, start, @ast.FunctionKind::Normal)
    }
    if self.scanner.at_text("由外部提供") {
      return self.parse_extern_function_rest(name, visibility, start)
    }
    if self.scanner.at_text("分为") {
      return self.parse_enum_decl_rest(name, type_params, visibility, false, start)
    }
    return self.parse_record_decl_rest(name, type_params, visibility, start)
  }
  if self.scanner.at_text("由") || self.scanner.at_text("有") ||
    self.scanner.at_text("没有字段") {
    return self.parse_record_decl_rest(name, type_params, visibility, start)
  }
  if self.scanner.at_text("分为") {
    return self.parse_enum_decl_rest(name, type_params, visibility, false, start)
  }
  if self.scanner.at_text("将") {
    return self.parse_map_alias_from_name(name, visibility, start)
  }
  if self.scanner.at_text("的") {
    let mark = self.scanner.mark()
    ignore(self.scanner.consume_text("的"))
    if self.scanner.consume_text("键是") {
      let key_type = self.parse_type()
      self.expect("，", "映射类型定义缺少逗号「，」。")
      self.expect("值是", "映射类型定义缺少「值是」。")
      let value_type = self.parse_type()
      self.expect("。", "映射类型定义缺少收束句号「。」。")
      self.last_terminated = true
      let meta = self.meta_from(start)
      let target : @ast.TypeExpr = {
        kind: @ast.TypeKind::Map(key_type, value_type),
        meta: meta,
      }
      let alias_decl : @ast.TypeAliasDecl = {
        name: name,
        type_params: [],
        target: target,
        visibility: visibility,
        meta: meta,
      }
      return {
        kind: @ast.TopItemKind::TypeAlias(alias_decl),
        meta: meta,
      }
    }
    self.scanner.restore(mark)
  }
  if self.scanner.at_text("基于") {
    return self.parse_refined_type_decl(name, start)
  }
  let name_chars = name.to_array()
  let mut you_index = -1
  for index, ch in name_chars {
    if ch == '有' {
      you_index = index
    }
  }
  if you_index > 0 && you_index + 1 < name_chars.length() {
    let record_name = String::from_array(name_chars[0:you_index])
    self.scanner.restore(top_mark)
    self.scanner.advance_count(you_index)
    if self.scanner.at_text_no_trivia("有") {
      let mark = self.scanner.mark()
      if self.scanner.consume_text("有") {
        let after_char = self.scanner.peek_raw()
        let valid_field = match after_char {
          Some(ch) => @lex.is_han(ch)
          None => false
        }
        self.scanner.restore(mark)
        if valid_field {
          return self.parse_record_decl_rest(
            record_name,
            type_params,
            visibility,
            start,
          )
        }
      } else {
        self.scanner.restore(mark)
      }
    }
  }
  self.scanner.restore(top_mark)
  let stmt = self.parse_statement()
  let meta = stmt.meta
  {
    kind: @ast.TopItemKind::Statement(stmt),
    meta: meta,
  }
}

///|
fn Parser::parse_import(self : Parser) -> @ast.ImportDecl raise @pub.CompileError {
  let start = self.scanner.position()
  if !self.scanner.consume_text("引入") {
    self.expect("引", "此处应为关键字「引入」或「引」。")
  }
  self.expect("《", "引入语句缺少模块名左书名号「《」。")
  let path_chars : Array[Char] = []
  let mut closed = false
  while !closed {
    match self.scanner.peek_raw() {
      None => self.error_at(start, @pub.SL_SYNTAX, "模块名缺少右书名号「》」。")
      Some('》') => {
        ignore(self.scanner.advance_raw())
        closed = true
      }
      Some(_) => {
        match self.scanner.advance_raw() {
          Some(ch) => path_chars.push(ch)
          None => ()
        }
      }
    }
  }
  let raw_path = String::from_array(path_chars[:])
  // 中文模块名中的间隔号对应包路径分隔符。
  let path = raw_path.replace_all(old="·", new="/")
  let mut alias_name : String? = None
  if self.scanner.consume_text("为") {
    alias_name = Some(self.parse_name([], "引入别名缺少名称。"))
  }
  self.expect("。", "引入语句缺少收束句号「。」。")
  let meta = self.meta_from(start)
  self.last_terminated = true
  {
    path: path,
    package_alias: alias_name,
    member_aliases: [],
    kind: @ast.ImportKind::Normal,
    meta: meta,
  }
}

///|
fn Parser::parse_public_list(self : Parser) -> @ast.TopItem raise @pub.CompileError {
  let start = self.scanner.position()
  self.expect("本模块", "此处应为「本模块公开」。")
  self.expect("公开", "此处应为「本模块公开」。")
  let names : Array[String] = []
  let mut running = true
  while running {
    self.scanner.skip_trivia()
    let public_name = self.scanner.parse_long_name(["、", "。", "，"])
    if public_name.length() == 0 {
      self.error_at(start, @pub.SL_SYNTAX, "公开声明缺少名称。")
    }
    names.push(public_name)
    if self.scanner.consume_char_if('、') {
      continue
    }
    running = false
  }
  self.expect("。", "本模块公开声明缺少收束句号「。」。")
  let meta = self.meta_from(start)
  self.last_terminated = true
  {
    kind: @ast.TopItemKind::PublicList(names),
    meta: meta,
  }
}

///|
fn string_has_non_blank(text : String) -> Bool {
  for ch in text.to_array() {
    if ch != ' ' && ch != '\t' && ch != '\n' && ch != '\r' && ch != '　' {
      return true
    }
  }
  false
}

///|
fn Parser::parse_test_decl(self : Parser, start : @pub.SourcePos) -> @ast.TopItem raise @pub.CompileError {
  let base_indent = self.line_indent()
  self.expect("测试", "此处应为关键字「测试」。")
  self.scanner.skip_trivia()
  let name_start = self.scanner.position()
  if !(self.scanner.at_char('“') || self.scanner.at_char('‘')) {
    self.error_at(
      name_start,
      @pub.SL_SYNTAX,
      "测试声明缺少字符串形式的测试名称。",
    )
  }
  let test_name = self.parse_string_plain_text("测试声明缺少字符串形式的测试名称。")
  if !string_has_non_blank(test_name) {
    self.error_at(
      name_start,
      @pub.SL_SYNTAX,
      "测试名称不能为空：应至少包含一个非空白字符。",
    )
  }
  let mut ignored = false
  let mut expects_failure = false
  self.scanner.skip_trivia()
  if self.scanner.consume_char_if('，') {
    self.scanner.skip_trivia()
    let marker_start = self.scanner.position()
    if self.scanner.consume_text("忽略") {
      ignored = true
    } else if self.scanner.consume_text("期望失败") {
      expects_failure = true
    } else {
      self.error_at(
        marker_start,
        @pub.SL_SYNTAX,
        "测试声明缺少测试标记「忽略」或「期望失败」。",
      )
    }
    self.scanner.skip_trivia()
    if !self.scanner.consume_char_if('，') {
      self.error_here(@pub.SL_SYNTAX, "测试标记后缺少逗号「，」。")
    }
    self.scanner.skip_trivia()
    if self.scanner.at_text("忽略") || self.scanner.at_text("期望失败") {
      self.error_at(
        self.scanner.position(),
        @pub.SL_SYNTAX,
        "同一测试声明只能使用一个测试标记「忽略」或「期望失败」。",
      )
    }
  }
  self.expect("如下", "测试声明缺少关键字「如下」。")
  self.expect("：", "测试声明缺少冒号「：」。")
  let body = if self.scanner.at_char_raw('。') {
    ignore(self.scanner.consume_char_raw('。'))
    let body_meta = self.meta_from(start)
    let empty_block : @ast.Block = {
      stmts: [],
      tail: None,
      meta: body_meta,
    }
    empty_block
  } else {
    self.parse_group_after_colon(base_indent)
  }
  self.last_terminated = true
  let meta = self.meta_from(start)
  let test_filter : @ast.TestFilter = {
    ignored: ignored,
    expects_failure: expects_failure,
  }
  let decl : @ast.TestDecl = {
    name: test_name,
    filter: test_filter,
    body: body,
    meta: meta,
  }
  {
    kind: @ast.TopItemKind::Test(decl),
    meta: meta,
  }
}

///|
fn Parser::parse_module_init(self : Parser) -> @ast.TopItem raise @pub.CompileError {
  let start = self.scanner.position()
  let base_indent = self.line_indent()
  self.expect("模块初始化", "此处应为「模块初始化」。")
  self.expect("：", "模块初始化缺少冒号「：」。")
  let block = self.parse_group_after_colon(base_indent)
  let meta = self.meta_from(start)
  self.last_terminated = true
  {
    kind: @ast.TopItemKind::ModuleInit(block),
    meta: meta,
  }
}
