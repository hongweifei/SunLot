fn main {
  let cell : @lazy.Lazy[Int32] = @lazy.Lazy(fn() { 42 })
  println(cell.force())
  println(cell.force())
  let ready : @lazy.Lazy[Int32] = @lazy.Lazy::ready(7)
  println(ready.force())
  match cell.peek() {
    Some(value) => println(value)
    None => println(-1)
  }
  let pending : @lazy.Lazy[Int32] = @lazy.Lazy(fn() { 9 })
  match pending.peek() {
    Some(value) => println(value)
    None => println(-1)
  }
  println(pending.force())
}
