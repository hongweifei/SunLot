import {
  "moonbitlang/itest/供给" @supply,
}

pub using @supply { 求和 }

pub fn 两倍(值 : Int) -> Int {
  求和(值, 值)
}

pub fn 相减(左 : Int, 右 : Int) -> Int {
  @supply.差(左, 右)
}
