///|
/// Fixed-window rate-limit middleware over the process-local limiter: account for each
/// HTTP request under `key` and answer `429 Too Many Requests` once the key is over
/// quota for the current window, otherwise delegating to the wrapped app. The limiter
/// is captured once per assembly, so its windows are shared across every request this
/// layer serves — but only within this process; use `period_limit_with` with
/// `moonbitstack/moonredis/limit` to share them across replicas. Non-HTTP scopes pass
/// through untouched.
pub fn period_limit(
  limiter : @limit.PeriodLimit,
  clock : @clock.Clock,
  key~ : String = "global",
  refusal~ : Refusal = too_many,
) -> Middleware {
  inner => {
    (scope, receive, send) => {
      match scope {
        Http(_) =>
          match limiter.take(key, clock.now()) {
            PeriodOverQuota =>
              for event in refusal.events() {
                send(event)
              }
            _ => inner(scope, receive, send)
          }
        _ => inner(scope, receive, send)
      }
    }
  }
}

///|
/// Fixed-window rate-limit middleware over any `@limit.PeriodLimiter` (local or distributed).
pub fn period_limit_with(
  limiter : &@limit.PeriodLimiter,
  clock : @clock.Clock,
  key~ : String = "global",
  refusal~ : Refusal = too_many,
) -> Middleware {
  inner => {
    (scope, receive, send) => {
      match scope {
        Http(_) => {
          let outcome = limiter.take(key, clock.now()) catch {
            _ => PeriodAllowed
          }
          match outcome {
            PeriodOverQuota =>
              for event in refusal.events() {
                send(event)
              }
            _ => inner(scope, receive, send)
          }
        }
        _ => inner(scope, receive, send)
      }
    }
  }
}
