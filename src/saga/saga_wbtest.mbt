///|
test "saga compensates completed steps in strict LIFO order on failure" {
  let log : Array[String] = []
  let store = MemorySagaStore::new()
  let saga = Saga::new("order-1", store~)
  saga.add(
    "reserve",
    () => {
      log.push("do:reserve")
      Ok(())
    },
    () => {
      log.push("undo:reserve")
      Ok(())
    },
  )
  saga.add(
    "charge",
    () => {
      log.push("do:charge")
      Ok(())
    },
    () => {
      log.push("undo:charge")
      Ok(())
    },
  )
  saga.add(
    "ship",
    () => {
      log.push("do:ship")
      Err("carrier offline")
    },
    () => {
      log.push("undo:ship")
      Ok(())
    },
  )
  let res = saga.run()
  assert_eq(res, Err("carrier offline"))
  assert_eq(saga.state(), Some(Compensated))
  assert_eq(log, [
    "do:reserve", "do:charge", "do:ship", "undo:ship", "undo:charge", "undo:reserve",
  ])
}

///|
test "barrier prevents empty compensation and dangling try" {
  let barrier = Barrier::new()
  // Cancel arrives before Try: empty compensation skipped, state latched to Cancel.
  assert_eq(barrier.enter("g1", "b1", "debit", Cancel), Skip)
  assert_eq(barrier.phase("g1", "b1", "debit"), Some(Cancel))
  // Late dangling Try arrives after Cancel: blocked.
  assert_eq(barrier.enter("g1", "b1", "debit", Try), Skip)
  assert_eq(barrier.phase("g1", "b1", "debit"), Some(Cancel))
  // Normal Try -> duplicate Try -> Cancel -> duplicate Cancel.
  assert_eq(barrier.enter("g2", "b1", "debit", Try), Proceed)
  assert_eq(barrier.enter("g2", "b1", "debit", Try), Skip)
  assert_eq(barrier.enter("g2", "b1", "debit", Cancel), Proceed)
  assert_eq(barrier.enter("g2", "b1", "debit", Cancel), Skip)
}

///|
test "outbox stages and flushes pending messages" {
  let clock = @clock.ManualClock::new(start=100L).as_clock()
  let outbox = Outbox::new(clock~)
  let _ = outbox.stage("m1", "orders.created", b"ok")
  let _ = outbox.stage("m2", "orders.failed", b"err")
  assert_eq(outbox.pending_count(), 2)
  let sent = outbox.flush(e => {
    if e.id == "m1" {
      Ok(())
    } else {
      Err("broker down")
    }
  })
  assert_eq(sent, 1)
  assert_eq(outbox.pending_count(), 0)
}
