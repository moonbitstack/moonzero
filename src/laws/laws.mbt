///|
pub fn clamp_error_permille(
  rate : Int32,
) -> Int32 where {
  proof_ensure: r => valid_error_permille(r),
} {
  if rate < 0 {
    0
  } else if rate > 10000 {
    10000
  } else {
    rate
  }
}

///|
#proof_pure
pub fn should_trip_breaker(failures : Int32, threshold : Int32) -> Bool {
  threshold >= 1 && failures >= threshold
}

///|
pub fn load_shed_headroom(
  inflight : Int32,
  max_inflight : Int32,
) -> Int32 where {
  proof_require: max_inflight >= 1 && inflight >= 0 && inflight <= max_inflight,
  proof_ensure: r => r >= 0 && inflight + r == max_inflight,
} {
  max_inflight - inflight
}

///|
pub fn zero_inflight_full_headroom(
  max_inflight : Int32,
) -> Int32 where {
  proof_require: max_inflight >= 1 && max_inflight <= 1000000,
  proof_ensure: r => r == max_inflight,
} {
  max_inflight - 0
}
