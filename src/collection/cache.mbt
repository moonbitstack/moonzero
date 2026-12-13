///|
/// A cache with a size limit and an optional expiry: reads move an entry to the
/// front, and the least recently used entry is the one evicted when the limit is
/// reached.
///
/// Backed by `moonbitstack/moonkart`'s LRU cache, preserving explicit clock
/// injection, per-entry TTL, and most-recent-first `keys()`.
pub struct Cache[K, V] {
  limit : Int32
  ttl_ms : Int64
  inner : @moonkart.Cache[K, V]
  recency : Array[K]
}

///|
/// A cache holding at most `limit` entries, each valid for `ttl_ms` milliseconds
/// (`0` for no expiry), reading time from `clock`.
///
/// # Parameters
/// - `limit` : entries kept before the least recently used is evicted
/// - `ttl_ms` : how long an entry stays valid, `0` for forever
/// - `clock` : the time source an expiry is measured against
pub fn[K : Hash + Eq, V] Cache::new(
  limit~ : Int32 = 1024,
  ttl_ms~ : Int64 = 0L,
  clock~ : @clock.Clock = @clock.Clock::system(),
) -> Cache[K, V] {
  let cap = if limit < 1 { 1 } else { limit }
  let inner = if ttl_ms > 0L {
    @moonkart.lru_cache(
      cap=cap.to_int64(),
      clock=() => clock.now(),
      expiry=@moonkart.ttl(ttl_ms),
    )
  } else {
    @moonkart.lru_cache(cap=cap.to_int64(), clock=() => clock.now())
  }
  { limit: cap, ttl_ms, inner, recency: [], }
}

///|
/// How many entries are held, expired ones included until they are read.
pub fn[K, V] Cache::len(self : Cache[K, V]) -> Int32 {
  self.inner.size().to_int()
}

///|
/// The configured limit.
pub fn[K, V] Cache::limit(self : Cache[K, V]) -> Int32 {
  self.limit
}

///|
fn[K : Eq, V] Cache::remove_recency(self : Cache[K, V], key : K) -> Unit {
  for i = self.recency.length() - 1; i >= 0; i = i - 1 {
    if self.recency[i] == key {
      let _ = self.recency.remove(i)
    }
  }
}

///|
fn[K : Eq, V] Cache::touch(self : Cache[K, V], key : K) -> Unit {
  self.remove_recency(key)
  self.recency.insert(0, key)
}

///|
/// Remove `key` from both the entries and the recency list.
pub fn[K : Hash + Eq, V] Cache::remove(self : Cache[K, V], key : K) -> Unit {
  let _ = self.inner.remove(key)
  self.remove_recency(key)
}

///|
/// Store `value` under `key`, evicting the least recently used entry when the
/// cache is full. Storing an existing key refreshes its value, its expiry and its
/// place in the recency list.
pub fn[K : Hash + Eq, V] Cache::set(
  self : Cache[K, V],
  key : K,
  value : V,
) -> Unit {
  self.set_until(key, value, self.ttl_ms)
}

///|
/// Store `value` under `key` with its own lifetime in milliseconds; `0` means it
/// never expires.
pub fn[K : Hash + Eq, V] Cache::set_until(
  self : Cache[K, V],
  key : K,
  value : V,
  ttl_ms : Int64,
) -> Unit {
  if ttl_ms > 0L {
    self.inner.set(key, value, expire_after=ttl_ms)
  } else {
    self.inner.set(key, value)
  }
  self.touch(key)
  while self.recency.length() > self.limit {
    let _ = self.recency.pop()
  }
}

///|
/// The value under `key` if it is there and still valid. Reading moves the entry
/// to the front of the recency list; an expired one is dropped.
pub fn[K : Hash + Eq, V] Cache::get(self : Cache[K, V], key : K) -> V? {
  match self.inner.get(key) {
    Some(value) => {
      self.touch(key)
      Some(value)
    }
    None => {
      self.remove_recency(key)
      None
    }
  }
}

///|
/// Whether a valid value is under `key`, without changing the recency order.
pub fn[K : Hash + Eq, V] Cache::contains(self : Cache[K, V], key : K) -> Bool {
  self.inner.peek(key) is Some(_)
}

///|
/// The keys in recency order, most recent first, expired ones excluded.
pub fn[K : Hash + Eq, V] Cache::keys(self : Cache[K, V]) -> Array[K] {
  let out : Array[K] = []
  for key in self.recency {
    if self.inner.peek(key) is Some(_) {
      out.push(key)
    }
  }
  out
}
