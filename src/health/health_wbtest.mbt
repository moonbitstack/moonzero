///|
test "health tree degrades on non-critical failure and fails on critical" {
  let manual = @clock.ManualClock::new(start=0L)
  let clock = manual.as_clock()
  let tree = HealthTree::new(clock~, ttl_ms=500L)
  let cache_up : Ref[Bool] = { val: false, }
  let db_up : Ref[Bool] = { val: true, }
  tree.add(
    FnProbe::new(
      "cache",
      () => if cache_up.val { Up } else { Down("timeout") },
      criticality=NonCritical,
    ),
  )
  tree.add(
    FnProbe::new(
      "db",
      () => if db_up.val { Up } else { Down("connection refused") },
      criticality=Critical,
    ),
  )
  let r1 = tree.evaluate()
  assert_eq(r1.state, Degraded)
  assert_eq(r1.http_status(), 200)
  // Cached within TTL even if db goes down.
  db_up.val = false
  assert_eq(tree.evaluate().state, Degraded)
  // After TTL expires, critical failure flips readiness to NotReady (503).
  manual.advance(500L)
  let r2 = tree.evaluate()
  assert_eq(r2.state, NotReady)
  assert_eq(r2.http_status(), 503)
  // Draining latch immediately reports 503.
  db_up.val = true
  tree.set_draining(true)
  assert_eq(tree.evaluate().http_status(), 503)
}

///|
test "health report json includes state and probe entries" {
  let clock = @clock.ManualClock::new(start=0L).as_clock()
  let tree = HealthTree::new(clock~, ttl_ms=0L)
  tree.add(FnProbe::new("db", () => Up))
  let report = tree.evaluate()
  assert_eq(report.http_status(), 200)
  let text = report.to_json().stringify()
  assert_true(text.contains("\"state\":\"ready\""))
  assert_true(text.contains("\"db\""))
  let _ = tree.to_asgi()
}
