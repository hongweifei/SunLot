pub struct Point(Int32, Int32)

pub struct Named {
  x : Int32
  y : Int32
}

pub enum Kind {
  Dot(Int32)
  Pair(Int32, Int32)
  Empty
}

pub fn make(x : Int32) -> Point {
  Point(x, x + 1)
}

pub fn make_named(x : Int32, y : Int32) -> Named {
  Named::{ x: x, y: y }
}

pub fn sum(p : Point) -> Int32 {
  p.0 + p.1
}

pub fn sum_named(n : Named) -> Int32 {
  n.x + n.y
}

pub let origin : Point = Point(0, 0)

pub impl Point with fn get_x(self) -> Int32 {
  self.0
}
