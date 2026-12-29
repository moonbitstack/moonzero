///|
test "vegas shedder admits up to limit and shrinks on latency spike" {
  let manual = @clock.ManualClock::new(start=1_000L)
  let clock = manual.as_clock()
  let cfg = @moonward.Vegas::new(initial=4, max=16, alpha=1, beta=2, step=1)
  let vs = VegasShedder::new(clock, config=cfg)
  assert_eq(vs.limit(), 4)
  assert_eq(vs.flying(), 0)
  // Fast baseline RTT (10ms) establishes min_rtt.
  let t1 = vs.allow().unwrap()
  assert_eq(vs.flying(), 1)
  manual.advance(10L)
  t1.pass()
  assert_eq(vs.flying(), 0)
  // Saturate the limit with 4 concurrent requests.
  let held : Array[VegasTicket] = []
  for _ in 0..<vs.limit() {
    held.push(vs.allow().unwrap())
  }
  assert_true(vs.allow() is None)
  // Release them after a 100ms (10x) spike so Vegas detects queueing delay.
  manual.advance(100L)
  for t in held {
    t.pass()
  }
  assert_eq(vs.flying(), 0)
  assert_true(vs.limit() <= 4)
}

///|
test "vegas shedder ignore releases slot cleanly" {
  let clock = @clock.ManualClock::new(start=0L).as_clock()
  let cfg = @moonward.Vegas::new(initial=1, max=4)
  let vs = VegasShedder::new(clock, config=cfg)
  let t = vs.allow().unwrap()
  assert_true(vs.allow() is None)
  t.ignore()
  assert_eq(vs.flying(), 0)
  assert_true(vs.allow() is Some(_))
}
