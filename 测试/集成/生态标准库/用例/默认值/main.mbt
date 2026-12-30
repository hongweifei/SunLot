fn main {
  let s : String = Default::default()
  println(s.length())
  let b : Bytes = Default::default()
  println(b.length())
  let a : Array[Int32] = Default::default()
  println(a.length())
  let m : Map[Int32, Int32] = Default::default()
  println(m.length())
}
