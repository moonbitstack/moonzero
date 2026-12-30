// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Overall health state computed across a probe tree.
#derive(Eq, Debug)
pub(all) enum HealthState {
  Ready
  Degraded
  NotReady
}

///|
/// Full readiness evaluation report.
#derive(Eq, Debug)
pub(all) struct HealthReport {
  state : HealthState
  probes : Array[ProbeReport]
}

///|
/// HTTP status code for this readiness report (`200` for Ready/Degraded,
/// `503` for NotReady).
pub fn HealthReport::http_status(self : HealthReport) -> Int32 {
  match self.state {
    Ready | Degraded => 200
    NotReady => 503
  }
}

///|
/// Serialize as a concise JSON document.
pub fn HealthReport::to_json(self : HealthReport) -> Json {
  let state_str = match self.state {
    Ready => "ready"
    Degraded => "degraded"
    NotReady => "not_ready"
  }
  let checks : Map[String, Json] = Map([])
  for p in self.probes {
    let status_str = match p.status {
      Up => "up"
      Degraded(msg) => "degraded: " + msg
      Down(msg) => "down: " + msg
    }
    checks[p.name] = Json::object({
      "critical": Json::boolean(p.criticality == Critical),
      "status": Json::string(status_str),
    })
  }
  Json::object({
    "state": Json::string(state_str),
    "probes": Json::object(checks),
  })
}

///|
/// Hierarchical health checker combining `Critical` and `NonCritical` probes
/// with a TTL result cache to prevent probe storms, plus a manual shutdown
/// latch that flips `/readyz` to `503` during graceful drain.
pub struct HealthTree {
  probes : Array[&Probe]
  clock : @clock.Clock
  ttl_ms : Int64
  mut cached : HealthReport?
  mut cached_at : Int64
  mut draining : Bool
}

///|
pub fn HealthTree::new(
  clock~ : @clock.Clock = @clock.Clock::system(),
  ttl_ms~ : Int64 = 1_000L,
) -> HealthTree {
  { probes: [], clock, ttl_ms, cached: None, cached_at: 0L, draining: false, }
}

///|
/// Register a probe and invalidate any cached report.
pub fn HealthTree::add(self : HealthTree, probe : &Probe) -> Unit {
  self.probes.push(probe)
  self.cached = None
}

///|
/// Latch the tree into draining mode so `/readyz` immediately reports `503`.
pub fn HealthTree::set_draining(self : HealthTree, draining : Bool) -> Unit {
  self.draining = draining
  self.cached = None
}

///|
/// Check whether the process is draining traffic.
pub fn HealthTree::is_draining(self : HealthTree) -> Bool {
  self.draining
}

///|
/// Evaluate all probes (reusing the cached report while within `ttl_ms`).
pub fn HealthTree::evaluate(self : HealthTree) -> HealthReport {
  if self.draining {
    return { state: NotReady, probes: [], }
  }
  let now = self.clock.now()
  match self.cached {
    Some(report) if now - self.cached_at < self.ttl_ms => return report
    _ => ()
  }
  let reports : Array[ProbeReport] = []
  let mut state : HealthState = Ready
  for probe in self.probes {
    let status = probe.check()
    let crit = probe.criticality()
    match (crit, status) {
      (Critical, Down(_)) => state = NotReady
      (Critical, Degraded(_))
      | (NonCritical, Down(_))
      | (NonCritical, Degraded(_)) => if state == Ready { state = Degraded }
      (_, Up) => ()
    }
    reports.push({ name: probe.name(), criticality: crit, status, })
  }
  let report : HealthReport = { state, probes: reports, }
  self.cached = Some(report)
  self.cached_at = now
  report
}

///|
/// Export a standard ASGI app serving `/livez` (always 200 while alive) and
/// `/readyz` (200 Ready/Degraded, 503 NotReady/draining).
pub fn HealthTree::to_asgi(self : HealthTree) -> @moonasgi.AsgiApp {
  (scope, _receive, send) => {
    match scope {
      Http(hs) => {
        let (status, body) = match hs.path {
          "/livez" => (200, "{\"state\":\"alive\"}")
          "/readyz" => {
            let report = self.evaluate()
            (report.http_status(), @moonjson.dumps(report.to_json()))
          }
          _ => (404, "{\"error\":\"not found\"}")
        }
        send(
          @moonasgi.Event::HttpResponseStart(
            status~,
            headers=[("content-type", "application/json")],
            trailers=false,
          ),
        )
        send(
          @moonasgi.Event::HttpResponseBody(
            body=@utf8.encode(body),
            more_body=false,
          ),
        )
      }
      _ => ()
    }
  }
}
