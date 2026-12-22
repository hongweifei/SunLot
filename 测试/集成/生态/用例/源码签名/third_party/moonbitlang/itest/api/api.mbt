pub fn add(x : Int32, y~ : Int32) -> Int32 {
  x + y
}

pub fn opt(x : Int32, z? : Int32) -> Int32 {
  match z {
    Some(value) => x + value
    None => x
  }
}

pub fn with_default(x : Int32, y~ : Int32 = 5) -> Int32 {
  x + y
}

pub fn checked(x : Int32) -> Int32 raise {
  if x > 0 {
    x
  } else {
    raise Failure("bad")
  }
}
