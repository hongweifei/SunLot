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
  match bytes {
    [u16le(a), i16le(b), u32le(c), i32le(d), .. tail] => {
      println(a.to_int())
      println(b.to_string())
      println(c.to_int())
      println(d.to_string())
      println(tail.length())
    }
    _ => println(-4)
  }
  match bytes {
    [u64le(e), i64le(f), ..] => {
      println(e.to_string())
      println(f.to_string())
    }
    _ => println(-5)
  }
}
