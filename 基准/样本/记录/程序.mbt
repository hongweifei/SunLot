struct T坐标 { 横 : Int; 纵 : Int }
fn main { let mut 合计 = 0; let mut 序号 = 0; while 序号 < 20000 { let 条目 = T坐标::{横: 序号, 纵: 序号}; 合计 = 合计 + 条目.横; 合计 = 合计 + 条目.纵; 序号 = 序号 + 1 }; println(合计) }
