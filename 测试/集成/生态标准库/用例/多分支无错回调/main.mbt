suberror E {
  Boom
}

fn f(ok : Bool) -> Option[Int32] raise E {
  guard ok else { raise Boom }
  Some(7)
}

fn main {
  try f(true) catch {
    Boom => println(0)
  } noraise {
    None => println(-1)
    Some(v) => println(v)
  }
  try f(false) catch {
    Boom => println(99)
  } noraise {
    None => println(-1)
    Some(v) => println(v)
  }
}
