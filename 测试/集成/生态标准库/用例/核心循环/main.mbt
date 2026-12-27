fn main {
  let mut i = 0
  let found = while i < 3 {
    i = i + 1
    if i == 2 { break 20 }
  } nobreak { 10 }
  println(found)
  let mut j = 0
  let done = while j < 3 { j = j + 1 } nobreak { 7 }
  println(done)
  let bytes : Bytes = b"\xef\xbb\xbfok"
  let rest_len = if bytes is [.. b"\xef\xbb\xbf", .. rest] { rest.length() } else { -1 }
  println(rest_len)
}
