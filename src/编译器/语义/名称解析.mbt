// SunLot 语义层 · 职责：包别名、成员别名、值、类型、构造子与 trait 方法名称解析。

///|
/// 解析当前包中的导入别名，返回目标包全名。
pub fn SymbolTable::resolve_package_alias(
  self : SymbolTable,
  pkg : String,
  surface_alias : String,
) -> String? {
  match self.packages.get(pkg) {
    Some(scope) => scope.imports.get(surface_alias)
    None => None
  }
}

///|
/// 读取包作用域。
pub fn SymbolTable::package_scope(self : SymbolTable, pkg : String) -> PackageScope? {
  self.packages.get(pkg)
}

///|
/// 解析导入包成员别名：返回局部名称在目标包中对应的成员名；无别名映射时保持原名。
pub fn SymbolTable::resolve_member_target(
  self : SymbolTable,
  pkg : String,
  surface_alias : String,
  local_name : String,
) -> String {
  match self.packages.get(pkg) {
    Some(scope) => match scope.member_aliases.get(surface_alias + "::" + local_name) {
      Some(target) => target
      None => local_name
    }
    None => local_name
  }
}

///|
/// 在指定包中解析值、函数、常量或构造子的原始名称。
pub fn SymbolTable::resolve_value(
  self : SymbolTable,
  pkg : String,
  raw_name : String,
  surface_alias : String?,
) -> Resolution {
  match surface_alias {
    None => {
      let local = match self.packages.get(pkg) {
        Some(scope) => lookup_value(scope, raw_name, pkg)
        None => NotFound
      }
      match local {
        NotFound => if pkg != "moonbitlang/core/builtin" {
          match self.packages.get("moonbitlang/core/builtin") {
            Some(scope) => match lookup_value(scope, raw_name, pkg) {
              NotFound => match self.packages.get("moonbitlang/core/debug") {
                Some(debug_scope) => lookup_value(debug_scope, raw_name, pkg)
                None => NotFound
              }
              found => found
            }
            None => NotFound
          }
        } else {
          NotFound
        }
        _ => local
      }
    }
    Some(alias_name) => match self.resolve_package_alias(pkg, alias_name) {
      Some(target) => {
        let actual_name = self.resolve_member_target(pkg, alias_name, raw_name)
        self.resolve_in_package(target, actual_name, pkg)
      }
      None => NotFound
    }
  }
}

///|
/// 在目标包中按原始名称解析值、函数、常量或构造子，并按请求包检查可见性。
pub fn SymbolTable::resolve_in_package(
  self : SymbolTable,
  target_package : String,
  raw_name : String,
  requesting_package : String,
) -> Resolution {
  match self.packages.get(target_package) {
    Some(scope) => lookup_value(scope, raw_name, requesting_package)
    None => NotFound
  }
}

///|
/// 判断映射后的类型名是否属于内建前导特质。
fn is_prelude_trait_name(mapped : String) -> Bool {
  match mapped {
    "Eq" | "Compare" | "Hash" | "Show" | "Default" | "Logger" => true
    _ => false
  }
}

///|
/// 解析类型名称，可带导入包别名。
pub fn SymbolTable::resolve_type(
  self : SymbolTable,
  pkg : String,
  raw_name : String,
  surface_alias : String?,
) -> Resolution {
  match surface_alias {
    None => {
      let mapped = map_type_name(raw_name)
      let local = match self.packages.get(pkg) {
        Some(scope) => lookup_type(scope, mapped, pkg)
        None => NotFound
      }
      match local {
        NotFound => {
          // 前导名称按包优先级依次解析：builtin、debug 预设与本包可见的 debug 包。
          // 预设包不依赖 builtin 是否被导入，避免无导入工程无法解析 Debug 与 Repr。
          let mut resolved : Resolution = NotFound
          if pkg != "moonbitlang/core/builtin" {
            match self.packages.get("moonbitlang/core/builtin") {
              Some(scope) => resolved = lookup_type(scope, mapped, pkg)
              None => ()
            }
          }
          match resolved {
            Found(_) | Invisible(_) | NotAType(_) => resolved
            NotFound => if mapped == "Repr" || mapped == "Debug" {
              match self.packages.get("moonbitlang/core/debug") {
                Some(debug_scope) => lookup_type(debug_scope, mapped, pkg)
                None => NotFound
              }
            } else {
              NotFound
            }
          }
        }
        _ => local
      }
    }
    Some(alias_name) => match self.resolve_package_alias(pkg, alias_name) {
      Some(target) => {
        let actual_name = self.resolve_member_target(pkg, alias_name, raw_name)
        let mapped = map_type_name(actual_name)
        match self.packages.get(target) {
          Some(scope) => lookup_type(scope, mapped, pkg)
          None => NotFound
        }
      }
      None => NotFound
    }
  }
}

///|
/// 判断构造子对请求包是否可见。
fn constructor_visible(constructor : ConstructorRef, requesting : String) -> Bool {
  if constructor.pkg == requesting {
    true
  } else {
    match constructor.visibility {
      Private => false
      _ => true
    }
  }
}

///|
/// 在枚举构造子列表中按映射名查找。
fn find_constructor_variant(
  variants : Array[ConstructorRef],
  mapped_name : String,
  requesting : String,
) -> ConstructorResolution {
  let mut found : ConstructorResolution = NotFound
  for constructor in variants {
    if constructor.name == mapped_name {
      found = if constructor_visible(constructor, requesting) {
        Found(constructor)
      } else {
        Invisible(constructor)
      }
    }
  }
  found
}

///|
/// 解析构造子名称。qualifier 可为枚举类型名或导入包别名，支持 `枚举::构造子`、`包::枚举::构造子` 形式。
pub fn SymbolTable::resolve_constructor(
  self : SymbolTable,
  pkg : String,
  raw_name : String,
  qualifier : String?,
) -> ConstructorResolution {
  let mapped = map_constructor_name(raw_name)
  let scope = match self.packages.get(pkg) {
    Some(found) => found
    None => return NotFound
  }
  match qualifier {
    None => {
      let local : ConstructorResolution = match scope.constructors.get(mapped) {
        Some(constructor) => if constructor_visible(constructor, pkg) {
          Found(constructor)
        } else {
          Invisible(constructor)
        }
        None => NotFound
      }
      match local {
        NotFound => if pkg != "moonbitlang/core/builtin" {
          match self.packages.get("moonbitlang/core/builtin") {
            Some(builtin_scope) => match builtin_scope.constructors.get(mapped) {
              Some(constructor) => if constructor_visible(constructor, pkg) {
                Found(constructor)
              } else {
                Invisible(constructor)
              }
              None => NotFound
            }
            None => NotFound
          }
        } else {
          NotFound
        }
        _ => local
      }
    }
    Some(text) => {
      let segments = split_text(text, "::")
      if segments.length() == 1 {
        let qualifier_name = segments[0]
        // 先按当前包枚举类型名解析，再按导入包别名解析。
        let enum_mapped = map_type_name(qualifier_name)
        match scope.symbols.get(enum_mapped) {
          Some(symbol) => match symbol.kind {
            EnumType | ErrorType => {
              let enum_id : NamedTypeId = {
                pkg: symbol.pkg,
                name: symbol.name,
                display_name: symbol.display_name,
              }
              if !symbol_visible(symbol, pkg) {
                match scope.enum_variants.get(enum_id.key()) {
                  Some(variants) => {
                    let mut hidden : ConstructorResolution = NotFound
                    for constructor in variants {
                      if constructor.name == mapped {
                        hidden = Invisible(constructor)
                      }
                    }
                    hidden
                  }
                  None => NotFound
                }
              } else {
                match scope.enum_variants.get(enum_id.key()) {
                  Some(variants) => find_constructor_variant(variants, mapped, pkg)
                  None => QualifierNotFound
                }
              }
            }
            _ => {
              // 其余类型继续按导入包别名解析。
              match self.resolve_package_alias(pkg, qualifier_name) {
                Some(target) => {
                  let actual_name = self.resolve_member_target(
                    pkg, qualifier_name, raw_name,
                  )
                  self.resolve_constructor_in_target(
                    target, map_constructor_name(actual_name), pkg,
                  )
                }
                None => QualifierNotFound
              }
            }
          }
          None => match self.resolve_package_alias(pkg, qualifier_name) {
            Some(target) => {
              let actual_name = self.resolve_member_target(
                pkg, qualifier_name, raw_name,
              )
              self.resolve_constructor_in_target(
                target, map_constructor_name(actual_name), pkg,
              )
            }
            None => QualifierNotFound
          }
        }
      } else if segments.length() == 2 {
        let first = segments[0]
        let second = segments[1]
        match self.resolve_package_alias(pkg, first) {
          Some(target) => match self.packages.get(target) {
            Some(target_scope) => {
              let enum_mapped = map_type_name(second)
              match target_scope.symbols.get(enum_mapped) {
                Some(symbol) => match symbol.kind {
                  EnumType | ErrorType => match target_scope.enum_variants.get(
                    symbol.pkg + "::" + symbol.name,
                  ) {
                    Some(variants) => find_constructor_variant(variants, mapped, pkg)
                    None => QualifierNotFound
                  }
                  _ => {
                    let actual_name = self.resolve_member_target(
                      pkg, first, raw_name,
                    )
                    self.resolve_constructor_in_target(
                      target, map_constructor_name(actual_name), pkg,
                    )
                  }
                }
                None => {
                  let actual_name = self.resolve_member_target(pkg, first, raw_name)
                  self.resolve_constructor_in_target(
                    target, map_constructor_name(actual_name), pkg,
                  )
                }
              }
            }
            None => QualifierNotFound
          }
          None => QualifierNotFound
        }
      } else {
        QualifierNotFound
      }
    }
  }
}

///|
/// 在目标包中按非限定构造子名解析。
fn SymbolTable::resolve_constructor_in_target(
  self : SymbolTable,
  target : String,
  mapped : String,
  requesting : String,
) -> ConstructorResolution {
  match self.packages.get(target) {
    Some(scope) => match scope.constructors.get(mapped) {
      Some(constructor) => if constructor_visible(constructor, requesting) {
        Found(constructor)
      } else {
        Invisible(constructor)
      }
      None => NotFound
    }
    None => NotFound
  }
}

///|
/// 解析 trait 方法。trait_name 与 method_name 保留原始拼写，trait_name 按类型名规则映射。
pub fn SymbolTable::resolve_trait_method(
  self : SymbolTable,
  pkg : String,
  trait_name : String,
  surface_alias : String?,
  method_name : String,
) -> TraitMethodResolution {
  let trait_mapped = map_type_name(trait_name)
  let (target_package, scope) = match surface_alias {
    None => match self.packages.get(pkg) {
      Some(found) => (pkg, found)
      None => return NotFound
    }
    Some(alias_name) => match self.resolve_package_alias(pkg, alias_name) {
      Some(target) => match self.packages.get(target) {
        Some(found) => (target, found)
        None => return NotFound
      }
      None => return NotFound
    }
  }
  match scope.traits.get(trait_mapped) {
    None => NotFound
    Some(info) => {
      let mut method_found = false
      for method in info.methods {
        if method == method_name {
          method_found = true
        }
      }
      if !method_found {
        NotFound
      } else {
        let reference : TraitMethodRef = {
          trait_id: info.id,
          name: method_name,
          meta: info.meta,
        }
        match lookup_mapped(scope, trait_mapped, pkg) {
          Invisible(_) => Invisible(reference)
          _ => if target_package == pkg {
            Found(reference)
          } else {
            match scope.symbols.get(trait_mapped) {
              Some(symbol) => match symbol.visibility {
                Private => Invisible(reference)
                _ => Found(reference)
              }
              None => NotFound
            }
          }
        }
      }
    }
  }
}
