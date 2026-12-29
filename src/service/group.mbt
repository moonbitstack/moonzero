///|
/// One service in a group: a name, so a failure can say which one it was, the
/// body that runs it, and an optional graceful-shutdown hook executed in strict
/// LIFO order on stop or startup rollback.
pub(all) struct Service {
  name : String
  start : async () -> Unit
  stop : (async () -> Unit)?
}

///|
/// A named service with no explicit shutdown hook.
pub fn Service::new(name : String, start : async () -> Unit) -> Service {
  { name, start, stop: None, }
}

///|
/// A named service with an explicit shutdown hook executed on LIFO teardown.
pub fn Service::with_stop(
  name : String,
  start : async () -> Unit,
  stop : async () -> Unit,
) -> Service {
  { name, start, stop: Some(stop), }
}

///|
/// Several services run as one process (← go-zero's `service.Group`).
///
/// Every service is a task that runs until it returns or is cancelled, so a server
/// loop and a background refresher share one lifetime: when the first fails, the
/// rest are cancelled and the failure reaches the caller rather than leaving half a
/// process running. Services that register a `stop` hook are torn down in strict
/// reverse (LIFO) order on shutdown or startup rollback.
pub struct ServiceGroup {
  services : Array[Service]
  mut di_container : @moondi.Container?
}

///|
/// A group with nothing in it.
pub fn ServiceGroup::new() -> ServiceGroup {
  { services: [], di_container: None, }
}

///|
pub fn ServiceGroup::with_container(
  self : ServiceGroup,
  container : @moondi.Container,
) -> ServiceGroup {
  self.di_container = Some(container)
  self
}

///|
pub fn ServiceGroup::di_container(self : ServiceGroup) -> @moondi.Container? {
  self.di_container
}

///|
pub fn ServiceGroup::open_di_scope(self : ServiceGroup) -> @moondi.Scope? {
  match self.di_container {
    Some(c) => Some(c.open_scope())
    None => None
  }
}

///|
/// Add a service to the group.
pub fn ServiceGroup::add(self : ServiceGroup, service : Service) -> Unit {
  self.services.push(service)
}

///|
/// Add a service under `name`.
pub fn ServiceGroup::add_fn(
  self : ServiceGroup,
  name : String,
  start : async () -> Unit,
) -> Unit {
  self.add({ name, start, stop: None, })
}

///|
/// Add a service with an explicit LIFO shutdown hook under `name`.
pub fn ServiceGroup::add_managed(
  self : ServiceGroup,
  name : String,
  start : async () -> Unit,
  stop : async () -> Unit,
) -> Unit {
  self.add({ name, start, stop: Some(stop), })
}

///|
/// The names of the services in the group, in the order they were added.
pub fn ServiceGroup::names(self : ServiceGroup) -> Array[String] {
  self.services.map(service => service.name)
}

///|
/// Run stop hooks in strict reverse (LIFO) order for services in `[0, count)`.
async fn ServiceGroup::stop_prefix(self : ServiceGroup, count : Int32) -> Unit {
  let mut idx = count - 1
  while idx >= 0 {
    if self.services[idx].stop is Some(stop_fn) {
      stop_fn() catch {
        _ => ()
      }
    }
    idx = idx - 1
  }
}

///|
/// Stop all registered services that have a `stop` hook in strict LIFO order.
pub async fn ServiceGroup::stop_all(self : ServiceGroup) -> Unit {
  self.stop_prefix(self.services.length())
}

///|
/// Start services sequentially in registration order. If service `k` raises,
/// services `k-1 .. 0` have their `stop` hooks invoked in strict LIFO order
/// before the error is re-raised.
pub async fn ServiceGroup::start_ordered(self : ServiceGroup) -> Unit {
  if self.di_container is Some(c) {
    c.start()
  }
  let mut started = 0
  let mut failure : Error? = None
  for service in self.services {
    try {
      (service.start)()
      started = started + 1
    } catch {
      err => {
        failure = Some(err)
        break
      }
    }
  }
  match failure {
    Some(err) => {
      self.stop_prefix(started)
      if self.di_container is Some(c) {
        c.stop(failure=err) catch {
          _ => ()
        }
      }
      raise err
    }
    None => ()
  }
}

///|
/// Run every service concurrently and return when all of them have finished.
///
/// A service that fails cancels the others, so a group either runs or reports what
/// stopped it — it never leaves a member behind. Registered `stop` hooks run in
/// strict LIFO order after the concurrent tasks settle.
pub async fn ServiceGroup::start(self : ServiceGroup) -> Unit {
  if self.di_container is Some(c) {
    c.start()
  }
  let runs : Array[async () -> Unit] = self.services.map(service => {
    service.start
  })
  let mut failure : Error? = None
  let _ = @async.all(runs) catch {
    err => {
      failure = Some(err)
      []
    }
  }
  self.stop_prefix(self.services.length())
  match (self.di_container, failure) {
    (Some(c), Some(err)) => {
      c.stop(failure=err) catch {
        _ => ()
      }
      raise err
    }
    (Some(c), None) => c.stop()
    (None, Some(err)) => raise err
    (None, None) => ()
  }
}
