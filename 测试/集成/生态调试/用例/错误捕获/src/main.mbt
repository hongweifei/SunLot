fn 安全除法(被除数 : Int32, 除数 : Int32) -> Int32 raise {
  if 除数 == 0 {
    raise Failure("除数为零")
  }
  被除数 / 除数
}

fn 捕获求值(被除数 : Int32, 除数 : Int32) -> Int32 {
  try 安全除法(被除数, 除数) catch {
    Failure(说明) => {
      println(说明)
      0
    }
    _ => {
      println("其他")
      0
    }
  } noraise {
    结果 => 结果 + 1
  }
}

fn main {
  try 安全除法(10, 0) catch {
    Failure(说明) => { println(说明) }
    _ => { println("其他") }
  } noraise {
    结果 => { println(结果) }
  }
  println(捕获求值(10, 2))
  println(捕获求值(10, 0))
}
