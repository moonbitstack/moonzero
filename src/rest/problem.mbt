// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RFC 9457 Problem Details content type.
pub let problem_content_type : String = "application/problem+json"

///|
/// RFC 9457 Problem Details payload unified with `@moonward.ErrorClass` and
/// gRPC status codes for REST, zRPC, and gateway responses.
pub(all) struct ProblemDetails {
  kind : String
  title : String
  status : Int32
  detail : String
  instance : String?
  trace_id : String?
  error_class : @moonward.ErrorClass
}

///|
/// Build a `ProblemDetails` value from an explicit `@moonward.ErrorClass`.
pub fn ProblemDetails::from_class(
  error_class : @moonward.ErrorClass,
  detail : String,
  title? : String,
  kind? : String,
  instance? : String,
  trace_id? : String,
) -> ProblemDetails {
  let status = http_status_of_class(error_class)
  let default_title = match error_class {
    Refused => "Bad Request"
    Exceeded => "Too Many Requests"
    Broken => "Service Unavailable"
  }
  let default_kind = match error_class {
    Refused => "about:blank#refused"
    Exceeded => "about:blank#exceeded"
    Broken => "about:blank#broken"
  }
  {
    kind: kind.unwrap_or(default_kind),
    title: title.unwrap_or(default_title),
    status,
    detail,
    instance,
    trace_id,
    error_class,
  }
}

///|
/// Map a gRPC status code (0–16) to `ProblemDetails` via `@moonward.ErrorClass`.
pub fn ProblemDetails::from_grpc_code(
  code : Int32,
  detail : String,
  instance? : String,
  trace_id? : String,
) -> ProblemDetails {
  let error_class = @moonward.ErrorClass::of_grpc_code(code)
  let status = http_status_of_grpc_code(code)
  let title = match code {
    3 => "Invalid Argument"
    4 => "Deadline Exceeded"
    5 => "Not Found"
    6 => "Already Exists"
    7 => "Permission Denied"
    8 => "Resource Exhausted"
    9 => "Failed Precondition"
    10 => "Aborted"
    11 => "Out of Range"
    12 => "Unimplemented"
    13 => "Internal Error"
    14 => "Unavailable"
    16 => "Unauthenticated"
    _ => "Error"
  }
  {
    kind: "about:blank#grpc-" + code.to_string(),
    title,
    status,
    detail,
    instance,
    trace_id,
    error_class,
  }
}

///|
/// Build a `ProblemDetails` from an HTTP status code.
pub fn ProblemDetails::from_http_status(
  status : Int32,
  detail : String,
  title? : String,
  instance? : String,
  trace_id? : String,
) -> ProblemDetails {
  let error_class = @moonward.ErrorClass::of_http_status(status)
  let default_title = match status {
    400 => "Bad Request"
    401 => "Unauthorized"
    403 => "Forbidden"
    404 => "Not Found"
    409 => "Conflict"
    422 => "Unprocessable Content"
    429 => "Too Many Requests"
    500 => "Internal Server Error"
    502 => "Bad Gateway"
    503 => "Service Unavailable"
    504 => "Gateway Timeout"
    _ => "HTTP Error"
  }
  {
    kind: "about:blank#http-" + status.to_string(),
    title: title.unwrap_or(default_title),
    status,
    detail,
    instance,
    trace_id,
    error_class,
  }
}

///|
/// Canonical HTTP status for a `@moonward.ErrorClass`.
pub fn http_status_of_class(error_class : @moonward.ErrorClass) -> Int32 {
  error_class.http_status()
}

///|
/// Canonical gRPC status code for a `@moonward.ErrorClass`.
pub fn grpc_code_of_class(error_class : @moonward.ErrorClass) -> Int32 {
  error_class.grpc_code()
}

///|
/// Map a gRPC status code to its standard HTTP equivalent (Google AIP-193).
pub fn http_status_of_grpc_code(code : Int32) -> Int32 {
  match code {
    0 => 200
    1 => 499
    3 => 400
    4 => 504
    5 => 404
    6 => 409
    7 => 403
    8 => 429
    9 => 400
    10 => 409
    11 => 400
    12 => 501
    13 => 500
    14 => 503
    15 => 500
    16 => 401
    _ => 500
  }
}

///|
/// Map an HTTP status code to its standard gRPC status code equivalent.
pub fn grpc_code_of_http_status(status : Int32) -> Int32 {
  match status {
    200 | 201 | 204 => 0
    400 | 422 => 3
    401 => 16
    403 => 7
    404 => 5
    409 => 6
    429 => 8
    499 => 1
    501 => 12
    503 => 14
    504 => 4
    _ => 13
  }
}

///|
/// Canonical gRPC status code corresponding to this problem's HTTP status.
pub fn ProblemDetails::grpc_code(self : ProblemDetails) -> Int32 {
  grpc_code_of_http_status(self.status)
}

///|
/// Serialize as an RFC 9457 JSON object.
pub fn ProblemDetails::to_json(self : ProblemDetails) -> Json {
  let obj : Map[String, Json] = {
    "type": Json::string(self.kind),
    "title": Json::string(self.title),
    "status": Json::number(self.status.to_double()),
    "detail": Json::string(self.detail),
  }
  match self.instance {
    Some(inst) => obj["instance"] = Json::string(inst)
    None => ()
  }
  match self.trace_id {
    Some(tid) => obj["trace_id"] = Json::string(tid)
    None => ()
  }
  Json::object(obj)
}

///|
/// Convert to an ASGI HTTP response with `application/problem+json`.
pub fn ProblemDetails::to_response(self : ProblemDetails) -> @moonasgi.Response {
  @moonasgi.Response::new(
    self.status,
    [("content-type", problem_content_type)],
    @utf8.encode(@moonjson.dumps(self.to_json())),
  )
}
