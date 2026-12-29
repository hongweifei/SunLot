#derive(Debug)
struct Inner {
  label : String
  count : Int32
}

#derive(Debug)
struct Outer {
  inner : Inner
  marker : Int32
}

#derive(Debug)
struct Box[T](T)

#derive(Debug)
struct NamedBox {
  inner : Inner
  boxed : Box[Int32]
}

#derive(Debug)
enum Shape {
  Empty
  Circle(Int32)
  Rect(width~ : Int32, height~ : Int32)
  Labeled(name~ : String, count~ : Int32)
}

#derive(Debug)
enum Choice[T] {
  Wrap(T)
  Both(T, T)
}

#derive(Debug)
struct Flag {
  on : Bool
  off : Bool
}

#derive(Debug)
struct Holder[T] {
  item : T
}

fn main {
  let inner = Inner::{ label: "unit", count: 2 }
  let outer = Outer::{ inner: inner, marker: 5 }
  @debug.debug(inner)
  println(@debug.to_string(outer))
  let b = Box(7)
  @debug.debug(b)
  println(@debug.to_string(b))
  let named = NamedBox::{
    inner: Inner::{ label: "nested", count: 3 },
    boxed: Box(42),
  }
  println(@debug.to_string(named))
  println(@debug.to_string(Shape::Circle(3)))
  @debug.debug(Shape::Rect(width=4, height=5))
  println(@debug.to_string(Shape::Labeled(name="r", count=6)))
  println(@debug.to_string(Shape::Empty))
  let some : Choice[Int32] = Choice::Wrap(9)
  let pair : Choice[Int32] = Choice::Both(10, 20)
  println(@debug.to_string(some))
  @debug.debug(pair)
  let flag = Flag::{ on: true, off: false }
  @debug.debug(flag)
  let holder : Holder[Int32] = { item: 7 }
  println(@debug.to_string(holder))
  @debug.debug(Some(9))
  println(@debug.to_string([1, 2]))
}
