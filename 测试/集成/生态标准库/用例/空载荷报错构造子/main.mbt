suberror ResolveError {
  CurrentDirectoryUnavailable
}

fn resolve(ok : Bool) -> Int32 raise ResolveError {
  guard ok else { raise CurrentDirectoryUnavailable }
  1
}

fn main {
  println(1)
}
