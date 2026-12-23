///|
test "moonzero formal laws" {
  assert_eq(@laws.clamp_error_permille(-1), 0)
  assert_eq(@laws.clamp_error_permille(12000), 10000)
  assert_eq(@laws.clamp_error_permille(500), 500)
  assert_true(@laws.should_trip_breaker(5, 5))
  assert_false(@laws.should_trip_breaker(4, 5))
  assert_eq(@laws.load_shed_headroom(10, 100), 90)
  assert_eq(@laws.zero_inflight_full_headroom(100), 100)
  assert_eq(@laws.zero_inflight_full_headroom(1), 1)
}
