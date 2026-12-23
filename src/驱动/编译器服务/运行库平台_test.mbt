///|
/// 读取运行库平台契约或平台源文件文本。
fn platform_test_read_text(path : String) -> String {
  try {
    @fs.read_file_to_string(path)
  } catch {
    @fs.IOError(message) => abort("无法读取「" + path + "」：" + message)
  }
}

///|
/// 从契约文件提取以指定前缀标记的声明文本。
fn platform_test_marked_lines(text : String, marker : String) -> Array[String] {
  let items : Array[String] = []
  let prefix_length = marker.length()
  for raw in text.split("\n") {
    let line = raw.trim().to_owned()
    if line.has_prefix(marker) {
      let rest = String::from_array(line.to_array()[prefix_length:line.length()])
      items.push(rest.trim().to_owned())
    }
  }
  items
}

///|
/// 从函数声明文本提取“函数”之前的符号名。
fn platform_test_declaration_name(declaration : String) -> String {
  let chars = declaration.to_array()
  let mut index = 0
  while index + 1 < chars.length() {
    if chars[index] == '函' && chars[index + 1] == '数' {
      return String::from_array(chars[0:index])
    }
    index = index + 1
  }
  declaration
}

///|
/// 收集目标平台源码集合中的顶层平台函数声明，并拒绝重复定义。
fn platform_test_declarations(
  target : @pub.Target,
  files : Array[String],
) -> Map[String, String] {
  let declarations : Map[String, String] = Map([])
  for path in files {
    let text = platform_test_read_text(path)
    for raw in text.split("\n") {
      if raw.has_prefix("平台_") && raw.contains("：") {
        let chars = raw.to_array()
        let mut colon = -1
        for index, ch in chars {
          if ch == '：' {
            colon = index
            break
          }
        }
        if colon > 0 {
          let declaration = String::from_array(chars[0:colon])
          if declaration.contains("函数") {
            let name = platform_test_declaration_name(declaration)
            match declarations.get(name) {
              Some(_) =>
                abort(
                  "目标「" +
                  @pub.target_text(target) +
                  "」的平台函数重复定义：" +
                  declaration,
                )
              None => declarations[name] = declaration
            }
          }
        }
      }
    }
  }
  declarations
}

///|
test "运行库平台契约覆盖全部受支持原生目标" {
  let runtime_root = match @proj.resolve_runtime_root() {
    Ok(value) => value
    Err(diag) => abort("无法定位运行库目录：" + @pub.diagnostic_json(diag))
  }
  let contract_path = @pub.path_join(
    @pub.path_join(runtime_root, "平台"),
    "接口.sun",
  )
  let contract_text = platform_test_read_text(contract_path)
  let required = platform_test_marked_lines(contract_text, "#必需：")
  assert_eq(required.length(), 10)
  let targets : Array[@pub.Target] = [
    @pub.Target::WindowsX86_64,
    @pub.Target::WindowsAarch64,
    @pub.Target::LinuxX86_64,
    @pub.Target::LinuxAarch64,
    @pub.Target::MacosX86_64,
    @pub.Target::MacosArm64,
    @pub.Target::BareMetalX86_64,
    @pub.Target::BareMetalAarch64,
  ]
  for target in targets {
    let (_, platform_files) = match @proj.runtime_source_lists(
      runtime_root,
      target,
    ) {
      Ok(value) => value
      Err(diag) =>
        abort(
          "目标「" +
          @pub.target_text(target) +
          "」运行库源码选择失败：" +
          @pub.diagnostic_json(diag),
        )
    }
    let declarations = platform_test_declarations(target, platform_files)
    for expected in required {
      let name = platform_test_declaration_name(expected)
      match declarations.get(name) {
        Some(actual) =>
          if actual != expected {
            abort(
              "目标「" +
              @pub.target_text(target) +
              "」平台契约签名不一致：期望「" +
              expected +
              "」，实际「" +
              actual +
              "」",
            )
          }
        None =>
          abort(
            "目标「" +
            @pub.target_text(target) +
            "」缺少平台契约函数：「" +
            expected +
            "」",
          )
      }
    }
  }
}
