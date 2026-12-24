struct Holder {
  f : (Int32) -> Int32 raise @err.Err
}

fn local_checked(x : Int32) -> Int32 raise @err.Err {
  if x < 0 { raise @err.Bad(x) }
  x + 1
}

fn apply(f : (Int32) -> Int32 raise @err.Err, x : Int32) -> Int32 raise @err.Err {
  f(x) + 10
}

fn tail_prop(x : Int32) -> Int32 raise @err.Err {
  local_checked(x)
}

fn make_f() -> (Int32) -> Int32 raise @err.Err {
  fn(x) raise @err.Err {
    if x < 0 { raise @err.Bad(x) } else { x * 2 }
  }
}

fn main {
  let cb : (Int32) -> Int32 raise @err.Err = fn(x) raise @err.Err { @err.checked(x) + 10 }
  let a = try apply(cb, 5) catch { @err.Bad(v) => v; _ => 0 }
  let b = try apply(cb, -2) catch { @err.Bad(v) => v; _ => 0 }
  println(a)
  println(b)
  let local_cb : (Int32) -> Int32 raise @err.Err = local_checked
  let c = try local_cb(4) catch { @err.Bad(v) => v; _ => 0 }
  let d = try local_cb(-4) catch { @err.Bad(v) => v; _ => 0 }
  println(c)
  println(d)
  let imported_cb : (Int32) -> Int32 raise @err.Err = @err.checked
  let e = try imported_cb(7) catch { @err.Bad(v) => v; _ => 0 }
  let f = try imported_cb(-7) catch { @err.Bad(v) => v; _ => 0 }
  println(e)
  println(f)
  let mk = make_f()
  let g = try mk(6) catch { @err.Bad(v) => v; _ => 0 }
  let h = try mk(-6) catch { @err.Bad(v) => v; _ => 0 }
  println(g)
  println(h)
  let inferred : (Int32) -> Int32 raise @err.Err = fn(x) { @err.checked(x) + 1 }
  let i = try inferred(3) catch { @err.Bad(v) => v; _ => 0 }
  let j = try inferred(-3) catch { @err.Bad(v) => v; _ => 0 }
  println(i)
  println(j)
  let k = try {
    @err.checked(-8)
  } catch {
    @err.Bad(v) => v
    _ => 0
  }
  println(k)
  let l = try tail_prop(9) catch { @err.Bad(v) => v; _ => 0 }
  let m = try tail_prop(-9) catch { @err.Bad(v) => v; _ => 0 }
  println(l)
  println(m)
  let holder = Holder::{ f: cb }
  let hf = holder.f
  let n = try hf(1) catch { @err.Bad(v) => v; _ => 0 }
  let o = try hf(-1) catch { @err.Bad(v) => v; _ => 0 }
  println(n)
  println(o)
}
