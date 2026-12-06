///|
/// The outcome of a `PeriodLimit.take` (← go-zero's period-limit result codes): a
/// request within quota, the one that reaches it exactly (still admitted), or one
/// beyond it (rejected).
#derive(Eq, Debug)
pub(all) enum PeriodResult {
  PeriodAllowed
  PeriodHitQuota
  PeriodOverQuota
}

///|
/// A fixed-window rate limiter kept in this process: each key may make up to `quota`
/// requests per `period`, counted by one moonward `Period` per key. A key's window
/// opens on its first request, or with `align` on a multiple of the period
/// (← go-zero's `Align()`), and starts again once the period has passed.
///
/// The window is local, so N replicas admit N quotas. `moonbitstack/moonredis/limit`
/// provides the same limiter with its window in redis and is what a fleet should run;
/// this one is for a single process, and for the fallback a caller wants when redis
/// is unreachable.
pub struct PeriodLimit {
  period : @moondate.Span
  quota : Int32
  align : Bool
  windows : Map[String, @moonward.Period]
}

///|
/// A limiter admitting `quota` requests per `period_secs` seconds, per key.
pub fn PeriodLimit::new(
  period_secs~ : Int32,
  quota~ : Int32,
  align~ : Bool = false,
) -> PeriodLimit {
  {
    period: @moondate.Span::new(seconds=period_secs.to_int64()),
    quota,
    align,
    windows: {},
  }
}

///|
/// Account for one request under `key` at `now`, in milliseconds, and report its
/// outcome: `PeriodAllowed` below quota, `PeriodHitQuota` at exactly the quota (the
/// last admitted request), and `PeriodOverQuota` beyond it.
pub fn PeriodLimit::take(
  self : PeriodLimit,
  key : String,
  now : Int64,
) -> PeriodResult {
  let window = match self.windows.get(key) {
    Some(window) => window
    None => {
      let fresh = @moonward.Period::new(
        self.quota,
        self.period,
        align=self.align,
      )
      self.windows[key] = fresh
      fresh
    }
  }
  match window.take(now * 1_000_000L) {
    Under => PeriodAllowed
    Hit => PeriodHitQuota
    Over => PeriodOverQuota
  }
}

///|
pub(open) trait PeriodLimiter {
  async fn take(Self, String, Int64) -> PeriodResult
}

///|
pub impl PeriodLimiter for PeriodLimit with fn take(self, key, now) {
  PeriodLimit::take(self, key, now)
}

///|
pub extend PeriodResult with Debug::{to_repr}

///|
pub extend PeriodResult with Eq::{not_equal, equal}
