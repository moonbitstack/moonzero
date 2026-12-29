// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Dynamic HTTP/JSON <-> zRPC transcoding gateway driven by `HttpRule`
/// descriptors. Maps gRPC error statuses to RFC 9457 `ProblemDetails`.
pub struct Gateway {
  rules : Array[HttpRule]
  channel : @zrpc.RpcChannel
}

///|
pub fn Gateway::new(channel : @zrpc.RpcChannel) -> Gateway {
  { rules: [], channel, }
}

///|
/// Register a `google.api.http` transcoding rule.
pub fn Gateway::add_rule(self : Gateway, rule : HttpRule) -> Unit {
  self.rules.push(rule)
}

///|
/// Match and forward a single HTTP request to the backend `RpcChannel`.
pub fn Gateway::handle(
  self : Gateway,
  http_method : String,
  path : String,
  body_json : String,
) -> @moonasgi.Response {
  for rule in self.rules {
    match rule.match_request(http_method, path) {
      Some(vars) => {
        let req_bytes = match encode_request(rule.input_desc, body_json, vars) {
          Ok(b) => b
          Err(msg) =>
            return @rest.ProblemDetails::from_http_status(400, msg).to_response()
        }
        let rpc_res = self.channel.call(rule.grpc_path, req_bytes) catch {
          err =>
            return @rest.ProblemDetails::from_http_status(
              502,
              "upstream call failed: " + err.to_string(),
            ).to_response()
        }
        match rpc_res {
          Ok(reply_bytes) =>
            match decode_response(rule.output_desc, reply_bytes) {
              Ok(json_text) =>
                return @moonasgi.Response::new(
                  200,
                  [("content-type", "application/json")],
                  @utf8.encode(json_text),
                )
              Err(msg) =>
                return @rest.ProblemDetails::from_http_status(500, msg).to_response()
            }
          Err(status) => {
            let code = @zrpc.status_code(status)
            return @rest.ProblemDetails::from_grpc_code(
              code,
              @zrpc.status_name(status),
            ).to_response()
          }
        }
      }
      None => ()
    }
  }
  @rest.ProblemDetails::from_http_status(404, "no matching gateway route").to_response()
}
