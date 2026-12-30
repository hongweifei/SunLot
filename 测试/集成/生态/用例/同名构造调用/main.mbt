struct Queue {
  kind : Int
}

fn Queue::Queue(kind~ : Int) -> Queue {
  { kind, }
}

fn main {
  let q : @queue.Queue = Queue()
  println(q.n)
  let own = Queue(kind=7)
  println(own.kind)
}
