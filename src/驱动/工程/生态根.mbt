///|
/// 生态包根目录解析：由工作区成员、项目与模块级 `.mooncakes`、本地依赖与
/// `MOON_HOME/lib/core` 共同构造显式的模块根表，供包导入路径解析使用。
///
/// 解析只读取磁盘上真实存在的模块清单，不做祖先目录启发式扫描：
/// 每个模块根都来自 `moon.work`/`sun.work` 成员、`sun.mod` 本地依赖或已安装的
/// `.mooncakes/<所有者>/<模块>`，因此同一工程在任意工作目录下解析结果一致。

///|
/// 一个可导入模块的根目录记录。
pub(all) struct EcosystemModuleRoot {
  module_name : String
  directory : String
  source_root : String
  version : String
  origin : String
}

///|
/// 生态包根表：模块根集合、核心库根与诊断用的已扫描缓存目录。
pub(all) struct PackageRoots {
  project_root : String
  module_roots : Array[EcosystemModuleRoot]
  mut core_root : String?
  scanned_caches : Array[String]
}

///|
/// 空根表。
pub fn empty_package_roots(project_root : String) -> PackageRoots {
  { project_root, module_roots: [], core_root: None, scanned_caches: [] }
}

///|
/// 判断目录是否存在且为目录。
pub fn roots_directory_exists(path : String) -> Bool {
  @fs.path_exists(path) && (try @fs.is_dir(path) catch { _ => false })
}

///|
/// 在根表中登记模块；同名模块保留首次登记（更靠近工程根的来源优先）。
pub fn PackageRoots::register(
  self : PackageRoots,
  module_name : String,
  directory : String,
  source_root : String,
  version : String,
  origin : String,
) -> Unit {
  if module_name.length() == 0 {
    return
  }
  for existing in self.module_roots {
    if existing.module_name == module_name {
      return
    }
  }
  self.module_roots.push({
    module_name,
    directory,
    source_root,
    version,
    origin,
  })
}

///|
/// 读取模块根目录下的 `moon.mod` 并登记；缺失或非法清单一律快速失败，
/// 不按目录名推测模块名。
fn PackageRoots::register_module_directory(
  self : PackageRoots,
  directory : String,
  origin : String,
) -> Result[Unit, @pub.Diagnostic] {
  let manifest_path = @pub.path_join(directory, "moon.mod")
  if !@fs.path_exists(manifest_path) {
    return Err(
      @driver.manifest_diagnostic(
        directory, 1, 1, @driver.SJ_MANIFEST_SYNTAX,
        "模块根「" + directory + "」（来源：" + origin + "）缺少 moon.mod；",
      ),
    )
  }
  let manifest = match load_moon_module_manifest(manifest_path) {
    Ok(value) => value
    Err(diag) => return Err(diag)
  }
  let source_root = moon_module_source_root(directory, manifest)
  let version = if manifest.version.length() > 0 { manifest.version } else { "0.0.0" }
  self.register(manifest.name, directory, source_root, version, origin)
  Ok(())
}

///|
/// 扫描一个 `.mooncakes` 目录：登记 `所有者/模块` 层级下的全部模块根，
/// 并递归登记这些模块自带的嵌套 `.mooncakes`，覆盖传递依赖。
pub fn scan_mooncakes_directory(
  roots : PackageRoots,
  directory : String,
  origin : String,
  depth : Int,
) -> Result[Unit, @pub.Diagnostic] {
  if depth > 3 || !roots_directory_exists(directory) {
    return Ok(())
  }
  roots.scanned_caches.push(directory)
  let owners : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  owners.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for owner in owners {
    if @driver.skip_directory_name(owner) {
      continue
    }
    let owner_dir = @pub.path_join(directory, owner)
    // `.mooncakes` 直接子项只能是所有者目录；其余内容不属于依赖布局。
    if !roots_directory_exists(owner_dir) {
      continue
    }
    let modules : Array[String] = try {
      @fs.read_dir(owner_dir).to_owned()
    } catch {
      @fs.IOError(_) => []
    }
    modules.mut_view().stable_sort_by(@pub.lexical_compare_text)
    for module_name in modules {
      if @driver.skip_directory_name(module_name) {
        continue
      }
      let module_dir = @pub.path_join(owner_dir, module_name)
      if !roots_directory_exists(module_dir) {
        continue
      }
      match roots.register_module_directory(module_dir, origin) {
        Err(diag) => return Err(diag)
        Ok(_) => ()
      }
      // 嵌套依赖：该模块自带的 .mooncakes 目录。
      let nested = @pub.path_join(module_dir, ".mooncakes")
      if roots_directory_exists(nested) {
        match scan_mooncakes_directory(roots, nested, origin + "/嵌套", depth + 1) {
          Err(diag) => return Err(diag)
          Ok(_) => ()
        }
      }
    }
  }
  Ok(())
}

///|
/// 判断导入路径是否属于 MoonBit 标准库。
pub fn is_core_package_path(import_path : String) -> Bool {
  @pub.text_starts_with(import_path, "moonbitlang/core/") ||
  import_path == "moonbitlang/core"
}

///|
/// 由工程根目录构造最小根表：项目 `.mooncakes` 与核心库。
pub fn package_roots_for_root(
  project_root : String,
) -> Result[PackageRoots, @pub.Diagnostic] {
  let roots = empty_project_roots(project_root)
  let project_cakes = @pub.path_join(project_root, ".mooncakes")
  match scan_mooncakes_directory(roots, project_cakes, "项目 .mooncakes", 0) {
    Err(diag) => Err(diag)
    Ok(_) => Ok(roots)
  }
}

///|
/// 构造只含核心库的空根表。
pub fn empty_project_roots(project_root : String) -> PackageRoots {
  let roots = empty_package_roots(project_root)
  roots.set_core_root(resolve_moon_core_root())
  roots
}

///|
/// 设置核心库根目录。
pub fn PackageRoots::set_core_root(self : PackageRoots, root : String?) -> Unit {
  self.core_root = root
}

///|
/// 在已登记模块根中按最长模块名前缀解析包导入路径。
pub fn PackageRoots::resolve_package_path(
  self : PackageRoots,
  import_path : String,
) -> EcosystemModuleRoot? {
  let mut best : EcosystemModuleRoot? = None
  let mut best_length = -1
  for candidate in self.module_roots {
    let prefix = candidate.module_name
    let matches = import_path == prefix ||
      @pub.text_starts_with(import_path, prefix + "/")
    if matches && prefix.length() > best_length {
      best = Some(candidate)
      best_length = prefix.length()
    }
  }
  best
}

///|
/// 计算包导入路径在模块内的相对包路径。
pub fn package_relative_path(import_path : String, module_name : String) -> String {
  if import_path == module_name {
    return ""
  }
  let chars = import_path.to_array()
  let start = module_name.length() + 1
  if start >= chars.length() {
    return ""
  }
  String::from_array(chars[start:chars.length()])
}

///|
/// 由模块根与包相对路径得到包目录。
pub fn package_directory_of(
  module_root : EcosystemModuleRoot,
  import_path : String,
) -> String {
  let relative = package_relative_path(import_path, module_root.module_name)
  if relative.length() == 0 {
    module_root.source_root
  } else {
    @pub.path_join(module_root.source_root, relative)
  }
}

///|
/// 解析导入包目录：核心库走 `MOON_HOME/lib/core`，其余按显式模块根查找。
pub fn PackageRoots::package_directory(
  self : PackageRoots,
  import_path : String,
) -> String? {
  if is_core_package_path(import_path) {
    match self.core_root {
      Some(core) => {
        let relative = package_relative_path(import_path, "moonbitlang/core")
        let candidate = if relative.length() == 0 {
          core
        } else {
          @pub.path_join(core, relative)
        }
        return if roots_directory_exists(candidate) { Some(candidate) } else { None }
      }
      None => return None
    }
  }
  match self.resolve_package_path(import_path) {
    Some(module_root) => {
      let directory = package_directory_of(module_root, import_path)
      if roots_directory_exists(directory) {
        Some(directory)
      } else {
        None
      }
    }
    None => None
  }
}

///|
/// 生成包导入无法解析时的诊断文本，说明已登记的模块根与缓存目录。
pub fn PackageRoots::describe_unresolved(
  self : PackageRoots,
  import_path : String,
) -> String {
  let builder = StringBuilder()
  builder.write_string(
    "无法解析包导入「" + import_path + "」：未在工作区成员、本地依赖、",
  )
  builder.write_string(".mooncakes 或核心库中找到对应包目录。")
  if self.module_roots.length() > 0 {
    builder.write_string("已登记模块根：")
    for index, root in self.module_roots {
      if index > 0 {
        builder.write_string("、")
      }
      builder.write_string(root.module_name + "（" + root.origin + "）")
    }
  } else {
    builder.write_string("当前工程没有登记任何模块根。")
  }
  match self.core_root {
    Some(core) => {
      builder.write_string("核心库根目录：" + core + "；候选包路径：")
      let relative = package_relative_path(import_path, "moonbitlang/core")
      let candidate = if relative.length() == 0 {
        core
      } else {
        @pub.path_join(core, relative)
      }
      builder.write_string(candidate + "（不存在）。")
    }
    None => builder.write_string(moon_core_root_diagnostic_text())
  }
  if self.scanned_caches.length() > 0 {
    builder.write_string("已扫描缓存目录：")
    for index, directory in self.scanned_caches {
      if index > 0 {
        builder.write_string("、")
      }
      builder.write_string(directory)
    }
    builder.write_string("。")
  } else {
    builder.write_string("未扫描到任何 .mooncakes 缓存目录。")
  }
  builder.to_string()
}
