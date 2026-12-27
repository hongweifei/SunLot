fn main {
  let x : @ref.Ref[Int] = @ref.Ref(42)
  x.val = 99
  println(x.val)
  let y = @ref.Ref("文本")
  println(y.val)
}
