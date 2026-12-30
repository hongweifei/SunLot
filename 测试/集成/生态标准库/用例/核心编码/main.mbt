fn main {
  let bytes = b"h\xc3\xa9llo"
  let text = @utf8.decode(bytes) catch { _ => "bad" }
  println(text)
  println(text.length())
  let back = @utf8.encode(text)
  println(back.length())
  let again = @utf8.decode(back) catch { _ => "bad" }
  println(again)
  let lossy = @utf8.decode_lossy(b"a\xffb")
  println(lossy.length())
  let bom = @utf8.decode_lossy(b"\xef\xbb\xbfok")
  println(bom.length())
}
