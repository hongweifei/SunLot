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
/// 将接口摘要结构转换为已加载模块绑定。
pub fn load_interface_summary(
  summary : InterfaceSummary,
) -> Result[LoadedModuleBinding, Array[@pub.Diagnostic]] {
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
