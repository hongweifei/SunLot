fn main {
  let values = [1, 2, 3]
  println(values[0])
  println(values.length())
  let fixed : FixedArray[Int32] = FixedArray::make(3, 1)
  println(fixed.length())
}
