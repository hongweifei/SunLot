fn main {
  println(@api.add(1, y=2))
  println(@api.opt(1, z=2))
  println(@api.opt(1))
  println(@api.with_default(1, y=7))
  let ok = try @api.checked(3) catch {
    _ => 0
  }
  println(ok)
}
