///|
test "moonp8s counter and registry verified with moontest" {
  let ctx = @moontest.TestCtx::new(name="moonp8s-counter")
  let reg = @moonp8s.Registry::new()
  let c = reg.counter("http_requests_total", "Total HTTP requests")
  ctx.step("increment", _ => c.inc())
  @moontest.expect(c.get()).to_eq(1.0)
  ctx.close()
}
