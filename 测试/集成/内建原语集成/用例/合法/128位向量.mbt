fn low(v : V128) -> UInt64 = "%v128.lo"
fn high(v : V128) -> UInt64 = "%v128.hi"
fn 向量原样(向量 : V128) -> V128 {
  向量
}
let 全局向量 : V128 = V128::make(11L, 22L)
fn main {
  let value : V128 = V128::splat(0)
  let result = 向量原样(value)
  let mk = V128::make
  let splat = V128::splat
  let made : V128 = mk(3L, 4L)
  let wide : V128 = splat(1.5)
  println(low(made))
  println(high(made))
  println(low(wide))
  println(high(wide))
  ignore(result)
  ignore(全局向量)
}
