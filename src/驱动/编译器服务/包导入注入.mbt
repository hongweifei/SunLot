///|
/// 编译服务层包清单导入注入：将 `sun.pkg` 导入声明合并进统一语法树。

///|
/// 将包清单中的导入声明注入统一语法树包节点。
pub fn inject_manifest_imports(
  package_node : @ast.PackageNode,
  config : @proj.ProjectConfig,
) -> @ast.PackageNode {
  if config.imports.length() == 0 {
    return package_node
  }
  let file = match config.package_file {
    Some(path) => path
    None => "<sun.pkg>"
  }
  let items : Array[@ast.TopItem] = []
  for item in config.imports {
    let meta = @ast.meta(file, @ast.SourceLang::SunLot, item.line, 1, item.line, 1)
    let members : Array[@ast.MemberAlias] = []
    for pair in item.members {
      let (local_alias, target_member) = pair
      members.push({
        source_name: local_alias,
        target_name: target_member,
        meta,
      })
    }
    let semantic_path = if item.path.contains("/") {
      item.path
    } else {
      item.path + "/" + item.path
    }
    let decl : @ast.ImportDecl = {
      path: semantic_path,
      package_alias: Some(item.package_alias),
      member_aliases: members,
      kind: @ast.ImportKind::Normal,
      meta,
    }
    items.push(@ast.TopItem::{
      kind: @ast.TopItemKind::Import(decl),
      meta,
    })
  }
  for existing in package_node.items {
    items.push(existing)
  }
  { ..package_node, items }
}
