fn main {
  fn go(n : Int32) -> Int32 {
    if n <= 0 {
      return 0
    }
    let step = () => go(n - 1)
    n + step()
  }
  let mut total = 0
  for value = 8 {
    if value <= 0 {
      break
    }
    total += 1
    continue value >> 1
  }
  let lines : Array[String] = []
  lines.push("alpha")
  lines.push("beta")
  let merged = ["head", ..lines, "tail"]
  println(go(4))
  println(total)
  println(merged.length())
  println(merged[1])
}
