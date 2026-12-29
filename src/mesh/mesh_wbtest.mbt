///|
test "mesh subset routes only to matching canary metadata" {
  let clock = @clock.ManualClock::new(start=0L).as_clock()
  let mesh = ClientMesh::new(clock~)
  let stable = @moonsd.Endpoint::new("127.0.0.1", 8001, id="s1", metadata={
    "version": "v1",
  })
  let canary = @moonsd.Endpoint::new("127.0.0.1", 8002, id="c1", metadata={
    "version": "canary",
  })
  let picked = mesh.pick(
    [stable, canary],
    subset=Subset::new({ "version": "canary" }),
  )
  assert_eq(picked.map(ep => ep.id), Some("c1"))
}

///|
test "hedge_call fails over on retryable error and stops on refused" {
  let policy = HedgePolicy::default()
  let mut calls = 0
  let ok = hedge_call(policy, idx => {
    calls = calls + 1
    if idx == 0 {
      Err(Broken)
    } else {
      Ok("backup")
    }
  })
  assert_eq(ok, Ok("backup"))
  assert_eq(calls, 2)

  let mut calls2 = 0
  let refused : Result[String, @moonward.ErrorClass] = hedge_call(policy, _idx => {
    calls2 = calls2 + 1
    Err(Refused)
  })
  assert_eq(refused, Err(Refused))
  assert_eq(calls2, 1)
}
