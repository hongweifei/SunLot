#derive(Show, Debug, Eq, Compare, Hash, Default)
struct Point {
  x : Int32
  y : Int32
}

fn main {
  let p = Point::{ x: 1, y: 2 }
  let q = Point::{ x: 1, y: 2 }
  println(p.to_string())
  println(p.equal(q))
  println(p.compare(q))
  println(p.hash())
  println(Point::default().to_string())
}
