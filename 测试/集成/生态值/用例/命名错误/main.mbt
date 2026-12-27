fn main {
  let a = @err.Bad(3)
  match a {
    @err.Bad(x) => println(x)
    _ => println(0)
  }
  let b : @err.Err = @err.Bad(4)
  match b {
    @err.Bad(x) => println(x)
    _ => println(0)
  }
  let c = try @err.checked(-2) catch { @err.Bad(x) => x; _ => 0 }
  println(c)
  let d = @err.Pair(5, 6)
  match d {
    @err.Pair(x, y) => println(x + y)
    _ => println(0)
  }
  let e = @err.Rec(x=7, y=8)
  match e {
    @err.Rec(x~, y~) => println(x + y)
    _ => println(0)
  }
  let f = @err.Nested((9, 10))
  match f {
    @err.Nested((x, y)) => println(x + y)
    _ => println(0)
  }
  let g = @err.Mixed(11, tag="t")
  match g {
    @err.Mixed(n, tag~) => println(n)
    _ => println(0)
  }
  let h = @err.Empty
  match h {
    @err.Empty => println(1)
    _ => println(0)
  }
  let i = @err.make_rec(12, 13)
  match i {
    @err.Rec(x~, y~) => println(x + y)
    _ => println(0)
  }
  let j = @err.Pair(1,2)
  match j {
    @err.Pair(_, _) => println(100)
    _ => println(0)
  }
  let k : @err.Err = @err.Pair(3, 4)
  match k { @err.Pair(_, _) => println(1); _ => println(0) }
  let ctx = @err.Context(code=7, message="参数非法")
  match ctx {
    @err.Context(code~, message~) => {
      println(message)
      println(code)
    }
    _ => println(0)
  }
  let recovered = try @err.validate(0) catch {
    @err.Context(code~, message~) => {
      println(message)
      100 - code
    }
    _ => {
      println("其他错误")
      0
    }
  }
  println(recovered)
  let ok = try @err.validate(9) catch {
    @err.Context(code~, message~) => {
      println(message)
      -code
    }
    _ => 0
  } noraise {
    value => value + 1
  }
  println(ok)
}
