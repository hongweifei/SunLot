///|
/// 内建目录覆盖测试：从目录派生 297 项核心清单，验证功能族归属、
/// 降级方式明确且未知名称被拒绝；测试不再维护独立名称清单。

test "内建目录核心清单功能族分类与完整覆盖" {
  let listed : Array[@catalog.BuiltinSpec] = []
  for spec in @catalog.builtin_specs() {
    if spec.listed {
      listed.push(spec)
    }
  }
  assert_eq(listed.length(), 297)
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
  for spec in listed {
    if seen.get(spec.name) is Some(_) {
      fail("内建名重复：" + spec.name)
    }
    seen[spec.name] = true
    match @catalog.builtin_family_of(spec.name) {
      Some(family) => {
        let family_name = @catalog.builtin_family_name(family)
        match spec.family {
          Some(expected_family) =>
            if family_name != @catalog.builtin_family_name(expected_family) {
              fail(
                "内建名 " + spec.name + " 功能族不一致：" + family_name,
              )
            }
          None => fail("内建名缺少功能族：" + spec.name)
        }
        let lowered = @catalog.builtin_lowering(spec.name)
        if lowered.length() == 0 || lowered == "未知内建名" {
          fail("内建名 " + spec.name + " 缺少降级方式")
        }
        let old = match family_counts.get(family_name) {
          Some(value) => value
          None => 0
        }
        family_counts[family_name] = old + 1
      }
      None => fail("内建名未分类：" + spec.name)
    }
  }
  assert_eq(seen.length(), 297)
  assert_eq(family_counts.length(), 10)
  for item in expected_counts {
    match family_counts.get(item.0) {
      Some(actual) =>
        if actual != item.1 {
          fail(
            "功能族「" + item.0 + "」条目数期望 " + item.1.to_string() +
            "，实际 " + actual.to_string(),
          )
        }
      None => fail("缺少功能族：" + item.0)
    }
  }
}

test "未知内建名被拒绝且各功能族降级方式非空" {
  assert_true(@catalog.builtin_family_of("%unknown_builtin") is None)
  assert_eq(@catalog.builtin_lowering("%unknown_builtin"), "未知内建名")
  let samples : Array[String] = [
    "%panic", "%i32_add", "%u64.mul", "%f64_sqrt", "%string_length",
    "%bytes_make", "%array.length", "%fixedarray.make", "%arrayview.length",
    "%v128.v128_load",
  ]
  for name in samples {
    match @catalog.builtin_family_of(name) {
      Some(_) => {
        let lowering = @catalog.builtin_lowering(name)
        assert_true(lowering != "未知内建名")
        assert_true(lowering.length() > 0)
      }
      None => fail("代表内建名未分类：" + name)
    }
  }
}
