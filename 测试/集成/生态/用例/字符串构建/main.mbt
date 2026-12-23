fn main {
  let builder = StringBuilder()
  builder.write_string("Moon")
  builder.write_char('!')
  builder.write_string("Bit")
  println(builder.to_string())
  println(builder.is_empty())
  builder.reset()
  println(builder.is_empty())
}
