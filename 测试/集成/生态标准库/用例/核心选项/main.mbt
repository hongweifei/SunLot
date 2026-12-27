fn main {
  println(@option.some(7).unwrap_or(-1))
  let none : Int32? = @option.empty()
  println(none.unwrap_or(-1))
  match @option.some(9) {
    Some(value) => println(value)
    None => println(-1)
  }
  println(@option.when(true, fn() { 100 }).unwrap_or(-1))
  println(@option.when(false, fn() { 200 }).unwrap_or(-1))
  println(@option.unless(false, fn() { 11 }).unwrap_or(-1))
  println(@option.unless(true, fn() { 22 }).unwrap_or(-1))
}
