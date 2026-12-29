// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Status of a transactional outbox message.
#derive(Eq, Debug)
pub(all) enum OutboxStatus {
  Pending
  Sent
  Failed(String)
}

///|
/// A message staged atomically with local business state for reliable relay.
pub(all) struct OutboxEntry {
  id : String
  topic : String
  payload : Bytes
  created_ms : Int64
  mut status : OutboxStatus
}

///|
/// In-memory transactional outbox relay helper.
pub struct Outbox {
  clock : @clock.Clock
  entries : Array[OutboxEntry]
}

///|
pub fn Outbox::new(clock~ : @clock.Clock = @clock.Clock::system()) -> Outbox {
  { clock, entries: [], }
}

///|
/// Stage a new pending message.
pub fn Outbox::stage(
  self : Outbox,
  id : String,
  topic : String,
  payload : Bytes,
) -> OutboxEntry {
  let entry : OutboxEntry = {
    id,
    topic,
    payload,
    created_ms: self.clock.now(),
    status: Pending,
  }
  self.entries.push(entry)
  entry
}

///|
/// Relay all pending messages via `publish`. Returns the count successfully sent.
pub fn Outbox::flush(
  self : Outbox,
  publish : (OutboxEntry) -> Result[Unit, String],
) -> Int32 {
  let mut sent = 0
  for entry in self.entries {
    if entry.status == Pending {
      match publish(entry) {
        Ok(_) => {
          entry.status = Sent
          sent = sent + 1
        }
        Err(msg) => entry.status = Failed(msg)
      }
    }
  }
  sent
}

///|
/// Number of entries currently in `Pending` status.
pub fn Outbox::pending_count(self : Outbox) -> Int32 {
  let mut n = 0
  for entry in self.entries {
    if entry.status == Pending {
      n = n + 1
    }
  }
  n
}
