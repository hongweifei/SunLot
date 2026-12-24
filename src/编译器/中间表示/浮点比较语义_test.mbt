/// 浮点比较谓词的 IEEE-754 语义单元测试。

/// 构造未定值（NaN）：零除零。
fn 未定值() -> Double {
  let 零 = 0.0
  零 / 零
}

/// 构造正无穷：一除零。
fn 正无穷值() -> Double {
  let 零 = 0.0
  1.0 / 零
}

test "浮点语义：NaN 与有序/无序谓词" {
  let nan = 未定值()
  assert_true(nan.is_nan())
  // 有序谓词遇 NaN 一律为假。
  assert_false(float_pred_holds(PEqual, nan, nan))
  assert_false(float_pred_holds(PEqual, nan, 1.0))
  assert_false(float_pred_holds(PEqual, 1.0, nan))
  assert_false(float_pred_holds(PLess, nan, 1.0))
  assert_false(float_pred_holds(PLessEqual, nan, 1.0))
  assert_false(float_pred_holds(PGreater, nan, 1.0))
  assert_false(float_pred_holds(PGreaterEqual, nan, 1.0))
  // 不等于是无序谓词：NaN 与任何值（含自身）都不相等。
  assert_true(float_pred_holds(PNotEqual, nan, nan))
  assert_true(float_pred_holds(PNotEqual, nan, 1.0))
  assert_true(float_pred_holds(PNotEqual, 1.0, nan))
}

test "浮点语义：正负零相等且互不小于" {
  let 正零 = 0.0
  let 负零 = 正零 * (-1.0)
  assert_true(负零 == 正零)
  assert_true(float_pred_holds(PEqual, 负零, 正零))
  assert_true(float_pred_holds(PEqual, 正零, 负零))
  assert_false(float_pred_holds(PNotEqual, 负零, 正零))
  assert_false(float_pred_holds(PLess, 负零, 正零))
  assert_false(float_pred_holds(PGreater, 负零, 正零))
  assert_true(float_pred_holds(PLessEqual, 负零, 正零))
  assert_true(float_pred_holds(PGreaterEqual, 负零, 正零))
}

test "浮点语义：有序数值的全谓词矩阵" {
  let 小 = 3.5
  let 大 = 4.5
  assert_true(float_pred_holds(PEqual, 小, 小))
  assert_false(float_pred_holds(PEqual, 小, 大))
  assert_false(float_pred_holds(PNotEqual, 小, 小))
  assert_true(float_pred_holds(PNotEqual, 小, 大))
  assert_true(float_pred_holds(PLess, 小, 大))
  assert_false(float_pred_holds(PLess, 大, 小))
  assert_true(float_pred_holds(PLessEqual, 小, 大))
  assert_true(float_pred_holds(PLessEqual, 小, 小))
  assert_false(float_pred_holds(PLessEqual, 大, 小))
  assert_true(float_pred_holds(PGreater, 大, 小))
  assert_false(float_pred_holds(PGreater, 小, 大))
  assert_true(float_pred_holds(PGreaterEqual, 大, 小))
  assert_true(float_pred_holds(PGreaterEqual, 小, 小))
  assert_false(float_pred_holds(PGreaterEqual, 小, 大))
}

test "浮点语义：无穷参与比较" {
  let 正无穷 = 正无穷值()
  let 负无穷 = 正无穷 * (-1.0)
  assert_true(float_pred_holds(PEqual, 正无穷, 正无穷))
  assert_true(float_pred_holds(PGreater, 正无穷, 1.0))
  assert_false(float_pred_holds(PLess, 正无穷, 1.0))
  assert_true(float_pred_holds(PLessEqual, 正无穷, 正无穷))
  assert_true(float_pred_holds(PLess, 负无穷, 正无穷))
  assert_true(float_pred_holds(PLessEqual, 负无穷, 正无穷))
}
