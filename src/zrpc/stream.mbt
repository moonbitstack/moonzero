///|
/// Invoke a server-streaming method at `path`: send the single request message and
/// read back the ordered sequence of reply messages the server produced, or the
/// mapped error `@moonrpc.Status` if the stream closed with a non-zero
/// `grpc-status`. On `Ok` the array holds every message in emission order (possibly
/// empty).
pub fn RpcChannel::call_server_streaming(
  self : RpcChannel,
  path : String,
  request : Bytes,
) -> Result[Array[Bytes], @moonrpc.Status] raise {
  let (sid, frames) = self.open(path)
  for f in self.feed_data(sid, @moonrpc.encode_message(request), true) {
    frames.push(f)
  }
  match self.collect_reply(sid, frames) {
    (code, msgs) =>
      match status_of_code(code) {
        Ok => Ok(msgs)
        other => Err(other)
      }
  }
}

///|
/// Invoke a client-streaming method at `path`: send every message in `requests`
/// as its own DATA frame, half-close the stream, and read back the single reply.
/// An empty `requests` still opens and half-closes the stream, so the handler runs
/// with no messages.
pub fn RpcChannel::call_client_streaming(
  self : RpcChannel,
  path : String,
  requests : Array[Bytes],
) -> Result[Bytes, @moonrpc.Status] raise {
  let (sid, frames) = self.open(path)
  if requests.length() == 0 {
    for f in self.feed_data(sid, b"", true) {
      frames.push(f)
    }
  } else {
    for i = 0; i < requests.length(); i = i + 1 {
      let last = i == requests.length() - 1
      for f in self.feed_data(sid, @moonrpc.encode_message(requests[i]), last) {
        frames.push(f)
      }
    }
  }
  match self.collect_reply(sid, frames) {
    (code, msgs) =>
      match status_of_code(code) {
        Ok => Ok(if msgs.length() > 0 { msgs[0] } else { b"" })
        other => Err(other)
      }
  }
}

///|
/// A live client-side bidirectional call over the h2c channel (← gRPC's
/// `ClientStream`): the request stream stays open while messages flow both ways.
/// `send` writes one request message and returns whatever replies the server
/// produced right then (bidi interleaving — an echo handler answers each message
/// as it arrives); `close_send` half-closes the request stream, runs the server's
/// `on_end`, and reports the final `grpc-status`. The channel's HPACK decoder is
/// advanced across every reply block, so its dynamic table stays in lockstep with
/// the engine's encoder for the life of the call. `pending` holds DATA octets not
/// yet split into a whole length-prefixed message (a message may straddle two DATA
/// frames under flow control).
pub struct BidiCall {
  channel : RpcChannel
  sid : Int32
  mut pending : Bytes
  mut status_code : Int32
  mut ended : Bool
}

///|
/// Open a bidirectional stream to `path`, sending the request HEADERS without
/// half-closing so the stream stays open for interleaved `send`s. An unregistered
/// path answers trailers-only UNIMPLEMENTED during this HEADERS feed, which the
/// returned call captures as its status.
pub fn RpcChannel::open_bidi(
  self : RpcChannel,
  path : String,
) -> BidiCall raise {
  let (sid, frames) = self.open(path)
  let call = {
    channel: self,
    sid,
    pending: b"",
    status_code: -1,
    ended: false,
  }
  let _ = call.absorb(frames)
  call
}

///|
/// Fold a batch of reply frames into the call: HPACK-decode every HEADERS block
/// for this stream (keeping the decoder's dynamic table in sync and picking up
/// `grpc-status` when it appears), append this stream's DATA to `pending`, and
/// return the reply messages that are now complete, leaving any partial tail
/// buffered.
fn BidiCall::absorb(
  self : BidiCall,
  frames : Array[@http2.Frame],
) -> Array[Bytes] raise {
  let acc = Buffer()
  acc.write_bytesview(self.pending)
  for f in frames {
    match f {
      Headers(stream_id~, fragment~, ..) =>
        if stream_id == self.sid {
          let headers = self.channel.decoder.decode(fragment)
          match h2_header_value(headers, "grpc-status") {
            Some(v) => self.status_code = parse_ascii_int(v)
            None => ()
          }
        }
      Data(stream_id~, data~, ..) =>
        if stream_id == self.sid {
          acc.write_bytesview(data)
        }
      _ => ()
    }
  }
  let (msgs, rest) = drain_messages(acc.to_bytes())
  self.pending = rest
  msgs
}

///|
/// Send one request message on the open stream and return the replies the server
/// emitted in response to it (possibly empty). A no-op once the stream is
/// half-closed.
pub fn BidiCall::send(self : BidiCall, msg : Bytes) -> Array[Bytes] raise {
  guard !self.ended else { return [] }
  let frames = self.channel.feed_data(
    self.sid,
    @moonrpc.encode_message(msg),
    false,
  )
  self.absorb(frames)
}

///|
/// Half-close the request stream: run the server's `on_end`, return its final
/// reply messages, and map the `grpc-status` trailer to `Ok`/`Err`. Calling it a
/// second time is an error (`Cancelled`).
pub fn BidiCall::close_send(
  self : BidiCall,
) -> Result[Array[Bytes], @moonrpc.Status] raise {
  guard !self.ended else { return Err(@moonrpc.Status::Cancelled) }
  self.ended = true
  let frames = self.channel.feed_data(self.sid, b"", true)
  let msgs = self.absorb(frames)
  match status_of_code(self.status_code) {
    Ok => Ok(msgs)
    other => Err(other)
  }
}

///|
/// Drive a whole bidirectional call at `path` in one shot: send every message in
/// `requests` (collecting the interleaved replies in order), then half-close and
/// append the `on_end` replies. The result is every reply message the server
/// produced, in emission order, or the non-zero `grpc-status` the stream closed
/// with.
pub fn RpcChannel::call_bidi_streaming(
  self : RpcChannel,
  path : String,
  requests : Array[Bytes],
) -> Result[Array[Bytes], @moonrpc.Status] raise {
  let call = self.open_bidi(path)
  let out : Array[Bytes] = []
  for r in requests {
    for m in call.send(r) {
      out.push(m)
    }
  }
  match call.close_send() {
    Ok(final_msgs) => {
      for m in final_msgs {
        out.push(m)
      }
      Ok(out)
    }
    Err(status) => Err(status)
  }
}

///|
/// Split a run of concatenated gRPC length-prefixed messages into their payloads,
/// returning the complete messages and any trailing partial-message octets that
/// have not yet arrived in full. Like `@moonrpc.split_messages` but surfaces the
/// remainder so a streaming caller can carry it across DATA frames.
fn drain_messages(body : Bytes) -> (Array[Bytes], Bytes) {
  let out : Array[Bytes] = []
  let n = body.length()
  let mut off = 0
  while n - off >= 5 {
    let len = @moonrpc.message_len(body[:], at=off).unwrap()
    if n - off < 5 + len {
      break
    }
    out.push(body[off + 5:off + 5 + len].to_owned())
    off = off + 5 + len
  }
  (out, body[off:n].to_owned())
}
