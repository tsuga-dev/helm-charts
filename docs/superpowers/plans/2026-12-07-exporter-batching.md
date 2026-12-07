# Exporter Batching Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move batching from the `batch` processor into `sending_queue.batch` on the Tsuga exporters.

**Architecture:** `otlp_http/tsuga` (kube-stack) and `otlp_grpc` (postgres sidecar) get a `sending_queue`
block sized in items. Kube-stack drops `batch` from default pipelines but keeps the processor defined.

**Tech Stack:** Helm, helm-unittest, helm-docs, OTel Collector contrib 0.164.0.

**Spec:** `docs/superpowers/specs/2026-12-07-exporter-batching-design.md`

## Global Constraints
- `sending_queue: {sizer: items, queue_size: 100000, batch: {min_size: <batch.sendBatchSize|5000>, max_size: <batch.sendBatchMaxSize|5000>}}`; `flush_timeout: <batch.timeout>` only when set.
- `batch` processor stays defined in agent, cluster receiver, statefulset configs; absent from every default pipeline.
- Values keys `batch.sendBatchSize`, `batch.sendBatchMaxSize`, `batch.timeout` unchanged.
- Profiling collector and tsuga-operator untouched.

## Review Focus
- A user `extraPipelines` entry naming `batch` must still render with `processors.batch` defined → test in Task 1.
- `batch.timeout` set → appears as both `processors.batch.timeout` and `sending_queue.batch.flush_timeout` → Task 1.
- Profiling exporter must not gain `sending_queue` (unchanged; existing profiling tests cover).

---

### Task 1: kube-stack exporter batching

**Files:**
- Modify: `charts/opentelemetry-kube-stack/templates/_config.tpl` (`tsugaExporters` helper, `batch` helper comment)
- Modify: `templates/_default-deamonset-config.tpl`, `_default-cluster-receiver-config.tpl`, `_default-statefulset-config.tpl` (drop `- batch` from pipelines and stale comments)
- Test: `tests/daemonset_test.yaml`, `tests/cluster-receiver_test.yaml`, `tests/statefulset_test.yaml`

- [ ] **Step 1: Update tests** — remove `batch` from every expected processor list; in `should apply the shared batch and metadata settings` also assert `spec.config.exporters['otlp_http/tsuga'].sending_queue.batch.{min_size: 1000, max_size: 2000, flush_timeout: 5s}`, `sizer: items`, `queue_size: 100000`; default test asserts `flush_timeout` absent; add a test that `processors.batch` is still defined while no default pipeline lists it.
- [ ] **Step 2: Run `helm unittest .`** — expect FAIL on pipeline lists / missing sending_queue.
- [ ] **Step 3: Implement** — add `sending_queue` to `tsugaExporters`; remove `- batch` lines from pipelines.
- [ ] **Step 4: Run `helm unittest .` and `helm lint .`** — PASS.
- [ ] **Step 5: Commit** `feat(opentelemetry-kube-stack): batch in the exporter instead of the batch processor`

### Task 2: kube-stack docs, version, examples
- [ ] Update `values.yaml` comments (batch section + default processor lists), `README.md.gotmpl` prose, regenerate README with `helm-docs`; bump `Chart.yaml` to 0.18.0; CHANGELOG entry (extraExporters no longer batched implicitly; `batch` kept for compatibility, warns if combined with exporter batching); `make generate-examples` at repo root for this chart.
- [ ] `helm unittest .` PASS; commit `docs(opentelemetry-kube-stack): ...`

### Task 3: postgres sidecar
- [ ] `charts/opentelemetry-database-monitoring/assets/pg-monitoring-config.yaml`: remove `batch` processor + pipeline entry, add the same `sending_queue` block (literal 5000/5000) to `otlp_grpc`. Bump chart to 0.4.0, CHANGELOG if present, README if it mentions batch, regenerate examples.
- [ ] `helm lint` + `helm unittest` (if tests exist) PASS; commit.
