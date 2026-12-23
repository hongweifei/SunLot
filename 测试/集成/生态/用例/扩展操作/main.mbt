enum Ctx {
  Root
  Key(Ctx, mut key~ : String)
}

fn rename(c : Ctx) -> Ctx {
  guard! Ctx::Key(c, key="") is (Key(_) as target)
  target.key = "新键"
  target
}

enum Left {
  Same(Int32)
}

enum Right {
  Same(String)
}

fn pick_right(r : Right) -> String {
  match r {
    Same(s) => s
  }
}

struct Handler {
  f : (Int32) -> Int32
}

fn inc(x : Int32) -> Int32 {
  x + 1
}

fn main {
  let c = rename(Ctx::Key(Root, key="旧键"))
  match c {
    Key(_, key~) => println(key)
    Root => println("根")
  }
  let h : Handler = { f: inc }
  println((h.f)(41))
  let m : Map[String, Int32] = { "a": 1, "b": 2 }
  let mut sum = 0
  for k, v in m {
    sum = sum + v
  }
  println(sum)
  let xs : FixedArray[Int32] = []
  println(xs.length())
  let a : Array[Int32] = Array(capacity=2)
  a.push(1)
  a.push(2)
  println(a.length())
  let m2 : Map[String, Int32] = Map([], capacity=2)
  m2["z"] = 9
  println(m2["z"])
  let r : Right = Same("右")
  println(pick_right(r))
}
