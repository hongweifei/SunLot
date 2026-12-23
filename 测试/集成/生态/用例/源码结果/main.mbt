fn main {
  match Ok(5) {
    Ok(value) => println(value)
    Err(_) => println(0)
  }
}
