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

///|
/// Clamp a Vegas adaptive concurrency limit into `[min_limit, max_limit]`.
pub fn clamp_vegas_limit(
  limit : Int32,
  min_limit : Int32,
  max_limit : Int32,
) -> Int32 where {
  proof_require: min_limit >= 1 && min_limit <= max_limit,
  proof_ensure: r => r >= min_limit && r <= max_limit,
} {
  if limit < min_limit {
    min_limit
  } else if limit > max_limit {
    max_limit
  } else {
    limit
  }
}

///|
/// LIFO reverse index bijection for `ServiceGroup` graceful shutdown:
/// `lifo_index(n, i) = n - 1 - i` maps `[0, n)` strictly onto `[0, n)` and is
/// its own inverse.
pub fn lifo_index(
  count : Int32,
  step : Int32,
) -> Int32 where {
  proof_require: count >= 1 && step >= 0 && step < count,
  proof_ensure: r => r >= 0 && r < count && count - 1 - r == step,
} {
  count - 1 - step
}

///|
/// Shutdown drain step never lets `in_flight` drop below zero.
pub fn drain_step(
  in_flight : Int32,
) -> Int32 where {
  proof_require: in_flight >= 0,
  proof_ensure: r => r >= 0 && r <= in_flight,
} {
  if in_flight > 0 {
    in_flight - 1
  } else {
    0
  }
}

///|
/// Rollback prefix count when service `failed_at` fails to start equals
/// `failed_at`, covering exactly services `[0, failed_at)`.
pub fn rollback_count(
  failed_at : Int32,
  total : Int32,
) -> Int32 where {
  proof_require: total >= 1 && failed_at >= 0 && failed_at < total,
  proof_ensure: r => r >= 0 && r < total && r == failed_at,
} {
  failed_at
}

///|
/// Pure barrier transition guard over encoded phases:
/// `0 = None`, `1 = Try`, `2 = Confirm`, `3 = Cancel`.
/// Ensures an empty compensation (`existing == 0 && incoming == 3`) never
/// proceeds (`false`) and latches state to `Cancel` (`3`).
pub fn barrier_empty_cancel_safe(
  existing : Int32,
  incoming : Int32,
) -> Bool where {
  proof_require: existing >= 0 &&
  existing <= 3 &&
  incoming >= 1 &&
  incoming <= 3,
  proof_ensure: proceed => !(existing == 0 && incoming == 3 && proceed),
} {
  if existing == 0 && incoming == 1 {
    true
  } else if existing == 1 && (incoming == 2 || incoming == 3) {
    true
  } else {
    false
  }
}

///|
/// Pure barrier dangling-try guard: a late `Try` (`incoming == 1`) arriving
/// after `Cancel` (`existing == 3`) or `Confirm` (`existing == 2`) is always
/// rejected.
pub fn barrier_dangling_try_blocked(
  existing : Int32,
  incoming : Int32,
) -> Bool where {
  proof_require: existing >= 0 &&
  existing <= 3 &&
  incoming >= 1 &&
  incoming <= 3,
  proof_ensure: proceed => !(existing >= 2 && incoming == 1 && proceed),
} {
  if existing == 0 && incoming == 1 {
    true
  } else if existing == 1 && (incoming == 2 || incoming == 3) {
    true
  } else {
    false
  }
}

///|
/// Period limit remaining quota never goes negative or exceeds `quota`.
pub fn period_quota_remaining(
  used : Int32,
  quota : Int32,
) -> Int32 where {
  proof_require: quota >= 0 && used >= 0,
  proof_ensure: r => {
    r >= 0 &&
    r <= quota &&
    (if used >= quota { r == 0 } else { r + used == quota })
  },
} {
  if used >= quota {
    0
  } else {
    quota - used
  }
}

///|
/// Pure barrier idempotency guard: a duplicate `Confirm` (`incoming == 2`)
/// after `Confirm` (`existing == 2`) is always rejected so confirmation runs
/// at most once.
pub fn barrier_confirm_idempotent(
  existing : Int32,
  incoming : Int32,
) -> Bool where {
  proof_require: existing >= 0 &&
  existing <= 3 &&
  incoming >= 1 &&
  incoming <= 3,
  proof_ensure: proceed => !(existing == 2 && incoming == 2 && proceed),
} {
  if existing == 0 && incoming == 1 {
    true
  } else if existing == 1 && (incoming == 2 || incoming == 3) {
    true
  } else {
    false
  }
}
