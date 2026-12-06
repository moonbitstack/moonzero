///|
/// A token-bucket rate limiter kept in this process: the bucket holds up to
/// `burst` tokens and refills continuously at `rate` a second, and each admitted
/// request spends one. Every decision is a function of the state and `now`, so the
/// limiter is testable without a real clock.
///
/// The bucket is local, so N replicas admit N times the rate.
/// `moonbitstack/moonredis/limit` provides the same limiter with its bucket in redis
/// and is what a fleet should run; this one serves a single process, and is what a
/// Redis limiter itself falls back to when redis is unreachable (← go-zero's
/// `rescueLimiter`).
pub struct TokenBucket {
  bucket : @moonward.Bucket
}

///|
/// Build a bucket admitting `rate` requests per second on average with room for a
/// `burst` of that many back-to-back (default `burst = rate`). It starts full at
/// time `now`, in milliseconds.
///
/// The bucket is moonward's; this keeps go-zero's shape and its millisecond clock.
/// A capacity below one token is raised to one, because a bucket that can never hold
/// a whole token admits nothing at all — which is what a fractional `rate` with no
/// `burst` used to give.
pub fn TokenBucket::new(
  rate : Double,
  burst~ : Double = -1.0,
  now~ : Int64 = 0,
) -> TokenBucket {
  {
    bucket: @moonward.Bucket::new(
      rate,
      burst=if burst <= 0.0 { 0.0 } else { burst },
      now=nanos(now),
    ),
  }
}

///|
/// Try to admit one request at time `now`. Returns `true` when admitted, `false`
/// when the bucket is empty.
pub fn TokenBucket::allow(self : TokenBucket, now : Int64) -> Bool {
  self.allow_n(1.0, now)
}

///|
/// Try to admit a request costing `n` tokens at time `now`. Returns `false`
/// (spending nothing) when fewer than `n` tokens are available.
pub fn TokenBucket::allow_n(
  self : TokenBucket,
  n : Double,
  now : Int64,
) -> Bool {
  self.bucket.take(nanos(now), n~)
}

///|
/// The (fractional) number of tokens currently available at `now`. Useful for
/// metrics and tests.
pub fn TokenBucket::available(self : TokenBucket, now : Int64) -> Double {
  self.bucket.tokens(nanos(now))
}

///|
pub(open) trait TokenLimiter {
  async fn allow(Self, Int64) -> Bool
}

///|
pub impl TokenLimiter for TokenBucket with fn allow(self, now) {
  TokenBucket::allow(self, now)
}

///|
/// A millisecond reading as the nanoseconds moonward's clock is read in.
fn nanos(ms : Int64) -> Int64 {
  ms * 1_000_000L
}
