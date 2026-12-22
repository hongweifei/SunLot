///|
/// 包清单导入声明注入与 `sun.pkg` 文件读取。

///|
/// 将包清单中的导入声明注入统一语法树包节点。
pub fn inject_manifest_imports(
  package_node : @ast.PackageNode,
  config : ProjectConfig,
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

///|
/// 读取并解析单个 `sun.pkg` 文件；解析失败按配置错误报告。
pub fn load_sun_pkg_file(
  path : String,
) -> Result[SunPkgData, @pub.Diagnostic] {
  let text = match @driver.read_text_file(path, @driver.SF_READ_CONFIG, "包清单") {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  match parse_sun_pkg_text(text) {
    Ok(data) => Ok(data)
    Err(message) =>
      if message.contains("后端") {
        Err(
          @driver.backend_selection_error(
            "无法解析包清单「" + path + "」：" + message,
          ),
        )
      } else {
        Err(
          @driver.input_error(
            path,
            @driver.SF_CONFIG_ERROR,
            "无法解析包清单「" + path + "」：" + message,
          ),
        )
      }
  }
}
