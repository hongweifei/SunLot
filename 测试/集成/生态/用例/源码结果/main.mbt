fn main {
  match @result.ok(5) {
    Ok(value) => println(value)
    Err(_) => println(0)
  }
}
