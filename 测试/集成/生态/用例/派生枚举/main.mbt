#derive(Show, Debug, Hash, Default)
enum Shape {
  Empty
  Other
}

#derive(Show, Default)
enum Payload {
  Circle(Int32)
  Nothing
}

fn main {
  println(Shape::Empty.to_string())
  println(Shape::Other.to_string())
  println(Shape::default().hash())
  println(Payload::Circle(3).to_string())
  println(Payload::default().to_string())
}
