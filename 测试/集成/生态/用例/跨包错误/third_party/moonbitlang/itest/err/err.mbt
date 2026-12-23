pub suberror Err {
  Bad(Int32)
}

pub fn checked(x : Int32) -> Int32 raise Err {
  if x > 0 {
    x
  } else {
    raise Bad(x)
  }
}
