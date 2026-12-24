/// 双精度浮点比较的全谓词端到端用例：覆盖有序数值、NaN、正负零、
/// 无穷与计算值参与比较时 x86_64/AArch64 后端谓词选择是否符合 IEEE-754。
fn main {
  let 甲 : Double = 3.5
  let 乙 : Double = 3.5
  let 丙 : Double = 4.5
  let 零 : Double = 0.0
  let 负零 : Double = 零 * (-1.0)
  let 无穷 : Double = 1.0 / 零
  let 未定 : Double = 零 / 零
  println(甲)
  println(甲 == 乙)
  println(甲 != 乙)
  println(甲 == 3.5)
  println(甲 != 4.5)
  println(甲 < 丙)
  println(甲 <= 乙)
  println(甲 > 丙)
  println(甲 >= 乙)
  println(负零 == 零)
  println(负零 != 零)
  println(负零 < 零)
  println(负零 <= 零)
  println(负零 > 零)
  println(负零 >= 零)
  println(1.0 / 负零 < 0.0)
  println(未定 == 未定)
  println(未定 != 未定)
  println(未定 < 1.0)
  println(未定 <= 1.0)
  println(未定 > 1.0)
  println(未定 >= 1.0)
  println(无穷 == 无穷)
  println(无穷 > 1.0)
  println(无穷 <= 无穷)
  println((甲 + 0.5) == 4.0)
  println((甲 + 0.5) != 4.0)
  println((甲 * 2.0) < 7.5)
  println((甲 * 2.0) >= 7.0)
}
