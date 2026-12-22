/// 内建原语对照表分类与降级映射单元测试。

test "内建原语：功能族分类与降级映射" {
  match builtin_family_of("%i32_add") {
    Some(f) => assert_true(builtin_family_name(f) == "有符号32/64位整数")
    None => assert_true(false)
  }
  match builtin_family_of("%f64_sqrt") {
    Some(f) => assert_true(builtin_family_name(f) == "双精度浮点")
    None => assert_true(false)
  }
  match builtin_family_of("%string_length") {
    Some(f) => assert_true(builtin_family_name(f) == "字符串与字符串视图")
    None => assert_true(false)
  }
  assert_true(builtin_lowering("%panic") == "运行库_恐慌")
  assert_true(builtin_lowering("%string_length") == "运行库_文本长度")
  assert_true(builtin_lowering("%bytes_make") == "运行库_字节串新建")
  assert_true(builtin_lowering("%fixedarray.copy") == "运行库_定长数组复制")
  assert_true(builtin_lowering("%arrayview.start") == "运行库_视图持有缓冲")
  assert_true(builtin_lowering("%f64.to_string") == "运行库_浮点转文本")
  assert_true(builtin_lowering("%v128.v128_load") == "运行库_向量载入")
  assert_true(builtin_lowering("%bytes.equal") == "运行库_字节串相等")
}
