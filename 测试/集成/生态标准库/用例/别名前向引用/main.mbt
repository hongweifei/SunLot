priv struct WinExtra {
  x : Int32
}

priv struct Loop {
  extra : Plat
}

type Plat = WinExtra

fn main {
  let l = Loop::{ extra: { x: 7 } }
  println(l.extra.x)
}
