fn main {
  let bytes = b"\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x0d\x0e\x0f\x10rest"
  match bytes {
    [v128le(block), .. tail] => {
      ignore(block)
      println(tail.length())
    }
    _ => println(-1)
  }
  match bytes {
    [u8(head), .. tail] => {
      println(head.to_int())
      println(tail.length())
    }
    _ => println(-3)
  }
}
