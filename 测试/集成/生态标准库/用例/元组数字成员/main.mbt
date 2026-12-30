priv struct Wrapper(Array[Int32])

#alias("_[_]")
fn Wrapper::at(self : Wrapper, i : Int32) -> Int32 {
  self.0[i]
}

fn main {
  let pair = (7, "文本")
  println(pair.0)
  println(pair.1)
  let triple = ((1, 2), 3)
  println(triple.0.1)
  let w = Wrapper([5, 6])
  println(w[1])
  println(w.0[0])
}
