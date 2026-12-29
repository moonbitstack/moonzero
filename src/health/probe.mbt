// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Criticality level of a health probe in the readiness tree.
#derive(Eq, Debug)
pub(all) enum Criticality {
  /// Failure marks `/readyz` unhealthy (`503`) so load balancers stop routing.
  Critical
  /// Failure marks `/readyz` `Degraded` (`200`) without pulling traffic.
  NonCritical
}

///|
/// Result of evaluating a single probe.
#derive(Eq, Debug)
pub(all) enum ProbeStatus {
  Up
  Degraded(String)
  Down(String)
}

///|
/// Open contract for custom dependency health probes.
pub(open) trait Probe {
  fn name(Self) -> String
  fn criticality(Self) -> Criticality
  fn check(Self) -> ProbeStatus
}

///|
/// Simple closure-backed probe implementation.
pub struct FnProbe {
  probe_name : String
  probe_crit : Criticality
  check_fn : () -> ProbeStatus
}

///|
pub fn FnProbe::new(
  name : String,
  check : () -> ProbeStatus,
  criticality~ : Criticality = Critical,
) -> FnProbe {
  { probe_name: name, probe_crit: criticality, check_fn: check, }
}

///|
pub impl Probe for FnProbe with fn name(self) {
  self.probe_name
}

///|
pub impl Probe for FnProbe with fn criticality(self) {
  self.probe_crit
}

///|
pub impl Probe for FnProbe with fn check(self) {
  (self.check_fn)()
}

///|
/// Snapshot of a single probe check result.
#derive(Eq, Debug)
pub(all) struct ProbeReport {
  name : String
  criticality : Criticality
  status : ProbeStatus
}
