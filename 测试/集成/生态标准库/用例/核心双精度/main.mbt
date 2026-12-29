fn flag(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

fn main {
  let x = 3.7
  println(@double.round(x).to_int())
  println(@double.ceil(x).to_int())
  println(@double.floor(x).to_int())
  println(@double.trunc(x).to_int())
  println(@double.floor(-2.5).to_int())
  println(flag(@double.infinity > @double.max_value))
  println(flag(@double.neg_infinity < @double.min_value))
  println(flag(@double.max_value > 0.0))
  println(flag(@double.min_positive > 0.0))
  println(flag(@double.not_a_number != @double.not_a_number))
  println(@double.from_int(42).to_int())
  println(@double.abs(-4.5).to_int())
  println(@double.pow(2.0, 3.0).to_int())
  println(flag(@double.is_close(1.0, 1.0)))
  println(@double.round(-2.5).to_int())
  let f : @float.Float = 1.5
  println((f + (if x > 0.0 { -0.5 } else { 0.5 })).to_double().to_int())
  println((3.5 + (if x > 0.0 { 0.5 } else { -0.5 })).to_int())
}
