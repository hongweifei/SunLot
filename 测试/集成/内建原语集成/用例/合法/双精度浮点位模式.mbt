fn main {
  let m : Map[String, Double] = { "a": 3.5, "b": -1250.25, "c": 0.125 }
  match m.get("a") {
    Some(x) => println(x.to_string())
    None => println("none")
  }
  match m.get("b") {
    Some(x) => println(x.to_string())
    None => println("none")
  }
  match m.get("c") {
    Some(x) => println(x.to_string())
    None => println("none")
  }
  let xs : Array[Double] = [3.5, -1250.25, 0.125]
  println(xs[0].to_string())
  println(xs[1].to_string())
  println(xs[2].to_string())
  let view : ArrayView[Double] = xs[0:3]
  println(view[0].to_string())
  println(view[1].to_string())
  println(view[2].to_string())
}
