suberror ResolveError {
  CurrentDirectoryUnavailable
}

fn resolve(ok : Bool) -> Int32 raise ResolveError {
  guard ok else { raise CurrentDirectoryUnavailable }
  1
}

fn main {
  let a = try resolve(true) catch {
    CurrentDirectoryUnavailable => 0
  }
  println(a)
  let b = try resolve(false) catch {
    CurrentDirectoryUnavailable => 7
  }
  println(b)
}
