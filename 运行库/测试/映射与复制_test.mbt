fn main {
  // 文本拼接内容正确性与长度读取。
  let 块 = "SunLot"
  let mut 文本 = ""
  let mut 序号 = 0
  while 序号 < 5 {
    文本 = 文本 + 块
    序号 = 序号 + 1
  }
  println(文本 == "SunLotSunLotSunLotSunLotSunLot")
  // 小映射顺序查找与大映射扩容哈希路径。
  let 小表 : Map[Int, Int] = { 7: 71, 9: 91 }
  println(小表[9])
  小表[7] = 70
  println(小表[7])
  let 大表 : Map[Int, Int] = {}
  let mut 甲 = 0
  while 甲 < 40 {
    大表[甲] = 甲 * 2 + 1
    甲 = 甲 + 1
  }
  let mut 合计 = 0
  甲 = 0
  while 甲 < 40 {
    合计 = 合计 + 大表[甲]
    甲 = 甲 + 1
  }
  println(合计)
}
