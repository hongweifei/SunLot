#derive(Eq, Compare, Hash, Show)
struct Box[T](T)

#derive(Eq, Compare, Hash, Show)
enum Choice[T] {
  One(T)
  Two(T)
  Empty
}

fn main {
  let a = Box(1)
  let b = Box(2)
  println(a.equal(b))
  println(a.compare(b))
  let c : Choice[Int32] = One(5)
  let d : Choice[Int32] = One(7)
  println(c.equal(d))
  println(c.compare(d))
  println(c.to_string())
}
