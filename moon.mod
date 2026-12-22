name = "moonbitstack/moonp8s"

version = "0.3.0"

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
  "moonbitstack/moonasgi@0.15.0",
  "moonbitstack/moonast@0.3.3",
  "moonbitstack/moonproto@0.2.4",
  "moonbitstack/moonvar@0.3.5",
  "moonbitlang/parser@0.4.9",
  "moonbitlang/async@0.22.11",
  "moonbitstack/moonjson@0.5.5",
  "moonbitstack/moonbase@0.6.0",
  "moonbitstack/moontest@0.1.3",
}

preferred_target = "native"
