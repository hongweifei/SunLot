// SunLot 语义层 · 职责：名称解析、函数类型查询与值名称判定。

fn builtin_rule_scalar_type(text : String) -> Type? {
  match text {
    "整数" | "整数32" | "Int32" | "Int" => Some(signed_int(Bits32))
    "长整数" | "整数64" | "Int64" => Some(signed_int(Bits64))
    "整数8" | "Int8" => Some(signed_int(Bits8))
    "整数16" | "Int16" => Some(signed_int(Bits16))
    "无符号整数8" | "UInt8" | "字节" | "Byte" => Some(unsigned_int(Bits8))
    "无符号整数16" | "十六位无符号整数" | "UInt16" =>
      Some(unsigned_int(Bits16))
    "无符号整数32" | "三十二位无符号整数" | "UInt" | "UInt32" =>
      Some(unsigned_int(Bits32))
    "无符号整数64" | "六十四位无符号整数" | "UInt64" =>
      Some(unsigned_int(Bits64))
    "数值" | "浮点数" | "Double" | "双精度浮点数" => Some(Type::Float(@sem.FloatWidth::Double))
    "单精度浮点数" | "Float" => Some(Type::Float(@sem.FloatWidth::Single))
    "真伪" | "Bool" => Some(Bool)
    "字符" | "Char" => Some(Char)
    "文本" | "String" => Some(Text)
    "128 位向量" | "128位向量" | "向量" | "V128" => Some(V128)
    "空" | "单元" | "Unit" => Some(Unit)
    _ => None
  }
}

fn builtin_function_value_type(func : BuiltinFunction) -> Type? {
  let rule = match lookup_builtin_type_rule(builtin_function_rule_name(func)) {
    Some(found) => found
    None => return None
  }
  let params : Array[Type] = []
  if rule.params.length() > 0 {
    for text in split_text(rule.params, ", ") {
      match builtin_rule_scalar_type(text.trim().to_string()) {
        Some(ty) => params.push(ty)
        None => return None
      }
    }
  }
  let ret = match builtin_rule_scalar_type(rule.result.trim().to_string()) {
    Some(found) => found
    None => return None
  }
  Some(Func(FuncType::{ params, ret, errors: [] }))
}

///|
/// 检查名称引用表达式。
fn Checker::expected_enum_constructor_type(
  self : Checker,
  expected : Type?,
  name : String,
) -> Type? {
  match expected {
    None => None
    Some(expected_ty) => match self.subst.apply(expected_ty) {
      Enum(id) | EnumInst(id, _) | NamedError(id) | NamedErrorInst(id, _) =>
        match self.enums.get(id.key()) {
          Some(info) => match find_variant(info, name) {
            Some(variant) => match variant.payload {
              UnitPayload => Some(self.subst.apply(expected_ty))
              _ => None
            }
            None => None
          }
          None => None
        }
      _ => None
    }
  }
}

///|
fn Checker::check_var_expr(
  self : Checker,
  name : String,
  meta : @ast.NodeMeta,
  expected : Type?,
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
      NotFound | QualifierNotFound => match resolve_builtin_function(name) {
        Some(func) => match builtin_function_value_type(func) {
          Some(ty) => { ty: ty, effects: [] }
          None => raise SemanticError(
            meta_diagnostic(
              meta, SE_UNSUPPORTED,
              "内建函数“" + name + "”的函数值类型尚未支持",
            ),
          )
        }
        None => raise SemanticError(
          meta_diagnostic(
            meta, SE_UNDEFINED_NAME,
            "未定义名称：“" + name + "”",
          ),
        )
      }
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
        None => match self.expected_enum_constructor_type(expected, name) {
          Some(ty) => { ty, effects: [] }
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
