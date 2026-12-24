// SunLot 语义层 · 职责：名称映射、符号与作用域基础结构、名称查找与符号登记。

///|
/// 判断字符串是否以 ASCII 大写字母开头。ASCII 字母之外的字符（含汉字）返回否。
pub fn starts_with_ascii_upper(text : String) -> Bool {
  let chars = text.to_array()
  if chars.length() == 0 {
    false
  } else {
    let first = chars[0]
    first >= 'A' && first <= 'Z'
  }
}

///|
/// 统一类型名映射：以 ASCII 大写字母开头时保留原名，其余名称加前缀 T。
pub fn map_type_name(name : String) -> String {
  if starts_with_ascii_upper(name) {
    name
  } else {
    "T" + name
  }
}

///|
/// 统一构造子映射：以 ASCII 大写字母开头时保留原名，其余名称加前缀 V。
pub fn map_constructor_name(name : String) -> String {
  if starts_with_ascii_upper(name) {
    name
  } else {
    "V" + name
  }
}

///|
/// 统一模块级常量映射：以 ASCII 大写字母开头时保留原名，其余名称加前缀 K。
pub fn map_constant_name(name : String) -> String {
  if starts_with_ascii_upper(name) {
    name
  } else {
    "K" + name
  }
}

///|
/// 统一类型参数映射：以 ASCII 大写字母开头时保留原名，其余名称加前缀 P。
pub fn map_type_param_name(name : String) -> String {
  if starts_with_ascii_upper(name) {
    name
  } else {
    "P" + name
  }
}

///|
/// 按分隔符切分文本。
pub fn split_text(text : String, separator : String) -> Array[String] {
  let chars = text.to_array()
  let sep_chars = separator.to_array()
  let parts : Array[String] = []
  if sep_chars.length() == 0 {
    parts.push(text)
    return parts
  }
  let mut start = 0
  let mut index = 0
  while index <= chars.length() - sep_chars.length() {
    let mut matched = true
    for offset in 0..<sep_chars.length() {
      if chars[index + offset] != sep_chars[offset] {
        matched = false
      }
    }
    if matched {
      parts.push(String::from_array(chars[start:index]))
      index = index + sep_chars.length()
      start = index
    } else {
      index = index + 1
    }
  }
  parts.push(String::from_array(chars[start:chars.length()]))
  parts
}

///|
/// 取包路径最后一段作为默认包别名。
pub fn default_package_alias(path : String) -> String {
  let parts = split_text(path, "/")
  parts[parts.length() - 1]
}

///|
/// 符号种类。
#derive(Eq, Debug)
pub(all) enum SymbolKind {
  LocalVariable(Bool)
  GlobalVariable(Bool)
  Constant
  Function
  StructType
  EnumType
  ErrorType
  Constructor(NamedTypeId)
  TraitType
  TraitMethod(NamedTypeId)
  TypeAlias
  RefinedType
}

///|
/// 统一符号表中的符号。
#derive(Debug)
pub(all) struct Symbol {
  pkg : String
  name : String
  display_name : String
  kind : SymbolKind
  visibility : @ast.Visibility
  meta : @ast.NodeMeta
  mut ty : Type?
  /// 未标注类型的表变量可在异质追加时放宽为动态表。
  inferred_table : Bool
}

///|
/// 构造符号。
pub fn make_symbol(
  pkg : String,
  name : String,
  display_name : String,
  kind : SymbolKind,
  visibility : @ast.Visibility,
  meta : @ast.NodeMeta,
  ty : Type?,
) -> Symbol {
  {
    pkg: pkg,
    name: name,
    display_name: display_name,
    kind: kind,
    visibility: visibility,
    meta: meta,
    ty: ty,
    inferred_table: false,
  }
}

///|
/// 构造可放宽的未标注表变量符号。
pub fn make_inferred_table_symbol(
  pkg : String,
  name : String,
  display_name : String,
  kind : SymbolKind,
  visibility : @ast.Visibility,
  meta : @ast.NodeMeta,
  ty : Type?,
) -> Symbol {
  {
    pkg: pkg,
    name: name,
    display_name: display_name,
    kind: kind,
    visibility: visibility,
    meta: meta,
    ty: ty,
    inferred_table: true,
  }
}

///|
/// 作用域：保存同一词法层级的名称绑定。
pub(all) struct Scope {
  bindings : Map[String, Symbol]
}

///|
/// 作用域链：数组末尾为当前最内层作用域。
pub(all) struct ScopeStack {
  scopes : Array[Scope]
}

///|
/// 新建只含全局空作用域的作用域链。
pub fn ScopeStack::new() -> ScopeStack {
  let first : Scope = { bindings: Map([]) }
  { scopes: [first] }
}

///|
/// 进入新作用域。
pub fn ScopeStack::push(self : ScopeStack) -> Unit {
  let next : Scope = { bindings: Map([]) }
  self.scopes.push(next)
}

///|
/// 退出当前作用域。
pub fn ScopeStack::pop(self : ScopeStack) -> Unit {
  if self.scopes.length() <= 1 {
    abort("内部错误：作用域栈不可弹出全局作用域")
  }
  let _ = self.scopes.pop()
}

///|
/// 当前作用域层数。
pub fn ScopeStack::depth(self : ScopeStack) -> Int {
  self.scopes.length()
}

///|
/// 仅在当前最内层作用域查找名称。
pub fn ScopeStack::lookup_current(self : ScopeStack, name : String) -> Symbol? {
  self.scopes[self.scopes.length() - 1].bindings.get(name)
}

///|
/// 沿作用域链由内向外查找名称。
pub fn ScopeStack::lookup(self : ScopeStack, name : String) -> Symbol? {
  let mut found : Symbol? = None
  let mut index = self.scopes.length()
  while index > 0 && found is None {
    index = index - 1
    match self.scopes[index].bindings.get(name) {
      Some(symbol) => found = Some(symbol)
      None => ()
    }
  }
  found
}

///|
/// 沿作用域链查找名称并返回其所在作用域下标。
pub fn ScopeStack::lookup_with_scope_index(
  self : ScopeStack,
  name : String,
) -> (Symbol, Int)? {
  let mut found : (Symbol, Int)? = None
  let mut index = self.scopes.length()
  while index > 0 && found is None {
    index = index - 1
    match self.scopes[index].bindings.get(name) {
      Some(symbol) => found = Some((symbol, index))
      None => ()
    }
  }
  found
}

///|
/// 把可放宽表变量的静态类型改写为新的表类型。
pub fn ScopeStack::widen_inferred_table(
  self : ScopeStack,
  name : String,
  ty : Type,
) -> Bool {
  let mut index = self.scopes.length()
  while index > 0 {
    index = index - 1
    match self.scopes[index].bindings.get(name) {
      Some(symbol) => if symbol.inferred_table {
        symbol.ty = Some(ty)
        self.scopes[index].bindings[name] = symbol
        return true
      } else {
        return false
      }
      None => ()
    }
  }
  false
}

///|
/// 在当前作用域定义名称。当前作用域存在同名绑定时返回 false，并保持该绑定。
///|
/// 在当前作用域定义或替换同名局部名称，用于局部变量遮蔽。
pub fn ScopeStack::define_shadow(
  self : ScopeStack,
  symbol : Symbol,
) -> Bool {
  let current = self.scopes[self.scopes.length() - 1]
  current.bindings[symbol.name] = symbol
  true
}

///|
pub fn ScopeStack::define(self : ScopeStack, symbol : Symbol) -> Bool {
  let current = self.scopes[self.scopes.length() - 1]
  match current.bindings.get(symbol.name) {
    Some(_) => false
    None => {
      current.bindings[symbol.name] = symbol
      true
    }
  }
}

///|
/// 枚举构造子引用。
#derive(Debug)
pub(all) struct ConstructorRef {
  pkg : String
  enum_id : NamedTypeId
  name : String
  display_name : String
  visibility : @ast.Visibility
  meta : @ast.NodeMeta
}

///|
/// trait 方法引用。
#derive(Debug)
pub(all) struct TraitMethodRef {
  trait_id : NamedTypeId
  name : String
  meta : @ast.NodeMeta
}

///|
/// trait 登记信息。
pub(all) struct TraitInfo {
  id : NamedTypeId
  methods : Array[String]
  meta : @ast.NodeMeta
}

///|
/// 包作用域：保存模块内一个包的导入、符号、构造子与 trait 表。
pub(all) struct PackageScope {
  full_name : String
  module_name : String
  imports : Map[String, String]
  member_aliases : Map[String, String]
  symbols : Map[String, Symbol]
  constructors : Map[String, ConstructorRef]
  constructor_groups : Map[String, Array[ConstructorRef]]
  enum_variants : Map[String, Array[ConstructorRef]]
  traits : Map[String, TraitInfo]
}

///|
/// 符号解析结果。
#derive(Debug)
pub(all) enum Resolution {
  Found(Symbol)
  Invisible(Symbol)
  NotAType(Symbol)
  NotFound
}

///|
/// 构造子解析结果。
#derive(Debug)
pub(all) enum ConstructorResolution {
  Found(ConstructorRef)
  Invisible(ConstructorRef)
  NotFound
  QualifierNotFound
}

///|
/// trait 方法解析结果。
#derive(Debug)
pub(all) enum TraitMethodResolution {
  Found(TraitMethodRef)
  Invisible(TraitMethodRef)
  NotFound
}

///|
/// 模块与包符号表。
pub(all) struct SymbolTable {
  modules : Map[String, Array[String]]
  packages : Map[String, PackageScope]
  package_order : Array[String]
}

///|
/// 包输入记录。
struct PackageInput {
  full_name : String
  node : @ast.PackageNode
}

///|
/// 导入记录。
struct ImportRecord {
  target : String
  meta : @ast.NodeMeta
}

///|
/// 判断符号种类是否为类型。
fn is_type_kind(kind : SymbolKind) -> Bool {
  match kind {
    StructType | EnumType | ErrorType | TraitType | TypeAlias | RefinedType => true
    _ => false
  }
}

///|
/// 判断符号对请求包是否可见。
fn symbol_visible(symbol : Symbol, requesting : String) -> Bool {
  if symbol.pkg == requesting {
    true
  } else {
    match symbol.visibility {
      Private => false
      _ => true
    }
  }
}

///|
/// 在包作用域中按映射名查找符号。
fn lookup_mapped(scope : PackageScope, name : String, requesting : String) -> Resolution {
  match scope.symbols.get(name) {
    None => NotFound
    Some(symbol) => if symbol_visible(symbol, requesting) {
      Found(symbol)
    } else {
      Invisible(symbol)
    }
  }
}

///|
/// 在包作用域中按原始名称解析值、函数、常量或构造子。
fn lookup_value(scope : PackageScope, raw_name : String, requesting : String) -> Resolution {
  match lookup_mapped(scope, raw_name, requesting) {
    Found(symbol) => Found(symbol)
    Invisible(symbol) => Invisible(symbol)
    NotAType(symbol) => Found(symbol)
    NotFound => {
      let constant_name = map_constant_name(raw_name)
      match lookup_mapped(scope, constant_name, requesting) {
        Found(symbol) => Found(symbol)
        Invisible(symbol) => Invisible(symbol)
        NotAType(symbol) => Found(symbol)
        NotFound => {
          let constructor_name = map_constructor_name(raw_name)
          match lookup_mapped(scope, constructor_name, requesting) {
            Found(symbol) => Found(symbol)
            Invisible(symbol) => Invisible(symbol)
            NotAType(symbol) => Found(symbol)
            NotFound => match scope.constructors.get(constructor_name) {
              Some(constructor) => {
                let symbol = make_symbol(
                  constructor.pkg,
                  constructor.name,
                  constructor.display_name,
                  Constructor(constructor.enum_id),
                  constructor.visibility,
                  constructor.meta,
                  None,
                )
                if constructor_visible(constructor, requesting) {
                  Found(symbol)
                } else {
                  Invisible(symbol)
                }
              }
              None => NotFound
            }
          }
        }
      }
    }
  }
}

///|
/// 在包作用域中查找类型符号。
fn lookup_type(scope : PackageScope, mapped_name : String, requesting : String) -> Resolution {
  match lookup_mapped(scope, mapped_name, requesting) {
    Found(symbol) => if is_type_kind(symbol.kind) {
      Found(symbol)
    } else {
      NotAType(symbol)
    }
    Invisible(symbol) => if is_type_kind(symbol.kind) {
      Invisible(symbol)
    } else {
      NotAType(symbol)
    }
    NotAType(symbol) => NotAType(symbol)
    NotFound => NotFound
  }
}

///|
/// 登记符号；同包同名冲突时报告语义错误。
fn register_symbol(
  scope : PackageScope,
  symbol : Symbol,
) -> Unit raise SemanticError {
  match scope.symbols.get(symbol.name) {
    Some(existing) => {
      let message = "重复定义名称“" + symbol.display_name + "”（已定义“" +
        existing.display_name + "”）"
      raise SemanticError(meta_diagnostic(symbol.meta, SE_DUPLICATE_DEFINITION, message))
    }
    None => scope.symbols[symbol.name] = symbol
  }
}
