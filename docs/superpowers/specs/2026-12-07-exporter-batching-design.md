# Exporter batching instead of the batch processor

## Why
Upstream deprecated the `batch` processor for traces, metrics and logs (2026-11-24) in favour of
exporter-level batching (`sending_queue.batch`). The collector warns when both are present.

## Goals
- `opentelemetry-kube-stack`: remove `batch` from every pipeline (agent, cluster receiver, statefulset);
  `otlp_http/tsuga` batches itself.
- `opentelemetry-database-monitoring`: same for the postgres sidecar's `otlp_grpc` exporter.
- Existing `batch.sendBatchSize` / `batch.sendBatchMaxSize` / `batch.timeout` values keep working.

## Non-goals
- tsuga-operator (`defaultProcessors` batch lives in the operator's Go code).
- Profiling collector (never had batch; its reporter interval groups profiles).
- New values knobs (queue size, num_consumers).

## Approaches
- **A (picked by Antonin): keep value names**, map `sendBatchSize` → `min_size`, `sendBatchMaxSize` →
  `max_size`, `timeout` → `flush_timeout` (omitted when empty: 200ms default, same as before).
- B: rename values to `tsuga.exporterBatch.*`. Clearer but breaks existing overrides.

## Design
`otlp_http/tsuga` (helper `opentelemetry-kube-stack.tsugaExporters`) gains:
```yaml
sending_queue:
  sizer: items
  queue_size: 100000   # Claude's call, see below
  batch:
    min_size: 5000
    max_size: 5000
    # flush_timeout only when batch.timeout is set
```
- Queue sized in **items**: the default `requests` sizer would also be copied into `batch.sizer`
  (rejected: batch accepts items/bytes only), and 1000 un-batched requests is far less headroom than
  the old 1000 batches. 100000 items = 20 full batches, enough for the 10 default consumers.
- `batch` removed from every default pipeline, but the `batch` processor **stays defined** (helper
  `opentelemetry-kube-stack.batch` and its includes kept) so user `extraPipelines` /
  `extraProcessors` that reference `batch` still load. Unused processors are legal in the collector.
  Docs say it is kept for compatibility only and that exporter batching does the work.
- The postgres sidecar config is a static asset with no user extension point, so its `batch`
  processor is removed outright.
- User `extraExporters` no longer get batching implicitly; CHANGELOG + README say to set
  `sending_queue.batch` on them.
- Postgres sidecar: same `sending_queue` block on `otlp_grpc`, processor removed.
- Update README / values comments / helm-unittest expectations; regenerate README via helm-docs;
  CHANGELOG entries; chart version bumps (minor).

## Left to the builder
- Exact wording of docs; test assertions on the new `sending_queue` block.
