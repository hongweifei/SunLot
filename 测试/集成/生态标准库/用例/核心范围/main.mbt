fn 可选值(value : Int32?) -> Int32 {
  match value {
    Some(number) => number
    None => -1
  }
}

fn main {
  for i in @range.iter(start=0, end=3) {
    println(i)
  }
  let 升 = @range.iter(start=0, end=10, step=3).to_array()
  println(升.length())
  println(升[0])
  println(升[3])
  let 降 = @range.iter(start=10, end=0, step=-3).to_array()
  println(降.length())
  println(降[0])
  println(降[3])
  let 含尾 = @range.iter(start=0, end=5, inclusive=true).to_array()
  println(含尾.length())
  println(含尾[5])
  let 空 = @range.iter(start=0, end=0).to_array()
  println(空.length())
  let 迭代 = @range.iter(start=7, end=9)
  println(可选值(迭代.next()))
  println(可选值(迭代.next()))
  println(可选值(迭代.next()))
}
