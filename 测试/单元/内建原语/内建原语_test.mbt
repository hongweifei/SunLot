///|
/// 内建原语对照表完整性测试：验证 `docs/一致性验证.md` 的 297 项内建名
/// 完整覆盖、功能族归属正确、降级方式明确且未知名称被拒绝。

test "297 项内建名功能族分类与完整覆盖" {
  let entries = 内置名称清单()
  assert_eq(entries.length(), 297)
  let seen : Map[String, Bool] = Map([])
  let family_counts : Map[String, Int] = Map([])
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
  for entry in entries {
    let (name, expected_family) = entry
    if seen.get(name) is Some(_) {
      fail("内建名重复：" + name)
    }
    seen[name] = true
    match @biface.builtin_family_of(name) {
      Some(family) => {
        let family_name = @biface.builtin_family_name(family)
        if family_name != expected_family {
          fail(
            "内建名 " + name + " 功能族期望「" + expected_family +
            "」，实际「" + family_name + "」",
          )
        }
        let lowered = @biface.builtin_lowering(name)
        if lowered.length() == 0 || lowered == "未知内建名" {
          fail("内建名 " + name + " 缺少降级方式")
        }
        let old = match family_counts.get(family_name) {
          Some(value) => value
          None => 0
        }
        family_counts[family_name] = old + 1
      }
      None => fail("内建名未分类：" + name)
    }
  }
  assert_eq(seen.length(), 297)
  assert_eq(family_counts.length(), 10)
  for entry in expected_counts {
    let (family_name, expected) = entry
    match family_counts.get(family_name) {
      Some(actual) =>
        if actual != expected {
          fail(
            "功能族「" + family_name + "」条目数期望 " + expected.to_string() +
            "，实际 " + actual.to_string(),
          )
        }
      None => fail("缺少功能族：" + family_name)
    }
  }
}

test "未知内建名被拒绝且各功能族降级方式非空" {
  assert_true(@biface.builtin_family_of("%unknown_builtin") is None)
  assert_eq(@biface.builtin_lowering("%unknown_builtin"), "未知内建名")
  let samples : Array[String] = [
    "%panic", "%i32_add", "%u64_mul", "%f64_sqrt", "%string_length",
    "%bytes_make", "%array.length", "%fixedarray.make", "%arrayview.length",
    "%v128.v128_load",
  ]
  for name in samples {
    match @biface.builtin_family_of(name) {
      Some(_) => {
        let lowering = @biface.builtin_lowering(name)
        assert_true(lowering != "未知内建名")
        assert_true(lowering.length() > 0)
      }
      None => fail("代表内建名未分类：" + name)
    }
  }
}
