fn flag(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

fn main {
  let top : Byte = @byte.MAX_VALUE
  let low : Byte = @byte.MIN_VALUE
  println(top.to_int())
  println(low.to_int())
  let mid : Byte = b'\x7F'
  println(mid.to_int())
  println(flag(top == @byte.MAX_VALUE))
  println(flag(low == @byte.MIN_VALUE))
  println(flag(top > low))
  println(@byte.MAX_VALUE.to_int())
  println(@byte.MIN_VALUE.to_int())
}
