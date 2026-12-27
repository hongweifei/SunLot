fn bit(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

fn main {
  let text = "{\"a\":true}"
  let parsed = try @json.parse(text) catch {
    _ => {
      println("parse-error")
      return
    }
  }
  println(parsed.stringify())
  println(bit(parsed.stringify() == text))
  match parsed {
    @json.Json::Object(members) => {
      println(members.length())
      match members.get("a") {
        Some(value) => println(value.stringify())
        None => println("missing")
      }
      let iter = members.iter()
      match iter.next() {
        Some((key, value)) => {
          println(key)
          println(value.stringify())
        }
        None => println("empty")
      }
      match iter.next() {
        Some((key, value)) => {
          println("extra:" + key)
          println(value.stringify())
        }
        None => println("done")
      }
    }
    _ => println("not-object")
  }
  let nested = try @json.parse("{\"a\":{\"b\":[true,null],\"c\":[]}}") catch {
    _ => {
      println("nested-parse-error")
      return
    }
  }
  println(nested.stringify())
  let rebuilt : @json.Json = @json.Json::object({
    "a": @json.Json::array([
      @json.Json::boolean(true),
      @json.Json::object({ "b": @json.Json::null() }),
    ]),
  })
  println(rebuilt.stringify())
}
