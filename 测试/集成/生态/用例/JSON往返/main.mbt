fn bit(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

fn main {
  let samples : Array[String] = [
    "true",
    "false",
    "null",
    "\"x\"",
    "[true,false,null,\"x\"]",
    "[]",
    "{}",
    "1",
    "-12.5e2",
    "{\"a\":true}",
  ]
  for text in samples {
    let value = try @json.parse(text) catch {
      _ => {
        println("parse-error")
        continue
      }
    }
    let output = value.stringify()
    println(output)
    let roundtrip = try @json.parse(output) catch {
      _ => {
        println("roundtrip-error")
        continue
      }
    }
    println(bit(roundtrip.stringify() == output))
  }
  println(bit(@json.valid("true")))
  println(bit(@json.valid("null")))
  println(bit(@json.valid("\"x\"")))
  println(bit(@json.valid("[true,false,null]")))
  println(bit(@json.valid("[]")))
  println(bit(@json.valid("{}")))
  println(bit(@json.valid("not json")))
  let built : @json.Json = @json.Json::object({})
  println(built.stringify())
  let arr : Array[@json.Json] = [
    @json.Json::null(),
    @json.Json::boolean(false),
  ]
  println(@json.Json::array(arr).stringify())
  let object = try @json.parse("{\"a\":true}") catch {
    _ => {
      println("object-parse-error")
      return
    }
  }
  println(object.stringify())
  let nested = try @json.parse("{\"a\":[true,false],\"b\":{\"c\":\"x\"}}") catch {
    _ => {
      println("nested-parse-error")
      return
    }
  }
  println(nested.stringify())
  match object {
    @json.Json::Object(members) => {
      println(members.length())
      match members.get("a") {
        Some(value) => {
          println(bit(value.stringify() == "true"))
        }
        None => println(0)
      }
    }
    _ => println(0)
  }
}
