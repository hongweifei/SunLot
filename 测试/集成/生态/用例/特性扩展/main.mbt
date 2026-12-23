fn main {
  let xs = [1, 2, 3]
  let doubled = [for x in xs => x * 2]
  let spread = [0, ..doubled, 8]
  let filtered = [for x in xs if x > 1 => x + 1]
  println(doubled.length())
  println(spread.length())
  println(spread[1])
  println(filtered.length())
  let m : Map[String, Int32] = { "a": 1, "b": 2 }
  let pairs = [for k, v in m => v + 1]
  let keys = [for k, v in m => k.length()]
  println(pairs.length())
  println(keys.length())
  let ok = "abc" =~ re"^[a-z]+$"
  let bad = "ab1" =~ re"^[a-z]+$"
  let digits = "2026" =~ re"^[0-9]+$"
  if ok { println(1) } else { println(0) }
  if bad { println(1) } else { println(0) }
  if digits { println(1) } else { println(0) }
}
