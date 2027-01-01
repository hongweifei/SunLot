fn flag(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

fn main {
  println(Float::sqrt(16.0).to_int())
  println(Float::pow(2.0, 10.0).to_int())
  println(Float::abs(-4.5).to_int())
  println(Float::signum(-4.5).to_int())
  println(Float::min(1.5, 2.5))
  println(Float::max(1.5, 2.5))
  println(Float::clamp(3.5, min=0.0, max=1.0))
  println(flag(Float::is_finite(3.0)))
  println(Float::mod(3.5, 2.0))
  println(Float::compare(1.5, 2.5))
  println(Float::neg(2.5))
  println(Float::to_string(2.5))
  println(Float::from_uint(7U).to_int())
  let zero : Float = 0.0
  let one : Float = 1.0
  println(flag(Float::is_nan(zero / zero)))
  println(flag(Float::is_inf(one / zero)))
  println(flag(Float::is_pos_inf(one / zero)))
  println(flag(Float::is_neg_inf(-one / zero)))
}
