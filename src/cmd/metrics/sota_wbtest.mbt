// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "codegen handles #p8s.labels and #p8s.metric" {
  let src =
    $|#p8s.labels
    $|#p8s.metric("http_hits", help="HTTP hits.", kind=counter)
    $|pub struct Route {
    $|  method : String
    $|  status : Int
    $|}
  let code = generate(src)
  assert_true(code.contains(flat("impl @metric.LabelSet for Route")))
  assert_true(code.contains(flat("TypedFamily[Route, @moonp8s.Counter]")))
  assert_true(code.contains("register_metrics"))
}

///|
test "codegen rejects reserved __ label prefix" {
  let src =
    $|#p8s.labels
    $|pub struct Bad {
    $|  __name__ : String
    $|}
  assert_true(refused(src).contains("reserved prefix"))
}
