fn main {
  let a = try @api.checked(3) catch {
    _ => 0
  }
  let b = try @api.checked(0 - 1) catch {
    _ => 7
  }
  println(a)
  println(b)
}
