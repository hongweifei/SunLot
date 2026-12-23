// SunLot 语义层 · 职责：内建目录规则完整性、错误效应与可常量性测试。

///|
/// 由内建目录派生规则覆盖测试：校验名称唯一、元数据完整、查询一致与关键标记。

test "内建目录规则逐项登记且查询一致" {
  let specs = @catalog.builtin_specs()
  let seen : Map[String, Bool] = Map([])
  for spec in specs {
    if seen.get(spec.name) is Some(_) {
      fail("内建目录名称重复：" + spec.name)
    }
    seen[spec.name] = true
    if spec.source.length() == 0 {
      fail("内建条目缺少来源：" + spec.name)
    }
    if spec.params.length() == 0 || spec.result.length() == 0 {
      fail("内建条目缺少参数或返回类型：" + spec.name)
    }
    if spec.purpose.length() == 0 {
      fail("内建条目缺少用途说明：" + spec.name)
    }
    if spec.lowering.length() == 0 {
      fail("内建条目缺少降级方式：" + spec.name)
    }
    match lookup_builtin_type_rule(spec.name) {
      Some(rule) => {
        assert_eq(rule.name, spec.name)
        assert_eq(rule.params, spec.params)
        assert_eq(rule.result, spec.result)
        assert_eq(rule.error_effect, spec.error_effect)
        assert_eq(rule.constant, spec.constant)
      }
      None => fail("缺少内建原语规则：" + spec.name)
    }
  }
  assert_eq(builtin_type_rules().length(), specs.length())
  assert_eq(seen.length(), specs.length())
  match lookup_builtin_type_rule("%panic") {
    Some(rule) => {
      assert_eq(rule.error_effect, true)
      assert_eq(rule.constant, false)
    }
    None => abort("缺少 %panic 规则")
  }
  match lookup_builtin_type_rule("%i32_add") {
    Some(rule) => {
      assert_eq(rule.params, "整数, 整数")
      assert_eq(rule.result, "整数")
      assert_eq(rule.error_effect, false)
      assert_eq(rule.constant, true)
    }
    None => abort("缺少 %i32_add 规则")
  }
  match lookup_builtin_type_rule("%i32_div") {
    Some(rule) => {
      assert_eq(rule.error_effect, true)
      assert_eq(rule.constant, false)
    }
    None => abort("缺少 %i32_div 规则")
  }
  match lookup_builtin_type_rule("%array.get") {
    Some(rule) => {
      assert_eq(rule.error_effect, true)
      assert_eq(rule.constant, false)
    }
    None => abort("缺少 %array.get 规则")
  }
  match lookup_builtin_type_rule("assert_true") {
    Some(rule) => {
      assert_eq(rule.error_effect, true)
      assert_eq(rule.constant, false)
    }
    None => abort("缺少 assert_true 规则")
  }
}

test "未知内建名查询返回空" {
  assert_true(lookup_builtin_type_rule("%unknown_builtin") is None)
  assert_true(@catalog.lookup_builtin_spec("%unknown_builtin") is None)
}
