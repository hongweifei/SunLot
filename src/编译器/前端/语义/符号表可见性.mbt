// SunLot 语义层 · 职责：公开列表可见性判定、公开名称收集与符号类型回填。

///|
/// 名称是否出现在公开列表中。
fn name_listed(names : Array[String], name : String) -> Bool {
  let mut found = false
  for item in names {
    if item == name {
      found = true
    }
  }
  found
}

///|
/// 计算声明的最终可见性：公开列表列出的名称按类型完全公开、函数与名称公开处理。
fn effective_visibility(
  base : @ast.Visibility,
  raw_name : String,
  mapped_name : String,
  public_names : Array[String],
  is_type : Bool,
) -> @ast.Visibility {
  if name_listed(public_names, raw_name) || name_listed(public_names, mapped_name) {
    if is_type {
      @ast.Visibility::PublicAll
    } else {
      @ast.Visibility::Public
    }
  } else {
    base
  }
}

///|
/// 收集包内本模块公开列表中的名称。
fn collect_public_names(items : Array[@ast.TopItem]) -> Array[String] {
  let names : Array[String] = []
  for item in items {
    match item.kind {
      PublicList(list) => for name in list {
        names.push(name)
      }
      _ => ()
    }
  }
  names
}

///|
/// 回填符号类型。
pub fn SymbolTable::set_symbol_type(
  self : SymbolTable,
  pkg : String,
  mapped_name : String,
  ty : Type,
) -> Unit {
  match self.packages.get(pkg) {
    Some(scope) => match scope.symbols.get(mapped_name) {
      Some(symbol) => {
        symbol.ty = Some(ty)
        scope.symbols[mapped_name] = symbol
        self.packages[pkg] = scope
      }
      None => abort("内部错误：未找到类型回填记录对应的符号“" + mapped_name + "”")
    }
    None => abort("内部错误：未找到包“" + pkg + "”")
  }
}
