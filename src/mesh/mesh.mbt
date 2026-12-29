// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Client-side service mesh combining `@moonsd` endpoint lists, metadata
/// `Subset` canary routing, `@moonpool.OutlierDetector` passive ejection,
/// and `@moonpool.RoundRobin` selection.
pub struct ClientMesh {
  clock : @clock.Clock
  outlier_config : @moonpool.OutlierConfig
  detectors : Map[String, Int32]
  mut detector : @moonpool.OutlierDetector?
  balancer : @moonpool.RoundRobin
}

///|
pub fn ClientMesh::new(
  clock~ : @clock.Clock = @clock.Clock::system(),
  outlier_config~ : @moonpool.OutlierConfig = @moonpool.outlier_config,
) -> ClientMesh {
  {
    clock,
    outlier_config,
    detectors: {},
    detector: None,
    balancer: @moonpool.RoundRobin::new(),
  }
}

///|
/// Ensure the underlying `@moonpool.OutlierDetector` covers all `endpoints`.
fn ClientMesh::ensure_detector(
  self : ClientMesh,
  endpoints : Array[@moonsd.Endpoint],
) -> @moonpool.OutlierDetector {
  for ep in endpoints {
    if !self.detectors.contains(ep.id) {
      self.detectors[ep.id] = self.detectors.length()
    }
  }
  match self.detector {
    Some(det) if det.host_count() >= self.detectors.length() => det
    _ => {
      let det = @moonpool.OutlierDetector::new(
        if self.detectors.length() < 1 {
          1
        } else {
          self.detectors.length()
        },
        config=self.outlier_config,
        now=self.clock.now() * 1_000_000L,
      )
      self.detector = Some(det)
      det
    }
  }
}

///|
/// Pick a healthy endpoint matching `subset`, skipping hosts currently ejected
/// by the outlier detector (falling back to all matching endpoints if all are
/// ejected).
pub fn ClientMesh::pick(
  self : ClientMesh,
  endpoints : Array[@moonsd.Endpoint],
  subset~ : Subset = Subset::any(),
) -> @moonsd.Endpoint? {
  let matched = subset.filter(endpoints)
  if matched.is_empty() {
    return None
  }
  let det = self.ensure_detector(matched)
  let now_ns = self.clock.now() * 1_000_000L
  let healthy : Array[@moonsd.Endpoint] = []
  for ep in matched {
    match self.detectors.get(ep.id) {
      Some(idx) if !det.is_ejected(idx, now_ns) => healthy.push(ep)
      None => healthy.push(ep)
      _ => ()
    }
  }
  let pool = if healthy.is_empty() { matched } else { healthy }
  let chosen = self.balancer.pick(pool.length())
  pool.get(chosen)
}

///|
/// Record the outcome of a call to `endpoint` so repeated failures trigger
/// passive outlier ejection.
pub fn ClientMesh::report(
  self : ClientMesh,
  endpoint : @moonsd.Endpoint,
  error_class : @moonward.ErrorClass?,
) -> Unit {
  let det = self.ensure_detector([endpoint])
  let now_ns = self.clock.now() * 1_000_000L
  match self.detectors.get(endpoint.id) {
    Some(idx) =>
      match error_class {
        None => {
          let _ = det.record(idx, true, now_ns)
        }
        Some(ec) => {
          let _ = det.record_class(idx, ec, now_ns)
        }
      }
    None => ()
  }
}

///|
/// Check whether `endpoint` is currently ejected.
pub fn ClientMesh::is_ejected(
  self : ClientMesh,
  endpoint : @moonsd.Endpoint,
) -> Bool {
  match (self.detector, self.detectors.get(endpoint.id)) {
    (Some(det), Some(idx)) => det.is_ejected(idx, self.clock.now() * 1_000_000L)
    _ => false
  }
}
