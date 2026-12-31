///|
fn Parser::parse_params(self : Parser) -> Array[@ast.Param] raise @pub.CompileError {
  let params : Array[@ast.Param] = []
  let mut running = true
  while running {
    let start = self.scanner.position()
    self.scanner.skip_trivia()
    let name = self.scanner.parse_long_name(["（", "、", "）", "，", "："])
    if name.length() == 0 {
      self.error_at(start, @pub.SL_SYNTAX, "参数缺少名称。")
    }
    self.register_name(name)
    let parsed_type = self.parse_type_annotation_after_name()
    let type_expr = match parsed_type {
      Some(ty) => Some(ty)
      None => {
        let any_ty : @ast.TypeExpr = {
          kind: @ast.TypeKind::Named("任意", None, []),
          meta: self.meta_from(start),
        }
        Some(any_ty)
      }
    }
    params.push({
      name: name,
      pattern: None,
      type_expr: type_expr,
      is_mut: true,
      kind: @ast.ParamKind::Positional,
      label: None,
      default_value: None,
      meta: self.meta_from(start),
    })
    if self.scanner.consume_char_if('、') {
      continue
    }
    if self.scanner.consume_text("和") {
      continue
    }
    running = false
  }
  params
}

///|
fn Parser::parse_function_decl_rest(
  self : Parser,
  name : String,
  type_params : Array[@ast.TypeParam],
  visibility : @ast.Visibility,
  start : @pub.SourcePos,
  kind : @ast.FunctionKind,
) -> @ast.TopItem raise @pub.CompileError {
  self.register_name(name)
  self.register_function_name(name)
  let decl = self.parse_function_common(name, type_params, visibility, kind, start, false)
  self.register_function_arity(name, decl.params.length())
  let meta = decl.meta
  {
    kind: @ast.TopItemKind::Function(decl),
    meta: meta,
  }
}

///|
/// 解析函数剩余部分：参数、可能失败、返回类型、返回表达式或语句组。
fn Parser::parse_function_common(
  self : Parser,
  name : String,
  type_params : Array[@ast.TypeParam],
  visibility : @ast.Visibility,
  kind : @ast.FunctionKind,
  start : @pub.SourcePos,
  impl_method : Bool,
) -> @ast.FunctionDecl raise @pub.CompileError {
  let mut params : Array[@ast.Param] = []
  let mut return_type : @ast.TypeExpr? = None
  let mut effect : @ast.EffectSpec? = None
  let mut body : @ast.Block? = None
  let is_async = false
  let _ = is_async
  let mut header_running = true
  while header_running {
    self.scanner.skip_trivia()
    if self.scanner.at_char('：') {
      ignore(self.scanner.consume_char_if('：'))
      body = Some(self.parse_group_after_colon())
      self.last_terminated = true
      header_running = false
      continue
    }
    if self.scanner.at_text("接受") {
      ignore(self.scanner.consume_text("接受"))
      params = self.parse_params()
      // 参数后跟逗号或直接结束
      ignore(self.scanner.consume_char_if('，'))
      continue
    }
    if self.scanner.at_text("如下") {
      ignore(self.scanner.consume_text("如下"))
      ignore(self.scanner.consume_char_if('，'))
      continue
    }
    if self.scanner.at_text("可能失败") {
      ignore(self.scanner.consume_text("可能失败"))
      if self.scanner.consume_text("于") {
        let error_type = self.parse_type()
        effect = Some(@ast.EffectSpec::RaiseTypes([error_type]))
      } else {
        effect = Some(@ast.EffectSpec::RaiseAny)
      }
      ignore(self.scanner.consume_char_if('，'))
      continue
    }
    if self.scanner.consume_text("返回类型为") || self.scanner.consume_text("返回类型是") {
      return_type = Some(self.parse_type())
      if self.scanner.consume_text("可能失败") {
        if self.scanner.consume_text("于") {
          let error_type = self.parse_type()
          effect = Some(@ast.EffectSpec::RaiseTypes([error_type]))
        } else {
          effect = Some(@ast.EffectSpec::RaiseAny)
        }
      }
      ignore(self.scanner.consume_char_if('，'))
      continue
    }
    if self.scanner.at_text("返回") {
      ignore(self.scanner.consume_text("返回"))
      let value = self.parse_expression()
      let meta = self.meta_from(start)
      let ret_stmt : @ast.Stmt = {
        kind: @ast.StmtKind::Return(Some(value)),
        meta: meta,
      }
      let block : @ast.Block = {
        stmts: [ret_stmt],
        tail: None,
        meta: meta,
      }
      body = Some(block)
      if impl_method {
        self.last_terminated = false
      } else {
        self.expect("。", "单表达式函数缺少收束句号「。」。")
        self.last_terminated = true
      }
      header_running = false
      continue
    }
    if self.scanner.consume_char_if('，') {
      continue
    }
    // 函数头子句到此结束；函数体缺失时为空体（如「取错函数可能失败：」后的冒号已在前面处理）
    header_running = false
  }
  let meta = self.meta_from(start)
  if body is None && !self.last_terminated {
    // 零参数函数以单个表达式结尾并省略「返回」时，语法要求显式函数体或冒号。
    if self.scanner.at_char('。') {
      ignore(self.scanner.consume_char_if('。'))
      self.last_terminated = true
    } else {
      self.error_here(@pub.SL_SYNTAX, "函数定义缺少函数体或冒号「：」。")
    }
  }
  {
    name: name,
    kind: kind,
    type_params: type_params,
    params: params,
    return_type: return_type,
    body: body,
    visibility: visibility,
    is_async: false,
    effect: effect,
    extern_platform: None,
    extern_name: None,
    intrinsic: None,
    autofill_labels: [],
    meta: meta,
  }
}

///|
fn Parser::parse_extern_function_rest(
  self : Parser,
  name : String,
  visibility : @ast.Visibility,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  self.expect("由外部提供", "外部函数声明缺少「由外部提供」。")
  let mut params : Array[@ast.Param] = []
  let mut return_type : @ast.TypeExpr? = None
  let mut extern_name : @ast.ExternName? = None
  let mut running = true
  while running {
    if self.scanner.consume_char_if('，') {
      continue
    }
    if self.scanner.consume_text("接受") {
      params = self.parse_params()
      continue
    }
    if self.scanner.consume_text("返回") {
      return_type = Some(self.parse_type())
      continue
    }
    if self.scanner.consume_text("外部名是") || self.scanner.consume_text("外部名") {
      let symbol_pos = self.scanner.position()
      let text = self.parse_string_plain_text("外部名缺少字符串。")
      // 规范形式为「库名!符号名」：第一个「!」之前是动态库名，之后是导入符号名。
      // 没有「!」时整段都是符号名，库名为空，表示使用目标平台默认库。
      let chars = text.to_array()
      let mut bang = -1
      let mut index = 0
      while index < chars.length() {
        if chars[index] == '!' {
          bang = index
          break
        }
        index = index + 1
      }
      if bang >= 0 {
        let library = String::from_array(chars[0:bang])
        let symbol = String::from_array(chars[bang + 1:chars.length()])
        if symbol.length() == 0 {
          self.error_at(symbol_pos, @pub.SL_SYNTAX, "外部名缺少「!」之后的符号名。")
        }
        let value : @ast.ExternName = { library, symbol }
        extern_name = Some(value)
      } else {
        if text.length() == 0 {
          self.error_at(symbol_pos, @pub.SL_SYNTAX, "外部名不能为空。")
        }
        let value : @ast.ExternName = { library: "", symbol: text }
        extern_name = Some(value)
      }
      continue
    }
    if self.scanner.at_char('。') {
      ignore(self.scanner.consume_char_if('。'))
      self.last_terminated = true
      running = false
      continue
    }
    running = false
  }
  if !self.last_terminated {
    self.expect("。", "外部函数声明缺少收束句号「。」。")
    self.last_terminated = true
  }
  self.register_function_name(name)
  self.register_function_arity(name, params.length())
  let resolved_name = match extern_name {
    Some(found) => found
    None => {
      let fallback : @ast.ExternName = { library: "", symbol: name }
      fallback
    }
  }
  let meta = self.meta_from(start)
  self.last_terminated = true
  let decl : @ast.FunctionDecl = {
    name: name,
    kind: @ast.FunctionKind::Extern,
    type_params: [],
    params: params,
    return_type: return_type,
    body: None,
    visibility: visibility,
    is_async: false,
    effect: None,
    extern_platform: None,
    extern_name: Some(resolved_name),
    intrinsic: None,
    autofill_labels: [],
    meta: meta,
  }
  {
    kind: @ast.TopItemKind::Function(decl),
    meta: meta,
  }
}

///|
fn Parser::parse_trait_decl_rest(
  self : Parser,
  name : String,
  visibility : @ast.Visibility,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  self.expect("特质", "特质定义缺少「特质」。")
  let mut type_params : Array[@ast.TypeParam] = []
  if self.scanner.consume_text("具有类型参数") {
    type_params = self.parse_type_params()
  }
  self.expect("要求", "特质定义缺少「要求」。")
  self.expect("：", "特质定义缺少冒号「：」。")
  let methods : Array[@ast.MethodSig] = []
  let mut running = true
  while running {
    let method_start = self.scanner.position()
    self.scanner.skip_trivia()
    let method_name = self.scanner.parse_long_name(["函数"])
    if method_name.length() == 0 {
      self.error_at(method_start, @pub.SL_SYNTAX, "特质方法缺少名称。")
    }
    self.expect("函数", "特质方法签名缺少「函数」。")
    let mut params : Array[@ast.Param] = []
    if self.scanner.consume_text("接受") {
      params = self.parse_params()
    }
    ignore(self.scanner.consume_char_if('，'))
    if self.scanner.consume_text("返回类型为") ||
      self.scanner.consume_text("返回类型是") || self.scanner.consume_text("返回") {
      let ret = self.parse_type()
      methods.push({
        name: method_name,
        type_params: [],
        params: params,
        return_type: Some(ret),
        effect: None,
        meta: self.meta_from(method_start),
      })
    } else {
      methods.push({
        name: method_name,
        type_params: [],
        params: params,
        return_type: None,
        effect: None,
        meta: self.meta_from(method_start),
      })
    }
    if self.scanner.consume_char_if('；') {
      continue
    }
    running = false
  }
  self.expect("。", "特质定义缺少收束句号「。」。")
  let meta = self.meta_from(start)
  self.last_terminated = true
  let actual_visibility = if visibility == @ast.Visibility::Public {
    @ast.Visibility::PublicOpen
  } else {
    visibility
  }
  let decl : @ast.TraitDecl = {
    name: name,
    type_params: type_params,
    super_traits: [],
    methods: methods,
    visibility: actual_visibility,
    meta: meta,
  }
  {
    kind: @ast.TopItemKind::Trait(decl),
    meta: meta,
  }
}

///|
fn Parser::parse_impl_decl(self : Parser, start : @pub.SourcePos) -> @ast.TopItem raise @pub.CompileError {
  self.expect("为", "实现定义应以「为」开始。")
  let (package_alias, for_name) = self.parse_qualified_type_name()
  let for_type : @ast.TypeExpr = {
    kind: @ast.TypeKind::Named(for_name, package_alias, []),
    meta: self.meta_from(start),
  }
  self.expect("实现", "实现定义缺少关键字「实现」。")
  let (trait_pkg, trait_name) = self.parse_qualified_type_name()
  let trait_type : @ast.TypeExpr = {
    kind: @ast.TypeKind::Named(trait_name, trait_pkg, []),
    meta: self.meta_from(start),
  }
  self.expect("如下", "实现定义缺少关键字「如下」。")
  self.expect("：", "实现定义缺少冒号「：」。")
  let methods : Array[@ast.FunctionDecl] = []
  let mut running = true
  while running {
    self.scanner.skip_trivia()
    if self.scanner.at_end() {
      self.error_here(@pub.SL_SYNTAX, "实现定义缺少收束句号「。」。")
    }
    if self.scanner.at_char('。') {
      ignore(self.scanner.consume_char_if('。'))
      running = false
      continue
    }
    let method_start = self.scanner.position()
    self.scanner.skip_trivia()
    let method_name = self.scanner.parse_long_name(["函数"])
    if method_name.length() == 0 {
      self.error_at(method_start, @pub.SL_SYNTAX, "实现方法缺少名称。")
    }
    self.expect("函数", "实现方法缺少「函数」。")
    self.register_name(method_name)
    let decl = self.parse_function_common(
      method_name,
      [],
      @ast.Visibility::Private,
      @ast.FunctionKind::Normal,
      method_start,
      true,
    )
    methods.push(decl)
    self.scanner.skip_trivia()
    if self.scanner.consume_char_if('；') {
      self.last_terminated = false
      continue
    }
    if self.scanner.consume_char_if('。') {
      self.last_terminated = true
      running = false
      continue
    }
    if self.last_terminated {
      self.last_terminated = false
      running = false
      continue
    }
    self.error_here(
      @pub.SL_SYNTAX,
      "实现方法缺少方法分隔分号「；」或收束句号「。」。",
    )
  }
  let meta = self.meta_from(start)
  self.last_terminated = true
  let impl_decl : @ast.ImplDecl = {
    type_params: [],
    trait_type: Some(trait_type),
    for_type: for_type,
    methods: methods,
    meta: meta,
  }
  {
    kind: @ast.TopItemKind::Impl(impl_decl),
    meta: meta,
  }
}

///|
fn Parser::parse_global_var_from_name(
  self : Parser,
  name : String,
  type_ann : @ast.TypeExpr?,
  visibility : @ast.Visibility,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  self.register_name(name)
  self.expect("为", "变量声明缺少关键字「为」。")
  let value = self.parse_expression()
  self.expect("。", "变量声明缺少收束句号「。」。")
  self.last_terminated = true
  let meta = self.meta_from(start)
  let decl : @ast.VarDecl = {
    name: name,
    pattern: None,
    type_expr: type_ann,
    value: Some(value),
    is_mut: true,
    visibility: visibility,
    meta: meta,
  }
  {
    kind: @ast.TopItemKind::VarDecl(decl),
    meta: meta,
  }
}

///|
fn Parser::parse_const_decl_rest(
  self : Parser,
  name : String,
  type_ann : @ast.TypeExpr?,
  visibility : @ast.Visibility,
  start : @pub.SourcePos,
) -> @ast.TopItem raise @pub.CompileError {
  self.register_name(name)
  self.expect("固定", "固定名称声明缺少关键字「固定」。")
  self.expect("为", "固定名称声明缺少关键字「为」。")
  let value = self.parse_expression()
  self.expect("。", "固定名称声明缺少收束句号「。」。")
  self.last_terminated = true
  let meta = self.meta_from(start)
  let decl : @ast.ConstDecl = {
    name: name,
    type_expr: type_ann,
    value: value,
    visibility: visibility,
    meta: meta,
  }
  {
    kind: @ast.TopItemKind::ConstDecl(decl),
    meta: meta,
  }
}
