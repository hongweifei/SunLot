fn main {
  let 无符号 = @range.iter(start=1U, end=6U, step=2U).to_array()
  println(无符号.length())
  println(无符号[2].to_int())
  let 长整数 = @range.iter(start=0L, end=5L, step=2L).to_array()
  println(长整数.length())
  println(长整数[2].to_int())
  let 小数 = @range.iter(start=0.0, end=1.0, step=0.25).to_array()
  println(小数.length())
  println(小数[2])
  let 含尾降 = @range.iter(start=5, end=0, step=-2, inclusive=true).to_array()
  println(含尾降.length())
  println(含尾降[2])
}
