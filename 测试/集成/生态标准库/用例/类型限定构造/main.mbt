priv struct Box(Array[Int32])

fn Box::size(self : Box) -> Int {
  self.0.length()
}

fn main {
  let b = Box::Box([10, 20, 30])
  println(b.size())
  println(Box::Box([7]).size())
}
