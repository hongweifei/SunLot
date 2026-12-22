///|
/// SunLot 中文表层语法分析器（雅言体系）。
/// 采用字符级上下文分析：冒号语句组、逗号与分号分隔、句号收束，
/// 名称按最长已登记名称优先匹配，全角标点与中文关键字。

///|
priv struct Parser {
  file : String
  source : String
  scanner : @lex.Scanner
  mut last_terminated : Bool
  mut quote_terminal : Bool
  mut last_enum_index : Int?
  mut suppress_designator : Bool
  record_types : Array[String]
  map_types : Array[String]
  enum_types : Array[String]
  field_names : Array[String]
  function_names : Array[String]
  function_arities : Array[(String, Int)]
  mut suppress_pattern_fields : Bool
  mut suppress_postfix_not : Bool
  mut disambiguate_output : Bool
}

///|
fn Parser::new(file : String, source : String) -> Parser {
  let parser : Parser = {
    file: file,
    source: source,
    scanner: @lex.Scanner::new(file, source),
    last_terminated: false,
    quote_terminal: false,
    last_enum_index: None,
    suppress_designator: false,
    record_types: [],
    map_types: [],
    enum_types: [],
    field_names: [],
    function_names: @lex.collect_registered_function_names(source),
    function_arities: @lex.collect_function_arities(source),
    suppress_pattern_fields: false,
    suppress_postfix_not: false,
    disambiguate_output: false,
  }
  for (name, _) in builtin_signatures() {
    parser.scanner.register_function_name(name)
  }
  parser
}

///|
fn[T] Parser::error_at(
  self : Parser,
  pos : @pub.SourcePos,
  code : String,
  message : String,
) -> T raise @pub.CompileError {
  @pub.raise_error_in_source(self.file, self.source, pos, code, message)
}

///|
fn[T] Parser::error_here(
  self : Parser,
  code : String,
  message : String,
) -> T raise @pub.CompileError {
  self.error_at(self.scanner.position(), code, message)
}

///|
fn Parser::meta_from(self : Parser, start : @pub.SourcePos) -> @ast.NodeMeta {
  @ast.meta_of(self.file, @ast.SunLot, start, self.scanner.position())
}

///|
fn Parser::meta_between(
  self : Parser,
  start : @pub.SourcePos,
  end : @pub.SourcePos,
) -> @ast.NodeMeta {
  @ast.meta_of(self.file, @ast.SunLot, start, end)
}

///|
fn Parser::expect(
  self : Parser,
  text : String,
  message : String,
) -> Unit raise @pub.CompileError {
  self.scanner.skip_trivia()
  if !self.scanner.consume_text(text) {
    self.error_here(@pub.SL_SYNTAX, message)
  }
}

///|
/// 语法所需的全角圆括号按原始字符读取，仅跳过空白。
fn Parser::expect_paren_raw(
  self : Parser,
  ch : Char,
  message : String,
) -> Unit raise @pub.CompileError {
  self.scanner.skip_space()
  if !self.scanner.consume_char_raw(ch) {
    self.error_here(@pub.SL_SYNTAX, message)
  }
}

///|
fn Parser::consume_paren_raw_if(self : Parser, ch : Char) -> Bool {
  self.scanner.skip_space()
  self.scanner.consume_char_raw(ch)
}

///|
fn Parser::parse_name(
  self : Parser,
  extra : Array[String],
  message : String,
) -> String raise @pub.CompileError {
  self.scanner.skip_trivia()
  let pos = self.scanner.position()
  let name = self.scanner.parse_any_name(extra)
  if name.length() == 0 {
    self.error_at(pos, @pub.SL_SYNTAX, message)
  }
  name
}

///|
fn Parser::register_name(self : Parser, name : String) -> Unit {
  self.scanner.register_name(name)
}

///|
fn Parser::register_function_name(self : Parser, name : String) -> Unit {
  if name.length() == 0 {
    return
  }
  self.scanner.register_function_name(name)
  let mut exists = false
  for existing in self.function_names {
    if existing == name {
      exists = true
    }
  }
  if !exists {
    self.function_names.push(name)
  }
}

///|
fn Parser::function_arity(self : Parser, name : String) -> Int? {
  match builtin_function_arity(name) {
    Some(value) => Some(value)
    None => {
      let mut result : Int? = None
      for (candidate, arity) in self.function_arities {
        if candidate == name {
          result = Some(arity)
        }
      }
      result
    }
  }
}

///|
fn Parser::register_function_arity(
  self : Parser,
  name : String,
  arity : Int,
) -> Unit {
  for index, entry in self.function_arities {
    let (candidate, _) = entry
    if candidate == name {
      self.function_arities[index] = (name, arity)
      return
    }
  }
  self.function_arities.push((name, arity))
}

///|
fn Parser::callee_arity(self : Parser, callee : @ast.Expr) -> Int? {
  match callee.kind {
    @ast.ExprKind::Var(name) => self.function_arity(name)
    @ast.ExprKind::Member(member) => self.function_arity(member.member_name)
    @ast.ExprKind::FunctionRef(inner) => self.callee_arity(inner)
    _ => None
  }
}

///|
fn Parser::is_known_function(self : Parser, name : String) -> Bool {
  for existing in self.function_names {
    if existing == name {
      return true
    }
  }
  false
}

///|
fn Parser::longest_function_prefix(self : Parser) -> String? {
  let mut best = ""
  let mut best_len = 0
  for name in self.function_names {
    if name.length() > 0 && self.scanner.starts_text_raw(name) {
      let length = name.to_array().length()
      if length > best_len {
        best = name
        best_len = length
      }
    }
  }
  if best_len > 0 {
    Some(best)
  } else {
    None
  }
}

///|
/// 解析名称后紧跟的圆括号类型标注。在声明与参数上下文调用；存在标注时返回类型，否则返回 None 并保持位置。
fn Parser::parse_type_annotation_after_name(self : Parser) -> @ast.TypeExpr? raise @pub.CompileError {
  let mark = self.scanner.mark()
  self.scanner.skip_space()
  if !self.scanner.at_char_raw('（') {
    self.scanner.restore(mark)
    return None
  }
  ignore(self.scanner.advance_raw())
  let ty = self.parse_type()
  self.expect_paren_raw('）', "类型标注缺少右括号「）」。")
  Some(ty)
}

///|
fn Parser::line_indent(self : Parser) -> Int {
  self.scanner.line_indent(self.scanner.line)
}

///|
pub fn parse_program(
  file : String,
  source : String,
) -> @ast.PackageNode raise @pub.CompileError {
  let parser = Parser::new(file, source)
  let start : @pub.SourcePos = { line: 1, column: 1 }
  let items : Array[@ast.TopItem] = []
  while !parser.scanner.at_end_trivia() {
    parser.scanner.skip_trivia()
    if parser.scanner.at_end() {
      break
    }
    // 跳过顶层多余分号或逗号（例如初始化语句组后的分隔）
    if parser.scanner.consume_char_if('；') || parser.scanner.consume_char_if('，') {
      continue
    }
    if parser.scanner.consume_char_if('。') ||
      parser.scanner.consume_char_if('？') ||
      parser.scanner.consume_char_if('！') {
      continue
    }
    // 尝试把「案例带有字段（类型）、...。」挂接到最近声明的枚举或错误类型。
    if parser.try_attach_payload(items) {
      continue
    }
    let item = parser.parse_top_item()
    let is_enum = match item.kind {
      @ast.TopItemKind::Enum(_) | @ast.TopItemKind::ErrorType(_) => true
      _ => false
    }
    items.push(item)
    if is_enum {
      parser.last_enum_index = Some(items.length() - 1)
    } else {
      match items[items.length() - 1].kind {
        @ast.TopItemKind::Enum(_) | @ast.TopItemKind::ErrorType(_) => ()
        _ => parser.last_enum_index = None
      }
    }
    parser.finish_top_level_sentence()
  }
  if items.length() == 0 {
    parser.error_at(start, @pub.SL_SYNTAX, "源文件不包含任何语句或声明。")
  }
  let meta = parser.meta_from(start)
  {
    name: None,
    items: items,
    meta: meta,
  }
}

///|
/// 顶层声明或语句结束后，读取句号、分号、逗号或引语内收束标点。
fn Parser::finish_top_level_sentence(self : Parser) -> Unit raise @pub.CompileError {
  if self.last_terminated {
    self.last_terminated = false
    return
  }
  self.scanner.skip_trivia()
  if self.scanner.at_end() {
    if self.quote_terminal {
      self.quote_terminal = false
      return
    }
    self.error_here(@pub.SL_SYNTAX, "语句缺少收束标点，应以句号、问号或叹号结束。")
  }
  if self.scanner.consume_char_if('。') ||
    self.scanner.consume_char_if('？') ||
    self.scanner.consume_char_if('！') {
    return
  }
  if self.scanner.consume_char_if('；') || self.scanner.consume_char_if('，') {
    return
  }
  if self.quote_terminal {
    self.quote_terminal = false
    return
  }
  self.error_here(
    @pub.SL_SYNTAX,
    "语句缺少收束标点，应以句号、问号或叹号结束。",
  )
}

///|
/// 尝试解析「构造子带有字段（类型）、...。」并挂接到最近的枚举或错误类型声明。
fn Parser::try_attach_payload(self : Parser, items : Array[@ast.TopItem]) -> Bool raise @pub.CompileError {
  let enum_index = match self.last_enum_index {
    None => return false
    Some(value) => value
  }
  let mark = self.scanner.mark()
  self.scanner.skip_trivia()
  let name = self.scanner.parse_any_name(["带有"])
  if name.length() == 0 || !self.scanner.at_text_no_trivia("带有") {
    self.scanner.restore(mark)
    return false
  }
  let enum_item = items[enum_index]
  let enum_decl = match enum_item.kind {
    @ast.TopItemKind::Enum(decl) => decl
    @ast.TopItemKind::ErrorType(decl) => decl
    _ => {
      self.scanner.restore(mark)
      return false
    }
  }
  let mut found = false
  for variant in enum_decl.variants {
    if variant.name == name {
      found = true
    }
  }
  if !found {
    self.scanner.restore(mark)
    return false
  }
  ignore(self.scanner.consume_text("带有"))
  let fields = self.parse_payload_fields()
  self.expect("。", "字段声明缺少收束句号「。」。")
  let new_variants : Array[@ast.EnumVariantDecl] = []
  for variant in enum_decl.variants {
    if variant.name == name {
      let updated : @ast.EnumVariantDecl = {
        name: variant.name,
        payload: @ast.EnumPayload::Record(fields),
        meta: variant.meta,
      }
      new_variants.push(updated)
    } else {
      new_variants.push(variant)
    }
  }
  let new_enum : @ast.EnumDecl = {
    name: enum_decl.name,
    type_params: enum_decl.type_params,
    variants: new_variants,
    visibility: enum_decl.visibility,
    derives: enum_decl.derives,
    is_error: enum_decl.is_error,
    meta: enum_decl.meta,
  }
  let replacement : @ast.TopItem = match enum_item.kind {
    @ast.TopItemKind::ErrorType(_) => {
      kind: @ast.TopItemKind::ErrorType(new_enum),
      meta: enum_item.meta,
    }
    _ => {
      kind: @ast.TopItemKind::Enum(new_enum),
      meta: enum_item.meta,
    }
  }
  items[enum_index] = replacement
  true
}

///|
fn Parser::parse_payload_fields(self : Parser) -> Array[@ast.FieldDecl] raise @pub.CompileError {
  let fields : Array[@ast.FieldDecl] = []
  let mut running = true
  while running {
    let start = self.scanner.position()
    self.scanner.skip_trivia()
    let name = self.scanner.parse_long_name(["（", "、", "。", "，", "；"])
    if name.length() == 0 {
      self.error_at(start, @pub.SL_SYNTAX, "字段声明缺少字段名。")
    }
    let type_expr = match self.parse_type_annotation_after_name() {
      Some(ty) => ty
      None => {
        let meta = self.meta_from(start)
        let any_ty : @ast.TypeExpr = {
          kind: @ast.TypeKind::Named("任意", None, []),
          meta: meta,
        }
        any_ty
      }
    }
    self.field_names.push(name)
    fields.push({
      name: name,
      type_expr: type_expr,
      is_mut: true,
      visibility: @ast.Visibility::Private,
      meta: self.meta_from(start),
    })
    if self.scanner.consume_char_if('、') {
      continue
    }
    running = false
  }
  fields
}

///|
/// 解析冒号后的语句组：若下一非空行缩进大于当前行则为缩进组；否则按标点分组。
fn Parser::parse_group_after_colon(self : Parser, base_indent : Int) -> @ast.Block raise @pub.CompileError {
  let (has_next_line, next_indent) = self.scanner.next_line_indent()
  if has_next_line && next_indent > base_indent {
    // 推进到下一内容行
    self.scanner.skip_trivia()
    return self.parse_indented_group(base_indent)
  }
  self.parse_inline_group()
}

///|
fn Parser::parse_inline_group(self : Parser) -> @ast.Block raise @pub.CompileError {
  let start = self.scanner.position()
  let stmts : Array[@ast.Stmt] = []
  let mut running = true
  while running {
    self.scanner.skip_trivia()
    if self.scanner.at_end() {
      self.error_at(start, @pub.SL_SYNTAX, "语句组缺少收束句号「。」。")
    }
    let stmt = self.parse_statement()
    stmts.push(stmt)
    let ended = self.last_terminated
    let quote_terminal = self.quote_terminal
    self.last_terminated = false
    self.quote_terminal = false
    self.scanner.skip_trivia()
    if self.scanner.consume_char_if('。') ||
      self.scanner.consume_char_if('？') ||
      self.scanner.consume_char_if('！') {
      running = false
      self.last_terminated = true
      continue
    }
    if self.scanner.at_char('；') {
      ignore(self.scanner.consume_char_if('；'))
      if self.scanner.at_text("否则") {
        running = false
        self.last_terminated = true
        // 扫描位置停留在「否则」的起始处
        continue
      }
      continue
    }
    if self.scanner.at_char('，') {
      ignore(self.scanner.consume_char_if('，'))
      if self.scanner.at_text("否则") {
        self.error_here(
          @pub.SL_SYNTAX,
          "成立分支未用句号或分号收束，不能在逗号后直接写「否则」。",
        )
      }
      continue
    }
    if ended {
      // 复合语句自身已以组句号结束；外层组继续解析下一条语句。
      continue
    }
    if quote_terminal {
      running = false
      self.last_terminated = true
      continue
    }
    if self.scanner.at_text("否则") {
      running = false
      self.last_terminated = true
      continue
    }
    self.error_at(
      self.scanner.position(),
      @pub.SL_SYNTAX,
      "语句缺少分隔标点，应以逗号、分号或句号结束。",
    )
  }
  let meta = self.meta_from(start)
  { stmts: stmts, tail: None, meta: meta }
}

///|
fn Parser::parse_indented_group(self : Parser, base_indent : Int) -> @ast.Block raise @pub.CompileError {
  let start = self.scanner.position()
  let stmts : Array[@ast.Stmt] = []
  let mut running = true
  while running {
    self.scanner.skip_trivia()
    if self.scanner.at_end() {
      running = false
      continue
    }
    let current_line = self.scanner.line
    let indent = self.scanner.line_indent(current_line)
    if indent <= base_indent {
      running = false
      continue
    }
    let stmt = self.parse_statement()
    stmts.push(stmt)
    let ended = self.last_terminated
    self.last_terminated = false
    self.quote_terminal = false
    // 缩进组内消费语句结束标点与分隔符。
    let mut separating = true
    while separating {
      self.scanner.skip_space()
      if self.scanner.consume_char_if('。') ||
        self.scanner.consume_char_if('？') ||
        self.scanner.consume_char_if('！') ||
        self.scanner.consume_char_if('；') ||
        self.scanner.consume_char_if('，') {
        continue
      }
      separating = false
    }
    let _ = ended
  }
  let meta = self.meta_from(start)
  self.last_terminated = true
  { stmts: stmts, tail: None, meta: meta }
}

///|
