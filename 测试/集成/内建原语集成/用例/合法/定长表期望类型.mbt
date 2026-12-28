struct Holder {
  limbs : FixedArray[UInt64]
  sign : Int32
  len : Int32
}

fn expect_fixed(xs : FixedArray[UInt64]) -> UInt64 {
  xs[1]
}

fn make_fixed() -> FixedArray[UInt64] {
  [5UL, 6UL]
}

fn make_holder(n : UInt64) -> Holder {
  { limbs: [n], sign: 1, len: 1 }
}

fn main {
  let xs : FixedArray[UInt64] = [1UL, 2UL]
  println(xs[0].to_int64())
  println(xs[1].to_int64())
  println(expect_fixed([3UL, 4UL]).to_int64())
  let made = make_fixed()
  println(made[1].to_int64())
  let holder = make_holder(9UL)
  println(holder.limbs[0].to_int64())
  println(holder.len)
}
