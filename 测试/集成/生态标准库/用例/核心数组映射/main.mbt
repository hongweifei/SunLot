fn flag(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

fn main {
  let xs = [3, 1, 4, 1, 5]
  println(xs.length())
  println(xs.rev().length())
  println(flag(xs.contains(5)))
  println(flag(xs.is_empty()))
  let ys = [1, 2, 3]
  println(ys.get(1).unwrap_or(-1))
  println(ys.map(x => x + 1).fold(init=0, (a, x) => a + x))
  println(ys.filter(x => x > 1).length())
  println(flag(ys.any(x => x > 2)))
  println(flag(ys.all(x => x > 0)))
  println(ys.foldi(init=0, (i, a, x) => a + i))
  println(ys.count_if(x => x > 1))
}
