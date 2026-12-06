///|
/// Concatenate two byte strings (test helper).
fn dcat(a : Bytes, b : Bytes) -> Bytes {
  let buf = Buffer()
  buf.write_bytesview(a)
  buf.write_bytesview(b)
  buf.to_bytes()
}
