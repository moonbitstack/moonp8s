name = "moonbitstack/moonp8s"

version = "0.5.1"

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
  "prometheus-client",
  "openmetrics-1.0",
]

description = "Prometheus metrics for MoonBit."

source = "src"

import {
  "moonbitstack/moonasgi@0.16.0",
  "moonbitstack/moonast@0.6.0",
  "moonbitstack/moonproto@0.5.0",
  "moonbitstack/moonvar@0.6.0",
  "moonbitlang/parser@0.4.9",
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonjson@0.8.0",
  "moonbitstack/moonbase@0.9.0",
  "moonbitstack/moontest@0.3.0",
  "moonbitstack/moonknob@0.5.0",
  "moonbitstack/moonward@0.5.0",
  "moonbitstack/moonzip@0.9.0",
}

preferred_target = "native"
