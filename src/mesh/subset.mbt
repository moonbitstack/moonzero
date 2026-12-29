// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Metadata selector for canary/zone subset routing (← Kratos/Finagle subsets).
pub(all) struct Subset {
  labels : Map[String, String]
}

///|
pub fn Subset::new(labels : Map[String, String]) -> Subset {
  { labels, }
}

///|
/// Empty selector matching every endpoint.
pub fn Subset::any() -> Subset {
  { labels: {}, }
}

///|
/// Whether an endpoint carries all key/value pairs required by this subset.
pub fn Subset::matches(self : Subset, endpoint : @moonsd.Endpoint) -> Bool {
  for key, want in self.labels {
    match endpoint.metadata.get(key) {
      Some(actual) if actual == want => ()
      _ => return false
    }
  }
  true
}

///|
/// Filter `endpoints` to those matching `subset`.
pub fn Subset::filter(
  self : Subset,
  endpoints : Array[@moonsd.Endpoint],
) -> Array[@moonsd.Endpoint] {
  endpoints.filter(ep => self.matches(ep))
}
