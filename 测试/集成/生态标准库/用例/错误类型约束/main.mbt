fn[T : Error] ignore_error(_e : T) -> Int32 {
  1
}

fn main {
  let e = Failure("boom")
  println(ignore_error(e))
}
