/// 内建目录完整性、运行库覆盖与分派一致性测试。

fn catalog_read_tree(dir : String, result : StringBuilder) -> Unit {
  let entries : Array[String] = try {
    @fs.read_dir(dir).to_owned()
  } catch {
    @fs.IOError(_) => []
  }
  for entry in entries {
    let full = dir + "/" + entry
    let is_directory = try @fs.is_dir(full) catch { _ => false }
    if is_directory {
      catalog_read_tree(full, result)
    } else if entry.has_suffix(".sun") {
      let text : String = try @fs.read_file_to_string(full) catch {
        @fs.IOError(_) => ""
      }
      result.write_string(text)
    }
  }
}

fn catalog_runtime_text(dir : String) -> String {
  let result = StringBuilder()
  catalog_read_tree(dir, result)
  result.to_string()
}

test "内建目录：297 项核心清单完整且元数据齐全" {
  let listed : Array[BuiltinSpec] = []
  let seen : Map[String, Bool] = Map([])
  let family_counts : Map[String, Int] = Map([])
  for spec in builtin_specs() {
    if seen.get(spec.name) is Some(_) {
      fail("内建目录名称重复：" + spec.name)
    }
    seen[spec.name] = true
    if spec.source.length() == 0 || spec.params.length() == 0 ||
      spec.result.length() == 0 || spec.purpose.length() == 0 ||
      spec.lowering.length() == 0 {
      fail("内建条目元数据不完整：" + spec.name)
    }
    if spec.runtime_kind is Compiler {
      if spec.runtime_symbol.length() != 0 {
        fail("编译器降级条目不应声明运行库符号：" + spec.name)
      }
    } else if spec.runtime_symbol.length() == 0 {
      fail("运行库条目缺少运行库符号：" + spec.name)
    }
    if spec.listed {
      listed.push(spec)
      match spec.family {
        Some(family) => {
          let name = builtin_family_name(family)
          let old = match family_counts.get(name) {
            Some(value) => value
            None => 0
          }
          family_counts[name] = old + 1
        }
        None => fail("核心清单条目缺少功能族：" + spec.name)
      }
    }
  }
  assert_eq(listed.length(), 297)
  let expected_counts : Array[(String, Int)] = [
    ("全局与运行", 10),
    ("布尔、字符与8/16位转换", 15),
    ("有符号32/64位整数", 61),
    ("无符号32/64位整数", 50),
    ("双精度浮点", 25),
    ("字符串与字符串视图", 25),
    ("字节串与字节视图", 35),
    ("数组与定长数组", 29),
    ("数组视图", 27),
    ("128位向量", 20),
  ]
  for item in expected_counts {
    match family_counts.get(item.0) {
      Some(actual) => if actual != item.1 {
        fail(
          "功能族「" + item.0 + "」条目数期望 " + item.1.to_string() +
          "，实际 " + actual.to_string(),
        )
      }
      None => fail("缺少功能族：" + item.0)
    }
  }
  assert_eq(family_counts.length(), expected_counts.length())
}

test "内建目录：未知名称被拒绝" {
  assert_true(builtin_family_of("%unknown_builtin") is None)
  assert_eq(builtin_lowering("%unknown_builtin"), "未知内建名")
  assert_true(lookup_builtin_spec("%unknown_builtin") is None)
  assert_true(resolve_builtin_function("%unknown_builtin") is None)
}

test "内建目录：运行库符号覆盖与声明无漂移" {
  let builtin_text = catalog_runtime_text("运行库/内建")
  let external_text = catalog_runtime_text("运行库/核心") +
    catalog_runtime_text("运行库/平台")
  let mut builtin_symbols = 0
  let mut external_symbols = 0
  for spec in builtin_specs() {
    match spec.runtime_kind {
      Compiler => ()
      Builtin => {
        builtin_symbols = builtin_symbols + 1
        if !builtin_text.contains(spec.runtime_symbol + "函数") {
          fail(
            "内建条目 " + spec.name + " 引用的运行库符号未在 运行库/内建 声明：" +
            spec.runtime_symbol,
          )
        }
      }
      External => {
        external_symbols = external_symbols + 1
        if !external_text.contains(spec.runtime_symbol + "函数") {
          fail(
            "内建条目 " + spec.name + " 引用的外部运行库符号未声明：" +
            spec.runtime_symbol,
          )
        }
      }
    }
  }
  assert_true(builtin_symbols > 0)
  assert_true(external_symbols > 0)
}

test "内建目录：分派查询与登记视图一致" {
  for spec in builtin_specs() {
    match spec.function_kind {
      Some(func) => {
        assert_eq(resolve_builtin_function(spec.name), Some(func))
        assert_true(builtin_function_rule_name(func).length() > 0)
      }
      None => ()
    }
  }
  assert_eq(resolve_builtin_function("FixedArray::make"), Some(FixedArrayMake))
  assert_eq(resolve_builtin_function("panic"), Some(Panic))
  assert_eq(resolve_builtin_function("设置退出码"), Some(Exit))
  assert_eq(resolve_builtin_method("表视图", "length"), Some(ArrayViewLength))
  assert_eq(resolve_builtin_method("数值", "to_float"), Some(ToFloat))
  assert_eq(resolve_builtin_method("不存在", "方法"), None)
  for entry in builtin_function_entries() {
    assert_true(entry.source.length() > 0)
    assert_true(entry.purpose.length() > 0)
  }
  for entry in builtin_primitive_entries() {
    assert_true(entry.source.length() > 0)
    assert_true(entry.purpose.length() > 0)
  }
  for entry in builtin_type_entries() {
    assert_true(entry.moonbit_name.length() > 0)
  }
  for entry in builtin_constructor_entries() {
    assert_true(entry.source.length() > 0)
  }
}
