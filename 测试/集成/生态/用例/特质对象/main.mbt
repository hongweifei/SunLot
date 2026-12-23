trait Namer {
  fn name(Self) -> String
}

struct Person {
  label : String
}

impl Namer for Person with fn name(self : Person) -> String {
  self.label
}

fn greet(who : &Namer) -> String {
  "hi " + who.name()
}

fn main {
  let person = Person::{ label: "Ann" }
  println(greet(person))
}
