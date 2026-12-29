// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Encode an HTTP request (JSON body + extracted path variables) into
/// binary Protobuf wire bytes using `@moonproto/dynamic` and `@moonproto/json`.
pub fn encode_request(
  desc : @reflect.MessageDescriptor,
  body_json : String,
  path_vars : Map[String, String],
) -> Result[Bytes, String] {
  let msg = @dynamic.Message::new(desc)
  if body_json.length() > 0 {
    @pbjson.decode(body_json, msg) catch {
      err => return Err("invalid request json: " + err.to_string())
    }
  }
  for name, raw in path_vars {
    match desc.field_by_name(name) {
      Some(field) =>
        match field.kind {
          String => msg.set(field, String(raw))
          Int32 => msg.set(field, Int32(parse_i32(raw)))
          Int64 => msg.set(field, Int64(parse_i64(raw)))
          Bool => msg.set(field, Bool(raw == "true"))
          _ => msg.set(field, String(raw))
        }
      None => ()
    }
  }
  let encoded = @proto.encode(msg) catch {
    err => return Err("protobuf marshal failed: " + err.to_string())
  }
  Ok(encoded)
}

///|
/// Decode binary Protobuf response bytes into JSON text using `@moonproto/dynamic`
/// and `@moonproto/json`.
pub fn decode_response(
  desc : @reflect.MessageDescriptor,
  wire : Bytes,
) -> Result[String, String] {
  let msg = @dynamic.Message::new(desc)
  @proto.decode(wire, msg) catch {
    err => return Err("protobuf unmarshal failed: " + err.to_string())
  }
  let text = @pbjson.encode(msg) catch {
    err => return Err("response json encode failed: " + err.to_string())
  }
  Ok(text)
}

///|
fn parse_i32(s : String) -> Int32 {
  let mut neg = false
  let mut i = 0
  if s.length() > 0 && s[0].to_int() == '-'.to_int() {
    neg = true
    i = 1
  }
  let mut acc = 0
  while i < s.length() {
    let d = s[i].to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      break
    }
    acc = acc * 10 + d
    i = i + 1
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
fn parse_i64(s : String) -> Int64 {
  let mut neg = false
  let mut i = 0
  if s.length() > 0 && s[0].to_int() == '-'.to_int() {
    neg = true
    i = 1
  }
  let mut acc = 0L
  while i < s.length() {
    let d = s[i].to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      break
    }
    acc = acc * 10L + d.to_int64()
    i = i + 1
  }
  if neg {
    -acc
  } else {
    acc
  }
}
