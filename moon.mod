name = "moonbitstack/moonp8s"

version = "0.2.7"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonp8s"

license = "Apache-2.0"

keywords = [
  "prometheus",
  "p8s",
  "metrics",
  "openmetrics",
  "exposition",
  "monitoring",
  "observability",
  "telemetry",
  "counter",
  "gauge",
  "histogram",
  "summary",
  "exemplar",
  "pushgateway",
  "client",
  "asgi",
  "protobuf",
  "protobuf-export",
  "delimited",
  "scrape",
  "collector",
  "moonbit",
]

description = "Prometheus metrics for MoonBit."

source = "src"

import {
  "moonbitstack/moonasgi@0.13.4",
  "moonbitstack/moonast@0.3.3",
  "moonbitstack/moonproto@0.2.2",
  "moonbitstack/moonvar@0.3.3",
  "moonbitlang/parser@0.4.9",
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonjson@0.5.3",
  "moonbitstack/moonbase@0.5.3",
  "moonbitstack/moontest@0.0.4",
}

preferred_target = "native"
