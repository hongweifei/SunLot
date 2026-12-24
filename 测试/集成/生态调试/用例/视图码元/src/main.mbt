fn sum_units(text : String) -> Int32 {
  let mut total = 0
  for unit in text[:].code_units() {
    total = total + unit.to_int()
  }
  total
}

fn main {
  println(sum_units("Aé"))
  println("Aé"[:].length())
  println("Aé"[:].to_owned())
}
