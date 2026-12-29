// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// RTT-gradient adaptive concurrency limiter backed by `@moonward.Limiter`
/// with the TCP Vegas rule. Unlike CPU-threshold `Shedder`, `VegasShedder`
/// requires no OS CPU probe and works identically across native, wasm,
/// wasm-gc, and js targets by tracking queueing delay growth against the
/// observed minimum RTT.
pub struct VegasShedder {
  limiter : @moonward.Limiter
  clock : @clock.Clock
}

///|
/// Create a Vegas adaptive concurrency limiter bound to `clock`.
pub fn VegasShedder::new(
  clock : @clock.Clock,
  config~ : @moonward.Vegas = @moonward.vegas,
  roll? : () -> Double,
) -> VegasShedder {
  let limiter = match roll {
    Some(r) => @moonward.Limiter::new(rule=Vegas(config), roll=r)
    None => @moonward.Limiter::new(rule=Vegas(config))
  }
  { limiter, clock, }
}

///|
/// Current adaptive concurrency limit.
pub fn VegasShedder::limit(self : VegasShedder) -> Int32 {
  self.limiter.limit()
}

///|
/// Number of requests currently in flight.
pub fn VegasShedder::flying(self : VegasShedder) -> Int32 {
  self.limiter.flying()
}

///|
/// Ask to admit one request. Returns `Some(ticket)` when below the adaptive
/// limit, or `None` when the request should be shed.
pub fn VegasShedder::allow(self : VegasShedder) -> VegasTicket? {
  self.limiter
  .acquire(self.clock.now() * 1_000_000L)
  .map(lease => { lease, clock: self.clock, })
}

///|
/// An admitted request on a `VegasShedder`. Call exactly one of `pass`,
/// `fail`, or `ignore` when the request completes.
pub struct VegasTicket {
  lease : @moonward.Lease
  clock : @clock.Clock
}

///|
/// Record a successful request; its RTT feeds the Vegas queue estimate.
pub fn VegasTicket::pass(self : VegasTicket) -> Unit {
  self.lease.pass(self.clock.now() * 1_000_000L)
}

///|
/// Record a failed request (typically a dropped/overload error).
pub fn VegasTicket::fail(self : VegasTicket) -> Unit {
  self.lease.fail(self.clock.now() * 1_000_000L)
}

///|
/// Release the slot without updating the RTT sample (e.g. client cancellation
/// or 4xx validation error).
pub fn VegasTicket::ignore(self : VegasTicket) -> Unit {
  self.lease.ignore()
}
