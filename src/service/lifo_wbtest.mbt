///|
async test "service group start_ordered rolls back in strict LIFO order" {
  let log : Array[String] = []
  let group = ServiceGroup::new()
  group.add_managed("db", () => log.push("start:db"), () => log.push("stop:db"))
  group.add_managed("cache", () => log.push("start:cache"), () => {
    log.push("stop:cache")
  })
  group.add_managed(
    "rpc",
    () => {
      log.push("start:rpc")
      raise Failure("bind failed")
    },
    () => log.push("stop:rpc"),
  )
  let mut caught = false
  group.start_ordered() catch {
    _ => caught = true
  }
  assert_true(caught)
  assert_eq(log, [
    "start:db", "start:cache", "start:rpc", "stop:cache", "stop:db",
  ])
}

///|
async test "service group stop_all executes in strict LIFO order" {
  let log : Array[String] = []
  let group = ServiceGroup::new()
  group.add_managed("a", () => (), () => log.push("stop:a"))
  group.add_managed("b", () => (), () => log.push("stop:b"))
  group.add_managed("c", () => (), () => log.push("stop:c"))
  group.stop_all()
  assert_eq(log, ["stop:c", "stop:b", "stop:a"])
}
