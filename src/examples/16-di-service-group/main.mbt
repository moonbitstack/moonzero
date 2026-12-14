///|
async fn main {
  let events : Array[String] = []
  let dsn_key : @moondi.Key[String] = @moondi.key("dsn")
  let mod_ = @moondi.di_module()
    .provide(dsn_key, _ => "sqlite://:memory:", lifetime=Singleton)
    .on_start("db-warm", scope => events.push("start:" + scope[dsn_key]))
    .on_stop("db-close", _ => events.push("stop"))
  let container = @moondi.Container::of([mod_])
  let group = @moonzero.ServiceGroup::new().with_container(container)
  group.add_fn("http", () => {
    @async.sleep(1)
    let scope = group.open_di_scope().unwrap()
    events.push("serve:" + scope[dsn_key])
    scope.close()
  })
  group.start()
  let summary = events.join(",")
  println("moonzero 16-di-service-group: \{summary}")
}
