fn pick(x : Int) -> Int {
  let mask = 0xFFFF
  guard! x >= 0
  guard mask > x else { 0 }
  x
}

fn main {
  println(pick(5))
  println(pick(70000))
  fn local_add(value : Int) -> Int {
    value + 1
  }
  println(local_add(1))
}
