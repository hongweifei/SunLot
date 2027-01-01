///|
/// 编译器核心包边界结构守卫：读取各包清单，禁止非法依赖边重新出现。

///|
fn boundary_read_manifest(path : String) -> String {
  try {
    @fs.read_file_to_string(path)
  } catch {
    @fs.IOError(message) => abort("无法读取包清单「" + path + "」：" + message)
  }
}

///|
fn boundary_imports(text : String) -> Array[String] {
  let paths : Array[String] = []
  for line in text.split("\n") {
    let chars = line.to_array()
    let mut first = -1
    let mut second = -1
    for index, ch in chars {
      if ch == '"' {
        if first < 0 {
          first = index
        } else if second < 0 {
          second = index
          break
        }
      }
    }
    if first >= 0 && second > first + 1 {
      let found = String::from_array(chars[(first + 1):second])
      if found.has_prefix("sunlot/") || found.has_prefix("moonbitlang/") {
        paths.push(found)
      }
    }
  }
  paths
}

///|
fn boundary_path_allowed(path : String, allowed : Array[String]) -> Bool {
  for prefix in allowed {
    if prefix.has_suffix("/") {
      if path.has_prefix(prefix) {
        return true
      }
    } else if path == prefix || path.has_prefix(prefix + "/") {
      return true
    }
  }
  false
}

///|
fn boundary_assert_manifest(
  manifest : String,
  allowed : Array[String],
  forbidden : Array[String],
) -> Unit {
  for path in boundary_imports(boundary_read_manifest(manifest)) {
    for prefix in forbidden {
      if path == prefix || path.has_prefix(prefix + "/") {
        abort("包边界违规：" + manifest + " 导入禁止依赖 " + path)
      }
    }
    if !boundary_path_allowed(path, allowed) {
      abort("包边界违规：" + manifest + " 导入未允许依赖 " + path)
    }
  }
}

///|
test "包边界：降级仅依赖语义模型、中间表示、公共层与内建目录" {
  boundary_assert_manifest(
    "src/编译器/降级/moon.pkg",
    [
      "sunlot/编译器/语义",
      "sunlot/编译器/中间表示",
      "sunlot/公共",
      "sunlot/编译器/内建目录",
      "moonbitlang/",
    ],
    [
      "sunlot/编译器/语义/检查",
      "sunlot/编译器/语法树",
      "sunlot/编译器/前端",
      "sunlot/编译器/后端",
    ],
  )
}

///|
test "包边界：中间表示不依赖前端、语义、降级与后端" {
  for manifest in [
    "src/编译器/中间表示/moon.pkg",
    "src/编译器/中间表示/优化/moon.pkg",
    "src/编译器/中间表示/校验/moon.pkg",
  ] {
    boundary_assert_manifest(
      manifest,
      ["sunlot/编译器/中间表示", "sunlot/公共", "moonbitlang/"],
      [],
    )
  }
}

///|
test "包边界：语法树模型不反向依赖各前端适配包与语义层" {
  boundary_assert_manifest(
    "src/编译器/语法树/moon.pkg",
    ["sunlot/公共", "moonbitlang/"],
    [],
  )
  let imports = boundary_imports(
    boundary_read_manifest("src/编译器/语法树/入口/moon.pkg"),
  )
  for path in imports {
    if path == "sunlot/编译器/语法树/格式化" ||
      path.has_prefix("sunlot/编译器/语法树/格式化/") {
      abort("包边界违规：语法树/入口 不得依赖格式化包")
    }
  }
}

///|
test "包边界：语义模型不反向依赖检查器与各子包" {
  boundary_assert_manifest(
    "src/编译器/语义/moon.pkg",
    ["sunlot/公共", "sunlot/编译器/语法树", "moonbitlang/"],
    ["sunlot/编译器/语义"],
  )
}

test "包边界：内建目录为独立叶子包" {
  boundary_assert_manifest(
    "src/编译器/内建目录/moon.pkg",
    ["moonbitlang/"],
    [
      "sunlot/编译器/语义",
      "sunlot/编译器/语义/检查",
      "sunlot/编译器/后端",
      "sunlot/编译器/降级",
    ],
  )
}

test "包边界：语义内建仅依赖语义模型与内建目录" {
  boundary_assert_manifest(
    "src/编译器/语义/内建/moon.pkg",
    ["sunlot/编译器/语义", "sunlot/编译器/内建目录", "moonbitlang/"],
    [
      "sunlot/编译器/语义/检查",
      "sunlot/编译器/后端",
      "sunlot/编译器/降级",
    ],
  )
}

///|
test "包边界：工程模型不依赖任何编译器层" {
  boundary_assert_manifest(
    "src/驱动/工程/moon.pkg",
    ["sunlot/驱动", "sunlot/公共", "moonbitlang/"],
    ["sunlot/编译器", "sunlot/驱动/生态接口", "sunlot/驱动/编译器服务"],
  )
}

///|
test "包边界：生态接口层不依赖检查器、降级、中间表示与后端" {
  boundary_assert_manifest(
    "src/驱动/生态接口/moon.pkg",
    [
      "sunlot/驱动",
      "sunlot/公共",
      "sunlot/编译器/语义",
      "moonbitlang/",
    ],
    [
      "sunlot/编译器/语义/检查",
      "sunlot/编译器/语法树",
      "sunlot/编译器/降级",
      "sunlot/编译器/中间表示",
      "sunlot/编译器/后端",
    ],
  )
}

///|
test "包边界：命令层仅依赖驱动、编译服务与工程模型" {
  boundary_assert_manifest(
    "src/驱动/命令/moon.pkg",
    [
      "sunlot/驱动",
      "sunlot/公共",
      "sunlot/编译器/语法树",
      "moonbitlang/",
    ],
    [
      "sunlot/编译器/语义",
      "sunlot/编译器/降级",
      "sunlot/编译器/中间表示",
      "sunlot/编译器/后端",
      "sunlot/编译器/前端",
    ],
  )
}

///|
test "包边界：驱动入口与可执行层不依赖编译器层" {
  boundary_assert_manifest(
    "src/驱动/moon.pkg",
    ["sunlot/公共", "moonbitlang/"],
    ["sunlot/编译器"],
  )
  boundary_assert_manifest(
    "src/驱动/sun/moon.pkg",
    ["sunlot/驱动", "sunlot/公共", "moonbitlang/"],
    ["sunlot/编译器"],
  )
}
