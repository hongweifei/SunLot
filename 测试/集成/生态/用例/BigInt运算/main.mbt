fn main {
  let a = 123456789012345678901234567890N
  let b = 987654321098765432109876543210N
  let sum = a + b
  let diff = b - a
  let prod = a * b
  println(sum.to_string())
  println(diff.to_string())
  println(prod.to_string())
  let cmp = a.compare(b)
  println(cmp)
  if cmp < 0 {
    println("小于")
  } else {
    println("不小于")
  }
}
