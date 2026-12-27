struct Box[T] {
  value : T
}

struct Nested[T](Box[T], Int32)

struct NestedRecord[T] {
  inner : Box[T]
  count : Int32
}

enum Choice[T] {
  Empty
  One(T)
}

enum Maybe[T] {
  Nothing
  Just(T)
}

fn choose() -> Choice[Int32] {
  Empty
}

fn main {
  let b = Box::{ value: 3 }
  println(b.value)
  let n : Nested[Int32] = Nested(Box::{ value: 7 }, 1)
  println(n.0.value + n.1)
  let m = choose()
  match m {
    Empty => println(1)
    One(x) => println(x)
  }
  let q : Maybe[Int32] = Nothing
  match q {
    Nothing => println(2)
    Just(x) => println(x)
  }
  let r : NestedRecord[Int32] = NestedRecord::{ inner: Box::{ value: 7 }, count: 1 }
  println(r.inner.value + r.count)
}
