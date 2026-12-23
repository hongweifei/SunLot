fn main {
  let p = @shape.make(4)
  println(p.0)
  println(p.1)
  println(@shape.sum(p))
  println(p.get_x())
  let n = @shape.make_named(5, 6)
  println(n.x)
  println(@shape.sum_named(n))
  let q : @shape.Named = @shape.Named::{ x: 9, y: 8 }
  println(@shape.sum_named(q))
  let k : @shape.Kind = @shape.Dot(7)
  match k {
    @shape.Dot(value) => println(value)
    _ => println(0)
  }
  println(@shape.origin.0)
  println(@shape.origin.1)
}
