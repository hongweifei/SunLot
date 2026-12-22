fn main {
  let values = [1, 2, 3, 4]
  let view : ArrayView[Int32] = values[1:3]
  println(view.length())
}
