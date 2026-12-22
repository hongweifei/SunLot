// SunLot 语义层 · 职责：名称解析、函数类型查询与值名称判定。

///|
/// 检查名称引用表达式。
fn Checker::check_var_expr(
  self : Checker,
  name : String,
  meta : @ast.NodeMeta,
) -> ExprInfo raise SemanticError {
  let segments = split_text(name, "::")
  if segments.length() > 1 {
    let raw_last = segments[segments.length() - 1]
    let mut qualifier = ""
    for i in 0..<(segments.length() - 1) {
      if i > 0 {
        qualifier = qualifier + "::"
      }
      qualifier = qualifier + segments[i]
    }
    if segments.length() == 2 {
      match self.table.resolve_value(self.current_pkg, raw_last, Some(segments[0])) {
        Found(symbol) => return self.check_value_symbol(symbol, meta)
        Invisible(symbol) => raise SemanticError(
          meta_diagnostic(
            meta, SE_MEMBER_ERROR,
            "名称“" + symbol.display_name + "”在当前包不可见",
          ),
        )
        NotAType(symbol) => return self.check_value_symbol(symbol, meta)
        NotFound => ()
      }
    }
    match self.table.resolve_constructor(self.current_pkg, raw_last, Some(qualifier)) {
      Found(ctor) => self.constructor_value_type(ctor, meta)
      Invisible(ctor) => raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "构造子“" + ctor.display_name + "”在当前包不可见",
        ),
      )
      NotFound | QualifierNotFound => raise SemanticError(
        meta_diagnostic(
          meta, SE_UNDEFINED_NAME,
          "未定义名称：“" + name + "”",
        ),
      )
    }
  } else {
    match self.lookup_local_symbol(name) {
      Some(symbol) => match symbol.ty {
        Some(ty) => return { ty: self.subst.apply(ty), effects: [] }
        None => abort("内部错误：局部名称缺少类型")
      }
      None => ()
    }
    match self.table.resolve_value(self.current_pkg, name, None) {
      Found(symbol) => self.check_value_symbol(symbol, meta)
      Invisible(symbol) => raise SemanticError(
        meta_diagnostic(
          meta, SE_MEMBER_ERROR,
          "名称“" + symbol.display_name + "”在当前包不可见",
        ),
      )
      NotAType(symbol) => self.check_value_symbol(symbol, meta)
      NotFound => match resolve_builtin_constructor(name) {
        Some(OptionNone) => {
          let elem = self.fresh_var()
          { ty: Option(elem), effects: [] }
        }
          Some(OptionSome) | Some(ResultOk) | Some(ResultErr) |
          Some(FailureCtor) => raise SemanticError(
            meta_diagnostic(
              meta, SE_TYPE_MISMATCH,
              "构造子“" + name + "”需要参数，不能直接作为值使用",
            ),
          )
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "未定义名称：“" + name + "”",
          ),
        )
      }
    }
  }
}

///|
/// 取函数符号对应的函数类型。
fn Checker::function_type_of_symbol(
  self : Checker,
  symbol : Symbol,
) -> FuncType raise SemanticError {
  match self.functions.get(full_key(symbol.pkg, symbol.name)) {
    Some(info) => info.func_type
    None => match symbol.ty {
      Some(Func(func_type)) => func_type
      _ => raise SemanticError(
        meta_diagnostic(
          symbol.meta, SE_UNDEFINED_NAME,
          "函数“" + symbol.display_name + "”缺少签名信息",
        ),
      )
    }
  }
}

///|
/// 取函数符号对应的完整函数信息。
fn Checker::function_info_of_symbol(
  self : Checker,
  symbol : Symbol,
) -> FunctionInfo raise SemanticError {
  match self.functions.get(full_key(symbol.pkg, symbol.name)) {
    Some(info) => info
    None => raise SemanticError(
      meta_diagnostic(
        symbol.meta, SE_UNDEFINED_NAME,
        "函数“" + symbol.display_name + "”缺少签名信息",
      ),
    )
  }
}

///|
/// 判断符号是否属于值命名空间；类型、特质与构造子声明不参与值名称判定。
fn symbol_is_value_name(symbol : Symbol) -> Bool {
  match symbol.kind {
    LocalVariable(_) | GlobalVariable(_) | Constant | Function |
    Constructor(_) | TraitMethod(_) => true
    StructType | EnumType | ErrorType | TraitType | TypeAlias | RefinedType =>
      false
  }
}

///|
/// 判断名称是否解析为当前作用域或包内的值名称。
fn Checker::name_is_value(self : Checker, name : String) -> Bool {
  match self.scopes.lookup(name) {
    Some(_) => true
    None => match self.table.resolve_value(self.current_pkg, name, None) {
      Found(symbol) | Invisible(symbol) | NotAType(symbol) =>
        symbol_is_value_name(symbol)
      NotFound => false
    }
  }
}
