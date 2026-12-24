fn main {
  let text = "  a,b,c  "
  let trimmed = text.trim()
  println(trimmed.to_owned())
  println(trimmed.split(",").to_array().length())
  let parts = trimmed.split(",").to_array()
  println(parts[0].to_owned())
  println(parts[2].to_owned())
  println("  xy  ".trim(chars=" ").to_owned())
  println("prefix-body".strip_prefix("prefix-").unwrap_or("none").to_owned())
  println("body-suffix".strip_suffix("-suffix").unwrap_or("none").to_owned())
  println("hello".strip_prefix("bad").unwrap_or("none").to_owned())
  println("hello".replace(old="l", new="L"))
  println("hello".replace_all(old="l", new="L"))
  println("abcdef".substring(start=1, end=4))
  if "abc".contains("b") { println(1) } else { println(0) }
  println("abc".find("c").unwrap_or(-1))
  println("abc".find("z").unwrap_or(-1))
  let a = try @string.parse_int("42") catch { _ => -1 }
  let b = try @string.parse_int("0xff", radix=16) catch { _ => -1 }
  let c = try @string.parse_int("1_000") catch { _ => -1 }
  let bad = try @string.parse_int("x") catch { _ => -7 }
  let over = try @string.parse_int("999999999999999999999") catch { _ => -8 }
  println(a)
  println(b)
  println(c)
  println(bad)
  println(over)
  let bt = try @string.parse_bool("true") catch { _ => false }
  let bf = try @string.parse_bool("0") catch { _ => true }
  if bt { println(1) } else { println(0) }
  if bf { println(1) } else { println(0) }
  let d1 = try @string.parse_double("3.5") catch { _ => 0.0 }
  let d2 = try @string.parse_double("1e2") catch { _ => 0.0 }
  let d3 = try @string.parse_double("bad") catch { _ => -1.0 }
  println(d1.to_int())
  println(d2.to_int())
  println(d3.to_int())
  let i64 = try @string.parse_int64("9223372036854775807") catch { _ => 0L }
  let u32 = try @string.parse_uint("4294967295") catch { _ => 0U }
  let u64 = try @string.parse_uint64("18446744073709551615") catch { _ => 0UL }
  println(i64)
  println(u32)
  if u64 > 0UL { println(99) } else { println(0) }
  if "Hello".starts_with("He") { println(1) } else { println(0) }
  if "Hello".ends_with("lo") { println(1) } else { println(0) }
}
