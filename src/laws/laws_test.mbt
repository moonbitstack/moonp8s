///|
test "moonp8s formal laws" {
  assert_eq(@laws.clamp_permille(-1), 0)
  assert_eq(@laws.clamp_permille(15000), 10000)
  assert_eq(@laws.clamp_permille(9900), 9900)
  assert_eq(@laws.observe_counter(10, -5), 10)
  assert_eq(@laws.observe_counter(10, 5), 15)
  assert_eq(@laws.observe_counter_idempotent_zero(42), 42)
}
