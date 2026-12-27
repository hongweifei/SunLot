fn main {
  let flag = true
  let letter = '甲'
  if !flag || letter != '甲' {
    panic()
  }
  println(flag.to_string())
  println(false.to_string())
}
