trait Show {
  fn to_string(Self) -> String
}

struct Point {
  x : Int32
  y : Int32
}

impl Show for Point with fn to_string(self : Point) -> String {
  "点"
}

fn main {
  let p = Point::{ x: 1, y: 2 }
  println(p.to_string())
}
