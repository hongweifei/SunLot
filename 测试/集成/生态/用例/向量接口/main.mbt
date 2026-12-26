fn low_half(v : V128) -> UInt64 = "%v128.lo"
fn high_half(v : V128) -> UInt64 = "%v128.hi"

fn main {
  let v : V128 = @simd.i8x16_splat(2)
  let u : UInt32 = @simd.i8x16_extract_lane_u(v, 0)
  let f : Float = 1.5
  let bits : UInt32 = f.reinterpret_as_uint()
  let bits64 : UInt64 = f.to_double().reinterpret_as_uint64()
  let nf : Float = f.neg()
  let neg_bits : UInt32 = nf.reinterpret_as_uint()
  let fs : V128 = @simd.f32x4_splat(1.5)
  let fsn : V128 = @simd.f32x4_neg(fs)
  let lane : Float = @simd.f32x4_extract_lane(fsn, 0)
  let lane_bits : UInt32 = lane.reinterpret_as_uint()
  let seven : V128 = @simd.i64x2_splat(7UL)
  let w : UInt64 = @simd.i64x2_extract_lane(seven, 1)
  let mk = V128::make
  let made : V128 = mk(3L, 4L)
  println(u)
  println(bits)
  println(bits64)
  println(neg_bits)
  println(lane_bits)
  println(w)
  println(low_half(made))
  println(high_half(made))
}
