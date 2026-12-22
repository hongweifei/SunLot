fn main {
  let bad = try @api.checked(0 - 1) catch {
    _ => 0
  }
  println(bad)
}
