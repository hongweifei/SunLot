priv struct Item {
  value : (Int32, Int32)
  prev : Int32?
}

priv struct Stack(Array[Item])

fn Stack::push(self : Stack, item : Item) -> Unit {
  self.0.push(item)
}

priv struct Stacks(Array[Stack])

#alias("_[_]")
fn Stacks::at(self : Stacks, i : Int32) -> Stack {
  self.0[i]
}

fn main {
  let stacks = Stacks([Stack([]), Stack([])])
  stacks[1].push({ value: (3, 4), prev: None })
  stacks[0].push({ value: (1, 2), prev: Some(0) })
  println(stacks[1].0.length())
  println(stacks[0].0.length())
}
