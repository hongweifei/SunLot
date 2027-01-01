fn main {
  println(@cmp.maximum(3, 7))
  println(@cmp.minimum(3, 7))
  let result = @cmp.minmax(5, 2)
  println(result.0)
  println(result.1)
}
