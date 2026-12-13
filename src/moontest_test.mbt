///|
test "moonzero ServiceGroup resolves @moondi.Key[T] with moontest TestCtx" {
  let k_svc : @moondi.Key[String] = @moondi.key("svc-name")
  let m = @moondi.di_module().provide(k_svc, _s => "orders-api")
  let c = @moondi.Container::of([m])
  let ctx = @moontest.TestCtx::new(name="moonzero-di", container=c)
  @moontest.expect(ctx[k_svc]).to_eq("orders-api")
  ctx.close()
}
