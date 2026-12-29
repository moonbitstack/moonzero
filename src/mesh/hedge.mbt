// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Hedged request policy for idempotent calls to shave tail latency.
pub(all) struct HedgePolicy {
  max_attempts : Int32
  retry_on : Array[@moonward.ErrorClass]
}

///|
pub fn HedgePolicy::default() -> HedgePolicy {
  { max_attempts: 2, retry_on: [Exceeded, Broken], }
}

///|
/// Whether an error class is eligible for hedged failover.
pub fn HedgePolicy::should_hedge(
  self : HedgePolicy,
  err_class : @moonward.ErrorClass,
) -> Bool {
  self.retry_on.contains(err_class)
}

///|
/// Run an idempotent operation up to `max_attempts` times, moving to the next
/// hedged attempt whenever the previous returns a retryable error class.
pub fn[T] hedge_call(
  policy : HedgePolicy,
  attempt : (Int32) -> Result[T, @moonward.ErrorClass],
) -> Result[T, @moonward.ErrorClass] {
  let limit = if policy.max_attempts < 1 { 1 } else { policy.max_attempts }
  let mut last_err : @moonward.ErrorClass = Broken
  for i = 0; i < limit; i = i + 1 {
    match attempt(i) {
      Ok(val) => return Ok(val)
      Err(ec) => {
        last_err = ec
        if !policy.should_hedge(ec) {
          return Err(ec)
        }
      }
    }
  }
  Err(last_err)
}
