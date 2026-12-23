fn bit(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

fn main {
  let a = @cmp.Reverse(1)
  let b = @cmp.Reverse(2)
  println(bit(a == b))
  println(bit(a < b))
  println(bit(a > b))
  println(a.compare(b))
  println(bit(a.equal(b)))
  let x = @cmp.Included(3)
  let y = @cmp.Included(5)
  println(bit(x == y))
  println(bit(x.equal(y)))
  match x {
    @cmp.Included(v) => println(v)
    _ => println(0)
  }
}
