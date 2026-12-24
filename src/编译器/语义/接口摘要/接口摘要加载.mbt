// SunLot 语义层 · 职责：接口摘要加载公开入口与模块归并。

///|
/// 已加载的接口包绑定。
pub(all) struct LoadedModuleBinding {
  module_name : String
  package_name : String
  package_path : String
  interface_summary : InterfaceSummary
  module_node : @ast.ModuleNode
}

///|
/// 校验单个参数元数据：长度一致、标签与传入方式匹配且无重复标签。
fn api_validate_params(
  owner : String,
  types : Array[Type],
  labels : Array[String?],
  kinds : Array[String],
  diagnostics : Array[@pub.Diagnostic],
) -> Unit {
  if labels.length() != types.length() || kinds.length() != types.length() {
    diagnostics.push(
      api_summary_diagnostic(
        owner + "参数元数据长度不一致：类型 " + types.length().to_string() +
        "，标签 " + labels.length().to_string() + "，传入方式 " +
        kinds.length().to_string() + "。",
      ),
    )
    return
  }
  let seen_labels : Map[String, Bool] = Map([])
  for i in 0..<types.length() {
    let kind_text = kinds[i]
    if kind_text == "optional" {
      match types[i] {
        Type::Option(_) => ()
        _ =>
          diagnostics.push(
            api_summary_diagnostic(
              owner + "第 " + (i + 1).to_string() +
              " 个参数标记为 optional，但类型不是 Option 包装类型。",
            ),
          )
      }
    }
    match api_param_kind_from_text(kind_text) {
      None =>
        diagnostics.push(
          api_summary_diagnostic(
            owner + "第 " + (i + 1).to_string() + " 个参数传入方式无效：“" +
            kind_text + "”。",
          ),
        )
      Some(@ast.ParamKind::Positional) =>
        match labels[i] {
          Some(label) =>
            diagnostics.push(
              api_summary_diagnostic(
                owner + "第 " + (i + 1).to_string() +
                " 个位置参数不应带有标签“" + label + "”。",
              ),
            )
          None => ()
        }
      Some(_) =>
        match labels[i] {
          Some(label) =>
            if label.length() == 0 {
              diagnostics.push(
                api_summary_diagnostic(
                  owner + "第 " + (i + 1).to_string() + " 个参数标签为空。",
                ),
              )
            } else if seen_labels.get(label) is Some(_) {
              diagnostics.push(
                api_summary_diagnostic(
                  owner + "存在重复参数标签“" + label + "”。",
                ),
              )
            } else {
              seen_labels[label] = true
            }
          None =>
            diagnostics.push(
              api_summary_diagnostic(
                owner + "第 " + (i + 1).to_string() +
                " 个参数传入方式“" + kind_text + "”缺少参数标签。",
              ),
            )
        }
    }
  }
}

///|
/// 校验泛型参数名称列表。
fn api_validate_type_params(
  owner : String,
  type_params : Array[String],
  diagnostics : Array[@pub.Diagnostic],
) -> Unit {
  let seen : Map[String, Bool] = Map([])
  for name in type_params {
    if name.length() == 0 {
      diagnostics.push(api_summary_diagnostic(owner + "存在空类型参数名。"))
    } else if name != "_" && seen.get(name) is Some(_) {
      diagnostics.push(
        api_summary_diagnostic(owner + "存在重复类型参数“" + name + "”。"),
      )
    } else {
      seen[name] = true
    }
  }
}

///|
/// 校验错误效应集合。
fn api_validate_errors(
  owner : String,
  errors : Array[Type],
  diagnostics : Array[@pub.Diagnostic],
) -> Unit {
  let mut polymorphic_count = 0
  for error_ty in errors {
    match error_ty {
      Type::GenericParam(name) =>
        if name == "__raise_polymorphic__" {
          polymorphic_count = polymorphic_count + 1
        } else if name.length() == 0 {
          diagnostics.push(
            api_summary_diagnostic(owner + "存在空泛型错误效应。"),
          )
        }
      Type::Unit =>
        diagnostics.push(
          api_summary_diagnostic(owner + "错误效应不能是 Unit 类型。"),
        )
      _ => ()
    }
  }
  if polymorphic_count > 0 && errors.length() != 1 {
    diagnostics.push(
      api_summary_diagnostic(
        owner + "的多态错误效应标记必须单独出现。",
      ),
    )
  }
}

///|
/// 校验公开方法摘要。
fn api_validate_method(
  owner : String,
  method : InterfaceMethodSummary,
  diagnostics : Array[@pub.Diagnostic],
) -> Unit {
  let name = owner + "方法“" + method.name + "”";
  if method.name.length() == 0 {
    diagnostics.push(api_summary_diagnostic(owner + "存在空方法名。"))
  }
  api_validate_type_params(name, method.type_params, diagnostics)
  api_validate_params(
    name, method.param_types, method.param_labels, method.param_kinds,
    diagnostics,
  )
  api_validate_errors(name, method.error_effects, diagnostics)
}

///|
/// 校验公开接口摘要的类型、函数、值、特质、实现与元数据完整性。
pub fn validate_interface_summary(
  summary : InterfaceSummary,
) -> Array[@pub.Diagnostic] {
  let diagnostics : Array[@pub.Diagnostic] = []
  if summary.interface_version != "2" {
    diagnostics.push(
      api_summary_diagnostic(
        "接口摘要版本必须为 2，实际为：" + summary.interface_version,
      ),
    )
  }
  if summary.package_path.length() == 0 {
    diagnostics.push(api_summary_diagnostic("缺少包路径。"))
  }
  let dependency_seen : Map[String, Bool] = Map([])
  for dependency in summary.dependencies {
    if dependency.length() == 0 {
      diagnostics.push(api_summary_diagnostic("存在空包依赖项。"))
    } else if dependency_seen.get(dependency) is Some(_) {
      diagnostics.push(
        api_summary_diagnostic("包依赖重复：“" + dependency + "”。"),
      )
    } else {
      dependency_seen[dependency] = true
    }
  }
  for function_summary in summary.functions {
    let owner = "函数“" + function_summary.name + "”"
    if function_summary.name.length() == 0 {
      diagnostics.push(api_summary_diagnostic("存在空函数名。"))
    }
    if function_summary.symbol_name.length() == 0 {
      diagnostics.push(
        api_summary_diagnostic(owner + "缺少符号名。"),
      )
    }
    api_validate_type_params(owner, function_summary.type_params, diagnostics)
    api_validate_params(
      owner, function_summary.param_types, function_summary.param_labels,
      function_summary.param_kinds, diagnostics,
    )
    api_validate_errors(owner, function_summary.error_effects, diagnostics)
  }
  for value_summary in summary.values {
    if value_summary.name.length() == 0 {
      diagnostics.push(api_summary_diagnostic("存在空顶层值名。"))
    }
  }
  let validate_type_summary = fn(
    owner : String,
    item : InterfaceTypeSummary,
  ) -> Unit {
    if item.name.length() == 0 {
      diagnostics.push(api_summary_diagnostic(owner + "存在空类型名。"))
    }
    api_validate_type_params(
      owner + "类型“" + item.name + "”", item.type_params, diagnostics,
    )
    let derive_seen : Map[String, Bool] = Map([])
    for derive_name in item.derives {
      if derive_name.length() == 0 {
        diagnostics.push(api_summary_diagnostic(owner + "存在空派生名。"))
      } else if derive_seen.get(derive_name) is Some(_) {
        diagnostics.push(
          api_summary_diagnostic(
            owner + "类型“" + item.name + "”存在重复派生“" +
            derive_name + "”。",
          ),
        )
      } else {
        derive_seen[derive_name] = true
      }
    }
    if item.kind == "类型别名" && item.alias_target is None {
      diagnostics.push(
        api_summary_diagnostic(
          owner + "类型别名“" + item.name + "”缺少目标类型。",
        ),
      )
    }
    if item.kind == "细化类型" && item.base_type is None {
      diagnostics.push(
        api_summary_diagnostic(
          owner + "细化类型“" + item.name + "”缺少基础类型。",
        ),
      )
    }
  }
  for item in summary.types {
    validate_type_summary("公开", item)
  }
  for item in summary.error_types {
    validate_type_summary("错误", item)
  }
  for trait_summary in summary.traits {
    let owner = "特质“" + trait_summary.name + "”"
    if trait_summary.name.length() == 0 {
      diagnostics.push(api_summary_diagnostic("存在空特质名。"))
    }
    api_validate_type_params(owner, trait_summary.type_params, diagnostics)
    for method in trait_summary.methods {
      api_validate_method(owner, method, diagnostics)
    }
  }
  for impl_summary in summary.impls {
    match impl_summary.trait_name {
      Some(name) =>
        if name.length() == 0 {
          diagnostics.push(
            api_summary_diagnostic("特质实现存在空特质名。"),
          )
        }
      None => ()
    }
    match impl_summary.trait_package {
      Some(package_name) =>
        if package_name.length() == 0 {
          diagnostics.push(
            api_summary_diagnostic("特质实现存在空特质包路径。"),
          )
        }
      None => ()
    }
    let owner = match impl_summary.trait_name {
      Some(name) => "实现“" + name + "”"
      None => "固有实现"
    }
    api_validate_type_params(owner, impl_summary.type_params, diagnostics)
    for method in impl_summary.methods {
      api_validate_method(owner, method, diagnostics)
    }
  }
  diagnostics
}

///|
/// 将接口摘要结构转换为已加载模块绑定。
pub fn load_interface_summary(
  summary : InterfaceSummary,
) -> Result[LoadedModuleBinding, Array[@pub.Diagnostic]] {
  let validation = validate_interface_summary(summary)
  if validation.length() > 0 {
    return Err(validation)
  }
  match api_summary_module_node(summary) {
    Ok(module_node) => Ok({
      module_name: summary.module_name,
      package_name: summary.package_name,
      package_path: summary.package_path,
      interface_summary: summary,
      module_node: module_node,
    })
    Err(diagnostics) => Err(diagnostics)
  }
}

///|
/// 解析 `.suni` 文本并转换为已加载模块绑定。
pub fn load_interface_summary_text(
  text : String,
) -> Result[LoadedModuleBinding, Array[@pub.Diagnostic]] {
  match interface_summary_from_text(text) {
    Ok(summary) => load_interface_summary(summary)
    Err(diagnostics) => Err(diagnostics)
  }
}

///|
/// 按模块名归并多个接口包节点，供语义分析作为已加载模块使用。
pub fn loaded_modules_from_interfaces(
  bindings : Array[LoadedModuleBinding],
) -> Array[@ast.ModuleNode] {
  let result : Array[@ast.ModuleNode] = []
  for source in bindings {
    match source.module_node.name {
      Some(module_name) => {
        let mut existing : @ast.ModuleNode? = None
        for candidate in result {
          match candidate.name {
            Some(name) => if name == module_name && existing is None {
              existing = Some(candidate)
            }
            None => ()
          }
        }
        match existing {
          Some(module) => {
            let packages : Array[@ast.PackageNode] = []
            for pkg in module.packages {
              packages.push(pkg)
            }
            for pkg in source.module_node.packages {
              let mut exists = false
              for existing_pkg in packages {
                match (existing_pkg.name, pkg.name) {
                  (Some(a), Some(b)) => if a == b {
                    exists = true
                  }
                  _ => ()
                }
              }
              if !exists {
                packages.push(pkg)
              }
            }
            for i in 0..<result.length() {
              let candidate = result[i]
              if candidate.name == source.module_node.name {
                result[i] = @ast.ModuleNode::{
                  name: module.name,
                  packages: packages,
                  meta: module.meta,
                }
              }
            }
          }
          None => result.push(source.module_node)
        }
      }
      None => result.push(source.module_node)
    }
  }
  result
}
