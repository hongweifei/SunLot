#derive(Eq, Compare, Show)
struct Box[T](T)

fn main {
  let a = Box(Box(1))
  let b = Box(Box(2))
  let c = Box(Box(1))
  println(a.equal(c))
  println(a.equal(b))
  println(a.compare(b))
  println(a.to_string())
}
