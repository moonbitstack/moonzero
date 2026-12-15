///|
/// A fixed-size circular buffer: pushing past the capacity overwrites the oldest
/// sample. What a service keeps its last N events, timings or failures in.
///
/// Backed by `moonbitstack/moonstl/seq.RingBuffer`.
pub struct Ring[T] {
  inner : @seq.RingBuffer[T]
}

///|
/// A ring holding at most `capacity` items.
///
/// # Parameters
/// - `capacity` : how many items it keeps; `0` is raised to `1`, because a ring of
///   nothing could never hold a sample
pub fn[T] Ring::new(capacity : Int32) -> Ring[T] {
  let capacity = if capacity < 1 { 1 } else { capacity }
  let inner = @seq.RingBuffer::new(capacity~, overflow=Overwrite) catch {
    _ => abort("unreachable: capacity >= 1")
  }
  { inner, }
}

///|
/// Append a sample, overwriting the oldest one when the ring is full.
pub fn[T] Ring::push(self : Ring[T], item : T) -> Unit {
  ignore(self.inner.push_back(item))
}

///|
/// The sample `i` places from the oldest, or `None` past the end.
pub fn[T] Ring::get(self : Ring[T], i : Int32) -> T? {
  self.inner.get(i)
}

///|
/// The newest sample.
pub fn[T] Ring::last(self : Ring[T]) -> T? {
  self.inner.back()
}

///|
/// How many samples are held.
pub fn[T] Ring::len(self : Ring[T]) -> Int32 {
  self.inner.length()
}

///|
/// The capacity it was built with.
pub fn[T] Ring::capacity(self : Ring[T]) -> Int32 {
  self.inner.capacity()
}

///|
/// The samples, oldest first.
pub fn[T] Ring::to_array(self : Ring[T]) -> Array[T] {
  self.inner.to_array()
}
