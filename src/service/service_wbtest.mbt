///|
async test "a service group runs every member and returns when they finish" {
  let group = ServiceGroup::new()
  let seen : Ref[Int32] = { val: 0, }
  group.add_fn("first", () => {
    @async.sleep(1)
    seen.val = seen.val + 1
  })
  group.add_fn("second", () => {
    @async.sleep(2)
    seen.val = seen.val + 2
  })
  assert_eq(group.names(), ["first", "second"])
  group.start()
  assert_eq(seen.val, 3)
}

///|
suberror Failure {
  Failure(String)
}

///|
async test "one failing member stops the whole group" {
  let group = ServiceGroup::new()
  let survived : Ref[Bool] = { val: true, }
  group.add_fn("slow", () => {
    @async.sleep(5_000)
    survived.val = false
  })
  group.add_fn("broken", () => {
    @async.sleep(1)
    raise Failure("died")
  })
  let outcome = try {
    group.start()
    Ok(0)
  } catch {
    Failure(_) => Err(1)
    _ => Err(-1)
  }
  assert_eq(outcome, Err(1))
  // The slow member was cancelled rather than left running behind a failed start.
  assert_eq(survived.val, true)
}

///|
async test "service group drives moondi OnStart and OnStop on clean exit" {
  let events : Array[String] = []
  let mod_ = @moondi.di_module()
    .on_start("init", _ => events.push("start"))
    .on_stop("close", err => {
      let tag = match err {
        Some(_) => "err"
        None => "ok"
      }
      events.push("stop:" + tag)
    })
  let c = @moondi.Container::of([mod_])
  let group = ServiceGroup::new().with_container(c)
  group.add_fn("worker", () => events.push("run"))
  group.start()
  assert_eq(events, ["start", "run", "stop:ok"])
}

///|
async test "service group passes failure to moondi OnStop on service error" {
  let events : Array[String] = []
  let mod_ = @moondi.di_module()
    .on_start("init", _ => events.push("start"))
    .on_stop("close", err => {
      let tag = match err {
        Some(_) => "err"
        None => "ok"
      }
      events.push("stop:" + tag)
    })
  let c = @moondi.Container::of([mod_])
  let group = ServiceGroup::new().with_container(c)
  group.add_fn("boom", () => raise Failure("boom"))
  let outcome = try {
    group.start()
    Ok(())
  } catch {
    e => Err(e)
  }
  assert_true(outcome is Err(_))
  assert_eq(events, ["start", "stop:err"])
}
