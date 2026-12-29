// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A single `google.api.http` transcoding route binding an HTTP method and
/// path template (e.g. `/v1/orders/{id}`) to a gRPC method path.
pub(all) struct HttpRule {
  http_method : String
  pattern : String
  grpc_path : String
  input_desc : @reflect.MessageDescriptor
  output_desc : @reflect.MessageDescriptor
  body_field : String?
}

///|
/// Split a URL path into non-empty segments.
fn split_path(path : String) -> Array[String] {
  let out : Array[String] = []
  let sb = StringBuilder()
  for i = 0; i < path.length(); i = i + 1 {
    if path[i].to_int() == '/'.to_int() {
      let s = sb.to_string()
      if s.length() > 0 {
        out.push(s)
      }
      sb.reset()
    } else {
      sb.write_char(path[i].unsafe_to_char())
    }
  }
  let tail = sb.to_string()
  if tail.length() > 0 {
    out.push(tail)
  }
  out
}

///|
/// Match `actual_path` against `rule.pattern`, extracting `{var}` template
/// variables into a map when the HTTP method and segment shape match.
pub fn HttpRule::match_request(
  self : HttpRule,
  http_method : String,
  actual_path : String,
) -> Map[String, String]? {
  if self.http_method.to_upper() != http_method.to_upper() {
    return None
  }
  let pat_segs = split_path(self.pattern)
  let act_segs = split_path(actual_path)
  if pat_segs.length() != act_segs.length() {
    return None
  }
  let vars : Map[String, String] = Map([])
  for i = 0; i < pat_segs.length(); i = i + 1 {
    let p = pat_segs[i]
    let a = act_segs[i]
    if p.length() >= 3 &&
      p[0].to_int() == '{'.to_int() &&
      p[p.length() - 1].to_int() == '}'.to_int() {
      let inner = p[1:p.length() - 1].to_owned()
      let key = match inner.find("=") {
        Some(pos) => inner[0:pos].to_owned()
        None => inner
      }
      vars[key] = a
    } else if p != a {
      return None
    }
  }
  Some(vars)
}
