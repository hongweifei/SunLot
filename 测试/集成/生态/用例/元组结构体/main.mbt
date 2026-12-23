struct Pair(Int32, Int32)
struct Box[T](T)

fn main {
  let p = Pair(1, 2)
  println(p.0)
  println(p.1)
  let b = Box(41)
  println(b.0 + 1)
}
