fn main {
  let a = try @err.checked(4) catch {
    _ => 0
  }
  let b = try @err.checked(-2) catch {
    _ => 7
  }
  println(a)
  println(b)
}
