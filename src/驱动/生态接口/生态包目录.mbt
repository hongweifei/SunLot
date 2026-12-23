// SunLot 生态接口 · 职责：生态包目录解析、接口绑定装载与源码包发现。

using @proj { type SunPkgImport, strip_manifest_comments, split_top_level, parse_import_item }

///|
/// 列出目录内的 `.suni` 与 `pkg.generated.mbti` 文件。
fn directory_interface_candidates(directory : String) -> (Array[String], Array[String]) {
  let suni_files : Array[String] = []
  let mbti_files : Array[String] = []
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    if @pub.text_ends_with(name, ".suni") {
      suni_files.push(@pub.path_join(directory, name))
    } else if name == "pkg.generated.mbti" {
      mbti_files.push(@pub.path_join(directory, name))
    }
  }
  (suni_files, mbti_files)
}

///|
/// 在工程根、本地依赖目录与标准库目录中解析生态包目录。
fn resolve_ecosystem_directory(
  import_path : String,
  project_root : String?,
) -> String? {
  let segments = @pub.text_split_char(import_path, '/')
  if segments.length() == 0 {
    return None
  }
  let candidates : Array[String] = []
  if segments.length() >= 2 {
    let module_dir = segments[0] + "/" + segments[1]
    let mut package_rel = ""
    for index in 2..<segments.length() {
      if package_rel.length() > 0 {
        package_rel = package_rel + "/"
      }
      package_rel = package_rel + segments[index]
    }
    match project_root {
      Some(root) => {
        let base = @pub.path_join(@pub.path_join(root, "third_party"), module_dir)
        if package_rel.length() > 0 {
          candidates.push(@pub.path_join(base, package_rel))
        } else {
          candidates.push(base)
        }
      }
      None => ()
    }
  }
  if @pub.text_starts_with(import_path, "moonbitlang/core/") {
    let chars = import_path.to_array()
    let rel = String::from_array(chars[17:chars.length()])
    match @env.get_env_var("MOON_HOME") {
      Some(moon_home) =>
        candidates.push(@pub.path_join(@pub.path_join(moon_home, "lib/core"), rel))
      None => ()
    }
    let base_dirs : Array[String] = []
    match @env.current_dir() {
      Some(cwd) => base_dirs.push(@pub.normalize_slashes(cwd))
      None => ()
    }
    let args = @env.args()
    if args.length() > 0 {
      let exe_dir = @pub.path_parent(@pub.normalize_slashes(args[0]))
      if exe_dir.length() > 0 {
        base_dirs.push(exe_dir)
      }
    }
    for base in base_dirs {
      candidates.push(@pub.path_join(base, ".tmp/moon/lib/core/" + rel))
      let mut ancestor = base
      let mut steps = 0
      while ancestor.length() > 0 && steps < 10 {
        steps = steps + 1
        candidates.push(@pub.path_join(ancestor, ".tmp/moon/lib/core/" + rel))
        let parent = @pub.path_parent(@pub.normalize_slashes(ancestor))
        if parent.length() == 0 || parent == ancestor {
          break
        }
        ancestor = parent
      }
    }
  }
  if segments.length() == 2 {
    match project_root {
      Some(root) => {
        candidates.push(@pub.path_join(@pub.path_join(root, "third_party"), import_path))
      }
      None => ()
    }
  }
  for candidate in candidates {
    if @fs.path_exists(candidate) {
      let is_dir = try @fs.is_dir(candidate) catch { _ => false }
      if is_dir {
        return Some(candidate)
      }
    }
  }
  None
}


///|
/// 按导入包路径加载生态包接口摘要绑定。
pub fn load_ecosystem_binding(
  import_path : String,
  project_root : String?,
) -> Result[@iface.LoadedModuleBinding, Array[@pub.Diagnostic]] {
  let directory = match resolve_ecosystem_directory(import_path, project_root) {
    Some(value) => value
    None =>
      return Err([
        @driver.config_error(
          "无法解析包导入「" +
          import_path +
          "」：未在工程本地路径依赖或标准库目录中找到对应包目录。",
        ),
      ])
  }
  let (suni_files, mbti_files) = directory_interface_candidates(directory)
  if suni_files.length() > 0 {
    let text = match @driver.read_text_file(
      suni_files[0],
      @driver.SF_READ_INTERFACE,
      "生态包接口摘要",
    ) {
      Ok(value) => value
      Err(diag) => return Err([diag])
    }
    return @iface.load_interface_summary_text(text)
  }
  if mbti_files.length() > 0 {
    let text = match @driver.read_text_file(
      mbti_files[0],
      @driver.SF_READ_CONFIG,
      "生态包接口描述",
    ) {
      Ok(value) => value
      Err(diag) => return Err([diag])
    }
    return load_mbti_interface(import_path, mbti_files[0], text)
  }
  Err([
    @driver.config_error(
      "无法加载包导入「" +
      import_path +
      "」的接口摘要：目录「" +
      directory +
      "」不包含 .suni 或 pkg.generated.mbti。",
    ),
  ])
}

///|
/// 可源码编译的生态包信息。
pub(all) struct EcosystemSourcePackage {
  import_path : String
  directory : String
  files : Array[String]
  dependencies : Array[String]
  imports : Array[SunPkgImport]
}

///|
/// 列出目录内可直接编译的 MoonBit 源文件，排除测试、白盒测试与基准文件。
fn ecosystem_source_files(directory : String) -> Array[String] {
  let files : Array[String] = []
  let entries : Array[String] = try {
    @fs.read_dir(directory).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  entries.mut_view().stable_sort_by(@pub.lexical_compare_text)
  for name in entries {
    if !@pub.text_ends_with(name, ".mbt") {
      continue
    }
    if @pub.text_ends_with(name, "_test.mbt") ||
      @pub.text_ends_with(name, "_wbtest.mbt") ||
      @pub.text_ends_with(name, "_bench.mbt") {
      continue
    }
    let full = @pub.path_join(directory, name)
    let is_directory = try @fs.is_dir(full) catch { _ => false }
    if !is_directory {
      files.push(full)
    }
  }
  files
}

///|
/// 解析生态包目录与源码清单；依赖取接口摘要声明的导入包并补入 builtin。
fn moonbit_target_file_excluded(pkg_text : String, file_name : String) -> Bool {
  let mut in_targets = false
  for line in @pub.text_split_char(pkg_text, '\n') {
    let trimmed = line.trim().to_string()
    if trimmed.contains("targets:") {
      in_targets = true
      continue
    }
    if !in_targets {
      continue
    }
    if trimmed.starts_with("}") {
      in_targets = false
      continue
    }
    let quote_positions : Array[Int] = []
    let chars = trimmed.to_array()
    for i in 0..<chars.length() {
      if chars[i] == '"' {
        quote_positions.push(i)
      }
    }
    if quote_positions.length() >= 2 {
      let start = quote_positions[0] + 1
      let end = quote_positions[1]
      if start <= end && end <= chars.length() {
        let candidate = String::from_array(chars[start:end])
        if candidate == file_name {
          let mut bracket_start = -1
          let mut bracket_end = -1
          for i in 0..<chars.length() {
            if chars[i] == '[' && bracket_start < 0 {
              bracket_start = i
            }
            if chars[i] == ']' {
              bracket_end = i
            }
          }
          let tokens : Array[String] = []
          if bracket_start >= 0 && bracket_end > bracket_start {
            let inner_chars = chars[(bracket_start + 1):bracket_end]
            let mut token_chars : Array[Char] = []
            let mut inside = false
            for ch in inner_chars {
              if ch == '"' {
                if inside {
                  tokens.push(String::from_array(token_chars))
                  token_chars = []
                }
                inside = !inside
              } else if inside {
                token_chars.push(ch)
              }
            }
          }
          if tokens.length() > 0 {
            if tokens[0] == "not" {
              let mut has_native = false
              for token in tokens {
                if token == "native" {
                  has_native = true
                }
              }
              return has_native
            }
            let mut has_native_or_any = false
            for token in tokens {
              if token == "native" || token == "any" {
                has_native_or_any = true
              }
            }
            return !has_native_or_any
          }
        }
      }
    }
  }
  false
}

pub fn ecosystem_source_package(
  import_path : String,
  project_root : String?,
) -> Result[EcosystemSourcePackage, Array[@pub.Diagnostic]] {
  let directory = match resolve_ecosystem_directory(import_path, project_root) {
    Some(value) => value
    None =>
      return Err([
        @driver.config_error(
          "无法解析包导入「" + import_path + "」的源码目录。",
        ),
      ])
  }
  let pkg_path = @pub.path_join(directory, "moon.pkg")
  let mut pkg_text : String? = None
  if @fs.path_exists(pkg_path) {
    match @driver.read_text_file(pkg_path, @driver.SF_READ_CONFIG, "包清单") {
      Ok(text) => pkg_text = Some(text)
      Err(_) => ()
    }
  }
  let all_files = ecosystem_source_files(directory)
  let files : Array[String] = []
  for file in all_files {
    let base = @pub.path_last_segment(@pub.normalize_slashes(file))
    let excluded = match pkg_text {
      Some(text) => moonbit_target_file_excluded(text, base)
      None => false
    }
    if !excluded {
      files.push(file)
    }
  }
  if files.length() == 0 {
    return Err([
      @driver.config_error(
        "生态包「" + import_path + "」在目录「" + directory + "」中没有可编译的 MoonBit 源文件。",
      ),
    ])
  }
  let dependencies : Array[String] = []
  let mut has_builtin = false
  let add_dependency = fn(dependency : String) -> Unit {
    let mut seen = false
    for existing in dependencies {
      if existing == dependency {
        seen = true
      }
    }
    if !seen {
      dependencies.push(dependency)
    }
    if dependency == "moonbitlang/core/builtin" {
      has_builtin = true
    }
  }
  match load_ecosystem_binding(import_path, project_root) {
    Ok(binding) => {
      for dependency in binding.interface_summary.dependencies {
        add_dependency(dependency)
      }
    }
    Err(_) => ()
  }
  let mut imports : Array[SunPkgImport] = []
  match pkg_text {
    Some(text) => {
      let cleaned = strip_manifest_comments(text)
      let mut collecting = false
      let mut block_parts : Array[String] = []
      let parsed_imports : Array[SunPkgImport] = []
      for line in @pub.text_split_char(cleaned, '\n') {
        let trimmed = line.trim().to_string()
        if !collecting && (trimmed == "import {" || trimmed == "import{") {
          collecting = true
          block_parts = []
          continue
        }
        if collecting {
          let chars = trimmed.to_array()
          let mut close_index = -1
          for i in 0..<chars.length() {
            if chars[i] == '}' && close_index < 0 {
              close_index = i
            }
          }
          let content : String = if close_index >= 0 {
            String::from_array(chars[0:close_index])
          } else {
            trimmed
          }
          if content.trim().length() > 0 {
            block_parts.push(content)
          }
          if close_index >= 0 {
            let trailer = String::from_array(chars[close_index + 1:chars.length()])
            let is_test = trailer.contains("\"test\"") ||
              trailer.contains("\"wbtest\"")
            if !is_test {
              let mut block_text = ""
              for part in block_parts {
                if block_text.length() > 0 {
                  block_text = block_text + "\n"
                }
                block_text = block_text + part
              }
              for item_text in split_top_level(block_text, ',') {
                let item_trimmed = item_text.trim().to_owned()
                if item_trimmed.length() == 0 {
                  continue
                }
                match parse_import_item(item_trimmed, 1) {
                  Ok(item) => parsed_imports.push(item)
                  Err(_) => ()
                }
              }
            }
            collecting = false
          }
        }
      }
      if parsed_imports.length() > 0 {
        dependencies.clear()
        has_builtin = false
        imports = parsed_imports
        for item in imports {
          add_dependency(item.path)
        }
      }
    }
    None => ()
  }
  if !has_builtin {
    add_dependency("moonbitlang/core/builtin")
    if imports.length() > 0 {
      let mut has_import = false
      for item in imports {
        if item.path == "moonbitlang/core/builtin" {
          has_import = true
        }
      }
      if !has_import {
        imports.push({
          path: "moonbitlang/core/builtin",
          package_alias: "builtin",
          members: [],
          line: 1,
        })
      }
    }
  }
  if imports.length() == 0 {
    for dependency in dependencies {
      imports.push({
        path: dependency,
        package_alias: @pub.path_last_segment(dependency),
        members: [],
        line: 1,
      })
    }
  }
  Ok({ import_path, directory, files, dependencies, imports })
}
