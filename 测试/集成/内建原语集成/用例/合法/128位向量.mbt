fn 向量原样(向量 : V128) -> V128 {
  向量
}

let 全局向量 : V128 = V128::make(11L, 22L)

fn main {
  let value : V128 = V128::splat(0)
  let result = 向量原样(value)
  ignore(result)
  ignore(全局向量)
}
