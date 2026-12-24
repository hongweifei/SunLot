fn main {
  let b = @meta.Box(7)
  println(b.get())
  println(@meta.sum(1, z=2))
  println(@meta.sum(1, y=4))
  println(@meta.sum(1, y=4, z=3))
  println(@meta.sum(1))
}
