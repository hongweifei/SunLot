fn main {
  @builtin.eprintln("诊断输出")
  println(@builtin.not(false))
  println(@builtin.compare("a", "b"))
}
