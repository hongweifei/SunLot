pub(all) enum Platform {
  Linux
  MacOS
  Windows
}

fn f(p : Platform) -> Int32 {
  match p {
    Linux => 1
    Platform::.. => 0
  }
}

fn main {
  println(f(MacOS))
  println(f(Linux))
}
