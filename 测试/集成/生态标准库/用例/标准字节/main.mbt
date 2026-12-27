fn main {
  let fixed : FixedArray[Byte] = FixedArray::make(3, b'\x41')
  let a = Bytes::from_array(fixed)
  println(a.length())
  println(a[0].to_int())
  let dynamic : Array[Byte] = [b'\x42', b'\x43']
  let b = Bytes::from_array(dynamic)
  println(b.length())
  println(b[1].to_int())
}
