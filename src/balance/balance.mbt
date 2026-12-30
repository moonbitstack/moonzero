///|
/// Configuration for [`P2c`] load balancing.
pub(all) struct P2cConf {
  decay_ms : Int64
  force_pick_ms : Int64
  init_success : Double
  pick_times : Int32
}

///|
/// Default P2C settings matching `@moonpool.ewma_config` with a 1s force-pick window.
pub let p2c_default : P2cConf = {
  decay_ms: 10_000L,
  force_pick_ms: 1_000L,
  init_success: 1000.0,
  pick_times: 3,
}

///|
/// Power-of-two-choices balancer delegating EWMA scoring, inflight accounting,
/// and failure penalties 100% to `@moonpool.PeakEwma`.
pub struct P2c {
  conf : P2cConf
  clock : @clock.Clock
  ewma : @moonpool.PeakEwma
  indices : Map[String, Int32]
  requests : Map[String, Int64]
  last_pick : Map[String, Int64]
  random : (Int32) -> Int32
}

///|
/// Create a `P2c` balancer backed by `@moonpool.PeakEwma`.
pub fn P2c::new(
  clock~ : @clock.Clock = @clock.Clock::system(),
  conf~ : P2cConf = p2c_default,
  random? : (Int32) -> Int32,
) -> P2c {
  let state : Ref[UInt64] = { val: 0x9E3779B97F4A7C15UL, }
  let generated : (Int32) -> Int32 = n => {
    state.val = state.val * 6364136223846793005UL + 1442695040888963407UL
    let mixed = state.val ^ (state.val >> 33)
    (mixed.reinterpret_as_int64().to_int() & 0x7FFFFFFF) % n
  }
  let config = @moonpool.EwmaConfig::new(
    decay=@moondate.Span::new(millis=conf.decay_ms),
    penalty=@moonpool.ewma_config.penalty,
    default_rtt=@moonpool.ewma_config.default_rtt,
  )
  {
    conf,
    clock,
    ewma: @moonpool.PeakEwma::new(0, config~, now=clock.now() * 1_000_000L),
    indices: Map([]),
    requests: Map([]),
    last_pick: Map([]),
    random: match random {
      Some(random) => random
      None => generated
    },
  }
}

///|
fn P2c::index_of(
  self : P2c,
  endpoint : @moonsd.Endpoint,
  now_ns : Int64,
) -> Int32 {
  match self.indices.get(endpoint.id) {
    Some(idx) => idx
    None => {
      let idx = self.indices.length()
      self.indices[endpoint.id] = idx
      self.ewma.ensure(idx + 1, now=now_ns)
      idx
    }
  }
}

///|
fn P2c::below(self : P2c, n : Int32) -> Int32 {
  if n <= 1 {
    return 0
  }
  let drawn = (self.random)(n)
  if drawn < 0 || drawn >= n {
    drawn % n
  } else {
    drawn
  }
}

///|
/// Pick an endpoint using two random choices scored by `@moonpool.PeakEwma`.
pub fn P2c::pick(
  self : P2c,
  endpoints : Array[@moonsd.Endpoint],
) -> @moonsd.Endpoint? {
  let len = endpoints.length()
  if len == 0 {
    return None
  }
  let now_ms = self.clock.now()
  let now_ns = now_ms * 1_000_000L
  let (chosen, chosen_idx) = if len == 1 {
    let ep = endpoints[0]
    (ep, self.index_of(ep, now_ns))
  } else {
    let (a, b) = if len == 2 {
      (0, 1)
    } else {
      let first = self.below(len)
      let mut second = self.below(len - 1)
      if second >= first {
        second = second + 1
      }
      (first, second)
    }
    let ep_a = endpoints[a]
    let ep_b = endpoints[b]
    let idx_a = self.index_of(ep_a, now_ns)
    let idx_b = self.index_of(ep_b, now_ns)
    let score_a = self.ewma.score(idx_a, now_ns)
    let score_b = self.ewma.score(idx_b, now_ns)
    let (low_ep, low_idx, high_ep, high_idx) = if score_a > score_b {
      (ep_b, idx_b, ep_a, idx_a)
    } else {
      (ep_a, idx_a, ep_b, idx_b)
    }
    let high_last = self.last_pick.get(high_ep.id).unwrap_or(0L)
    if now_ms - high_last > self.conf.force_pick_ms {
      (high_ep, high_idx)
    } else {
      (low_ep, low_idx)
    }
  }
  self.ewma.acquire(chosen_idx)
  self.last_pick[chosen.id] = now_ms
  self.requests[chosen.id] = self.requests.get(chosen.id).unwrap_or(0L) + 1L
  Some(chosen)
}

///|
/// Report a completed call to `@moonpool.PeakEwma`.
pub fn P2c::done(
  self : P2c,
  endpoint : @moonsd.Endpoint,
  started_ms : Int64,
  ok : Bool,
) -> Unit {
  let now_ms = self.clock.now()
  let now_ns = now_ms * 1_000_000L
  let rtt_ms = if now_ms > started_ms { now_ms - started_ms } else { 0L }
  let idx = self.index_of(endpoint, now_ns)
  self.ewma.release(idx, rtt_ms * 1_000_000L, ok, now_ns)
}

///|
/// Current `(load, inflight, requests)` for `endpoint`. Load is the
/// `@moonpool.PeakEwma` score scaled to microseconds.
pub fn P2c::stats(
  self : P2c,
  endpoint : @moonsd.Endpoint,
) -> (Int64, Int64, Int64) {
  match self.indices.get(endpoint.id) {
    Some(idx) => {
      let now_ns = self.clock.now() * 1_000_000L
      let load = (self.ewma.score(idx, now_ns) / 1_000.0).to_int64()
      let inflight = self.ewma.inflight_of(idx).to_int64()
      let requests = self.requests.get(endpoint.id).unwrap_or(0L)
      (load, inflight, requests)
    }
    None => (0L, 0L, 0L)
  }
}

///|
/// The instances of a service. It runs on every call, so it must answer without waiting: a program
/// passes `@moonsd.View::endpoints` here and runs `View::follow` in a task of its own.
pub type Resolve = (String) -> Array[@moonsd.Endpoint]

///|
/// How a load-balanced channel chooses: in turn, in proportion to `Endpoint::weight`, or always the
/// first (gRPC's `pick_first`). `Weighted` keeps its credit by `Endpoint::id`.
pub(all) enum Balancer {
  RoundRobin(@moonpool.RoundRobin)
  PickFirst
  Weighted(@moonpool.Weighted)
  /// Power of two choices over each instance's measured load.
  P2c(P2c)
}

///|
/// Instances in turn, from the first.
pub fn Balancer::round_robin() -> Balancer {
  RoundRobin(@moonpool.RoundRobin::new())
}

///|
/// Instances by weight, with no credit yet.
pub fn Balancer::weighted() -> Balancer {
  Weighted(@moonpool.Weighted::new())
}

///|
/// Power-of-two-choices over measured load.
pub fn Balancer::p2c(
  clock~ : @clock.Clock = @clock.Clock::system(),
  conf~ : P2cConf = p2c_default,
) -> Balancer {
  P2c(P2c::new(clock~, conf~))
}

///|
/// One of `endpoints`, or `None` if there is nothing to choose.
pub fn Balancer::pick(
  self : Balancer,
  endpoints : Array[@moonsd.Endpoint],
) -> @moonsd.Endpoint? {
  match self {
    P2c(picker) => picker.pick(endpoints)
    _ => {
      let at = match self {
        RoundRobin(turns) => turns.pick(endpoints.length())
        PickFirst => if endpoints.is_empty() { -1 } else { 0 }
        Weighted(shares) => shares.pick(endpoints.map(e => (e.id, e.weight)))
        P2c(_) => 0
      }
      endpoints.get(at)
    }
  }
}

///|
/// Report how a call to `endpoint` ended, so a load-aware balancer can move its
/// numbers. Balancers that choose without feedback ignore it.
pub fn Balancer::report(
  self : Balancer,
  endpoint : @moonsd.Endpoint,
  started_ms : Int64,
  ok : Bool,
) -> Unit {
  match self {
    P2c(picker) => picker.done(endpoint, started_ms, ok)
    _ => ()
  }
}

///|
/// The in-process dial table: an endpoint address maps to the `RpcServer` listening
/// there. It stands in for DNS resolution plus a socket dial in the in-process h2c
/// transport — a real deployment opens a connection to the address instead of
/// looking the server up here, but the resolve→balance→call path above it is the
/// same.
pub struct RpcCluster {
  servers : Map[String, @zrpc.RpcServer]
}

///|
/// An empty cluster.
pub fn RpcCluster::new() -> RpcCluster {
  { servers: Map([]), }
}

///|
/// Bind the server reachable at `endpoint`'s address.
pub fn RpcCluster::add(
  self : RpcCluster,
  endpoint : @moonsd.Endpoint,
  server : @zrpc.RpcServer,
) -> Unit {
  self.servers[endpoint.address()] = server
}

///|
/// Open a channel to the server bound at `endpoint`, or `None` if nothing is
/// reachable there (a stale registry entry pointing at a gone instance).
pub fn RpcCluster::dial(
  self : RpcCluster,
  endpoint : @moonsd.Endpoint,
) -> @zrpc.RpcChannel? {
  match self.servers.get(endpoint.address()) {
    Some(server) =>
      Some(@zrpc.RpcChannel::connect(server, authority=endpoint.address()))
    None => None
  }
}

///|
/// A load-balanced zRPC client (← go-zero's `zrpc.Client` over a discovery target):
/// it resolves a service through `Resolve`, picks a live instance with the
/// `Balancer`, dials it on the `RpcCluster`, and makes the call. The whole
/// resolve→balance→dial→call path runs per call, so instances registering or
/// deregistering between calls take effect on the next one.
pub struct LoadBalancedChannel {
  resolve : Resolve
  cluster : RpcCluster
  balancer : Balancer
  service : String
  clock : @clock.Clock
}

///|
/// Build a load-balanced channel for `service` over a `Resolve` interface, dialing
/// through `cluster` with `balancer` (round-robin by default).
pub fn LoadBalancedChannel::new(
  resolve : Resolve,
  cluster : RpcCluster,
  service : String,
  balancer~ : Balancer = Balancer::round_robin(),
  clock~ : @clock.Clock = @clock.Clock::system(),
) -> LoadBalancedChannel {
  { resolve, cluster, balancer, service, clock, }
}

///|
/// The balancer this channel chooses with, so a caller can read a load-aware
/// picker's numbers.
pub fn LoadBalancedChannel::balancer(self : LoadBalancedChannel) -> Balancer {
  self.balancer
}

///|
/// Resolve the service, pick a live instance, and dial it — the shared prelude of
/// every load-balanced call. `Unavailable` when the service has no instances or the
/// picked one is unreachable, matching the `grpc-status` a real client surfaces when
/// no subchannel is ready.
fn LoadBalancedChannel::pick_channel(
  self : LoadBalancedChannel,
) -> Result[(@moonsd.Endpoint, @zrpc.RpcChannel), @moonrpc.Status] {
  let endpoints = (self.resolve)(self.service)
  match self.balancer.pick(endpoints) {
    None => Err(@moonrpc.Status::Unavailable)
    Some(endpoint) =>
      match self.cluster.dial(endpoint) {
        Some(channel) => Ok((endpoint, channel))
        None => Err(@moonrpc.Status::Unavailable)
      }
  }
}

///|
/// Make a unary call to `path`, resolving and balancing to a live instance first.
pub fn LoadBalancedChannel::call(
  self : LoadBalancedChannel,
  path : String,
  request : Bytes,
) -> Result[Bytes, @moonrpc.Status] raise {
  let started = self.clock.now()
  match self.pick_channel() {
    Ok((endpoint, channel)) => {
      let outcome = channel.call(path, request)
      self.balancer.report(endpoint, started, outcome is Ok(_))
      outcome
    }
    Err(status) => Err(status)
  }
}

///|
/// Make a server-streaming call to `path`, resolving and balancing to a live
/// instance first.
pub fn LoadBalancedChannel::call_server_streaming(
  self : LoadBalancedChannel,
  path : String,
  request : Bytes,
) -> Result[Array[Bytes], @moonrpc.Status] raise {
  match self.pick_channel() {
    Ok((_, channel)) => channel.call_server_streaming(path, request)
    Err(status) => Err(status)
  }
}

///|
/// Make a bidirectional-streaming call to `path`, resolving and balancing to a
/// live instance first, then driving the whole `requests` exchange to completion.
pub fn LoadBalancedChannel::call_bidi_streaming(
  self : LoadBalancedChannel,
  path : String,
  requests : Array[Bytes],
) -> Result[Array[Bytes], @moonrpc.Status] raise {
  match self.pick_channel() {
    Ok((_, channel)) => channel.call_bidi_streaming(path, requests)
    Err(status) => Err(status)
  }
}
