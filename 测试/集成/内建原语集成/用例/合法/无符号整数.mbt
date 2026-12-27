priv struct UInt64MulWide {
  lo : UInt64
  hi : UInt64
}

fn uint64_mul_wide(a : UInt64, b : UInt64) -> UInt64MulWide = "%u64.mul_wide"

fn main {
  let value : UInt32 = 3
  println(value)
  let max : UInt64 = 0xFFFF_FFFF_FFFF_FFFFUL
  println(max.mul_hi(max))
  println(0x1_0000_0000UL.mul_hi(0x1_0000_0000UL))
  println(UInt64::mul_hi(max, max))
  let product = uint64_mul_wide(max, max)
  println(product.lo)
  println(product.hi)
  let low_product = uint64_mul_wide(0x1_0000_0000UL, 0x1_0000_0000UL)
  println(low_product.lo)
  println(low_product.hi)
}
