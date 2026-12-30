fn 文本化(value : &Show) -> String {
  value.to_string()
}

fn main {
  let boxed = 42 as &Show
  println(boxed.to_string())
  let text = "hi" as &Show
  println(text.to_string())
  println(文本化(7 as &Show))
  println(文本化(9))
  let values : Array[&Show] = [1 as &Show]
  println(values.length())
  println(values[0].to_string())
}
