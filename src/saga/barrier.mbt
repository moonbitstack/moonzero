// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Phase of a sub-transaction recorded by a `Barrier`.
#derive(Eq, Debug)
pub(all) enum BarrierPhase {
  Try
  Confirm
  Cancel
}

///|
/// Decision returned by a sub-transaction `Barrier` before executing a branch.
#derive(Eq, Debug)
pub(all) enum BarrierDecision {
  /// Safe to execute the branch business logic.
  Proceed
  /// Branch already executed, or empty-compensation/dangling-try blocked.
  Skip
}

///|
/// Key uniquely identifying one sub-transaction branch.
#derive(Eq, Hash, Debug)
pub(all) struct BarrierKey {
  gid : String
  branch_id : String
  op : String
}

///|
/// Sub-transaction barrier state machine preventing empty compensation,
/// dangling forward requests, and duplicate delivery.
pub struct Barrier {
  /// Stores the terminal/observed phase for each `(gid, branch_id, op)`.
  seen : Map[BarrierKey, BarrierPhase]
}

///|
pub fn Barrier::new() -> Barrier {
  { seen: {}, }
}

///|
/// Pure transition rule deciding whether a branch phase may execute.
/// Mirrors the Z3-verified state lattice in `src/laws`.
pub fn barrier_decide(
  existing : BarrierPhase?,
  incoming : BarrierPhase,
) -> (BarrierDecision, BarrierPhase) {
  match (existing, incoming) {
    // First-time Try proceeds.
    (None, Try) => (Proceed, Try)
    // Duplicate Try is skipped idempotently.
    (Some(Try), Try) => (Skip, Try)
    // Late (dangling) Try arriving after Cancel/Confirm is blocked.
    (Some(Cancel), Try) => (Skip, Cancel)
    (Some(Confirm), Try) => (Skip, Confirm)
    // Normal Confirm after Try proceeds.
    (Some(Try), Confirm) => (Proceed, Confirm)
    // Duplicate Confirm is skipped.
    (Some(Confirm), Confirm) => (Skip, Confirm)
    // Confirm without Try or after Cancel is blocked.
    (None, Confirm) => (Skip, Confirm)
    (Some(Cancel), Confirm) => (Skip, Cancel)
    // Normal Cancel after Try proceeds.
    (Some(Try), Cancel) => (Proceed, Cancel)
    // Empty compensation: Cancel arrives before Try. Record Cancel so any
    // late Try will be blocked, and skip running compensation side effects.
    (None, Cancel) => (Skip, Cancel)
    // Duplicate Cancel is skipped.
    (Some(Cancel), Cancel) => (Skip, Cancel)
    // Cancel after Confirm is blocked.
    (Some(Confirm), Cancel) => (Skip, Confirm)
  }
}

///|
/// Evaluate and record a sub-transaction barrier entry atomically (in-process).
pub fn Barrier::enter(
  self : Barrier,
  gid : String,
  branch_id : String,
  op : String,
  phase : BarrierPhase,
) -> BarrierDecision {
  let key : BarrierKey = { gid, branch_id, op, }
  let existing = self.seen.get(key)
  let (decision, next_phase) = barrier_decide(existing, phase)
  self.seen[key] = next_phase
  decision
}

///|
/// Current recorded phase for `(gid, branch_id, op)`, if any.
pub fn Barrier::phase(
  self : Barrier,
  gid : String,
  branch_id : String,
  op : String,
) -> BarrierPhase? {
  self.seen.get({ gid, branch_id, op, })
}
