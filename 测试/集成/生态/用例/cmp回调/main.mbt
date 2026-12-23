fn main {
  println(@cmp.maximum_by_key(1, -2, Int32::abs))
  println(@cmp.maximum_by_key(-2, 1, Int32::abs))
  println(@cmp.minimum_by_key(1, -2, Int32::abs))
  println(@cmp.minimum_by_key(-2, 2, Int32::abs))
}
