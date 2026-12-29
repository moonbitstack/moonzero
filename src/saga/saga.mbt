// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Lifecycle state of a Saga transaction.
#derive(Eq, Debug)
pub(all) enum SagaState {
  Pending
  Succeeded
  Compensating
  Compensated
  Failed(String)
}

///|
/// Open persistence contract for Saga transaction state.
pub(open) trait SagaStore {
  fn save(Self, String, SagaState) -> Unit
  fn load(Self, String) -> SagaState?
}

///|
/// Default in-memory `SagaStore`.
pub struct MemorySagaStore {
  states : Map[String, SagaState]
}

///|
pub fn MemorySagaStore::new() -> MemorySagaStore {
  { states: {}, }
}

///|
pub impl SagaStore for MemorySagaStore with fn save(self, gid, state) {
  self.states[gid] = state
}

///|
pub impl SagaStore for MemorySagaStore with fn load(self, gid) {
  self.states.get(gid)
}

///|
/// One forward action and its compensating rollback action.
pub(all) struct SagaStep {
  name : String
  action : () -> Result[Unit, String]
  compensate : () -> Result[Unit, String]
}

///|
/// Compensating Saga orchestrator with pluggable `SagaStore` and built-in
/// `Barrier` protection against empty compensation, dangling tries, and
/// duplicate execution.
pub struct Saga {
  gid : String
  steps : Array[SagaStep]
  store : &SagaStore
  barrier : Barrier
}

///|
pub fn Saga::new(gid : String, store? : &SagaStore, barrier? : Barrier) -> Saga {
  {
    gid,
    steps: [],
    store: store.unwrap_or(MemorySagaStore::new()),
    barrier: barrier.unwrap_or(Barrier::new()),
  }
}

///|
/// Append a step to the Saga execution plan.
pub fn Saga::add(
  self : Saga,
  name : String,
  action : () -> Result[Unit, String],
  compensate : () -> Result[Unit, String],
) -> Unit {
  self.steps.push({ name, action, compensate, })
}

///|
/// Execute all steps forward in order. If step `k` fails, steps `k .. 0` are
/// compensated in strict reverse (LIFO) order through the sub-transaction
/// `Barrier`.
pub fn Saga::run(self : Saga) -> Result[Unit, String] {
  self.store.save(self.gid, Pending)
  let mut failed_at = -1
  let mut error_msg = ""
  for i = 0; i < self.steps.length(); i = i + 1 {
    let step = self.steps[i]
    let decision = self.barrier.enter(self.gid, step.name, "action", Try)
    if decision == Skip {
      continue
    }
    match (step.action)() {
      Ok(_) => ()
      Err(msg) => {
        failed_at = i
        error_msg = msg
        break
      }
    }
  }
  if failed_at < 0 {
    self.store.save(self.gid, Succeeded)
    return Ok(())
  }
  self.store.save(self.gid, Compensating)
  let mut idx = failed_at
  while idx >= 0 {
    let step = self.steps[idx]
    let decision = self.barrier.enter(self.gid, step.name, "action", Cancel)
    if decision == Proceed {
      let _ = (step.compensate)()
    }
    idx = idx - 1
  }
  self.store.save(self.gid, Compensated)
  Err(error_msg)
}

///|
/// Current persisted state of this Saga.
pub fn Saga::state(self : Saga) -> SagaState? {
  self.store.load(self.gid)
}
