fn 安全除法(被除数 : Int32, 除数 : Int32) -> Int32 raise {
  if 除数 == 0 { raise Failure("除数为零") }
  return 被除数 / 除数
}
fn main {
  try 安全除法(10, 0) catch {
    Failure(说明) => { println(说明) }
  } noraise {
    结果 => { println(结果) }
  }
}
