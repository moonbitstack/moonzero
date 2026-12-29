///|
test "problem details maps error class and grpc status consistently" {
  let p_exceeded = ProblemDetails::from_grpc_code(
    8,
    "quota exhausted",
    trace_id="abc123",
  )
  assert_eq(p_exceeded.status, 429)
  assert_eq(p_exceeded.grpc_code(), 8)
  assert_eq(p_exceeded.error_class, @moonward.ErrorClass::Exceeded)
  assert_eq(p_exceeded.trace_id, Some("abc123"))

  let p_refused = ProblemDetails::from_class(Refused, "bad field")
  assert_eq(p_refused.status, http_status_of_class(Refused))
  assert_eq(grpc_code_of_http_status(404), 5)
  assert_eq(http_status_of_grpc_code(14), 503)

  let resp = p_exceeded.to_response()
  assert_eq(resp.status, 429)
  assert_true(resp.body.length() > 0)
  let text = @utf8.decode(resp.body)
  assert_true(text.contains("\"status\":429"))
  assert_true(text.contains("\"trace_id\":\"abc123\""))
}
