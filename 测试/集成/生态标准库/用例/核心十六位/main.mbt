fn flag(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

fn main {
  let top : Int16 = @int16.MAX_VALUE
  let low : Int16 = @int16.MIN_VALUE
  println(top.to_int())
  println(low.to_int())
  let a = @int16.Int16::from_int(7)
  let b = @int16.Int16::from_int(3)
  let c = @int16.Int16::from_int(-7)
  println(a.add(b).to_int())
  println(a.sub(b).to_int())
  println(a.mul(b).to_int())
  println(a.div(b).to_int())
  println(a.mod(b).to_int())
  println(c.neg().to_int())
  println(c.abs().to_int())
  println(a.land(b).to_int())
  println(a.lor(b).to_int())
  println(a.lxor(b).to_int())
  println(a.shl(2).to_int())
  println(a.shr(1).to_int())
  println(a.lnot().to_int())
  println(a.compare(b))
  println(a.compare(a))
  println(b.compare(a))
  println(a.ctz())
  println(a.clz())
  println(a.popcnt())
  println(a.max(b).to_int())
  println(a.min(b).to_int())
  println(a.clamp(min=b, max=b).to_int())
  println(a.to_int64())
  println(a.to_double().to_int())
  println(a.to_string())
  let same = @int16.Int16::from_int(7)
  println(flag(a.hash() == same.hash()))
  println(flag(a == same))
  println(flag(a < b))
  println(flag(b < a))
}
