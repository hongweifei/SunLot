/// 编译缓存编解码测试：原语与条目封装的往返一致性。

test "整数往返" {
  let encoder = Encoder::new()
  encoder.int(0)
  encoder.int(1)
  encoder.int(-1)
  encoder.int(123456)
  encoder.int(-123456)
  encoder.int(2147483647)
  let decoder = Decoder::new(encoder.finish().to_array())
  assert_eq(decoder.int(), 0)
  assert_eq(decoder.int(), 1)
  assert_eq(decoder.int(), -1)
  assert_eq(decoder.int(), 123456)
  assert_eq(decoder.int(), -123456)
  assert_eq(decoder.int(), 2147483647)
}

test "文本、字符、布尔与浮点往返" {
  let encoder = Encoder::new()
  encoder.string("太阳☀abc")
  encoder.char('中')
  encoder.boolean(true)
  encoder.boolean(false)
  encoder.double(0.5)
  encoder.double(-1.25)
  encoder.int64(-9007199254740993L)
  encoder.uint64(18446744073709551615UL)
  let decoder = Decoder::new(encoder.finish().to_array())
  assert_eq(decoder.string(), "太阳☀abc")
  assert_eq(decoder.char(), '中')
  assert_eq(decoder.boolean(), true)
  assert_eq(decoder.boolean(), false)
  assert_true(decoder.double() == 0.5)
  assert_true(decoder.double() == -1.25)
  assert_eq(decoder.int64(), -9007199254740993L)
  assert_eq(decoder.uint64(), 18446744073709551615UL)
  assert_true(decoder.at_end())
}

test "映射按字典序写出并往返" {
  let values : Map[String, String] = Map([])
  values["乙"] = "二"
  values["甲"] = "一"
  values["丙"] = "三"
  let encoder = Encoder::new()
  encoder.string_map(values)
  let first = encoder.finish()
  let second_encoder = Encoder::new()
  second_encoder.string_map(values)
  assert_eq(first.to_array().length(), second_encoder.finish().to_array().length())
  let decoder = Decoder::new(first.to_array())
  let restored = decoder.string_map()
  assert_eq(restored.get("甲"), Some("一"))
  assert_eq(restored.get("乙"), Some("二"))
  assert_eq(restored.get("丙"), Some("三"))
}

test "条目封装往返" {
  let payload = Bytes::from_array([(1).to_byte(), (2).to_byte(), (250).to_byte()])
  let entry : CacheEntry = Semantic(payload)
  let encoded = encode_entry(entry)
  match decode_entry(encoded) {
    Ok(decoded) =>
      match decoded {
        Semantic(bytes) => assert_eq(bytes.to_array().length(), 3)
        Failure(_) => assert_true(false)
      }
    Err(_) => assert_true(false)
  }
}

test "条目负载被改动时解码失败" {
  let payload = Bytes::from_array([(7).to_byte(), (8).to_byte()])
  let encoded = encode_entry(Semantic(payload)).to_array()
  let last = encoded.length() - 1
  encoded[last] = ((encoded[last].to_uint().to_int() + 1) & 0xFF).to_byte()
  match decode_entry(Bytes::from_array(encoded)) {
    Ok(_) => assert_true(false)
    Err(_) => assert_true(true)
  }
}
