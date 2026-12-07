# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [opentelemetry-kube-stack-0.18.0] - 2026-12-07

### Changed
- Batching moved from the `batch` processor, deprecated upstream for traces, metrics and logs, to the `otlp_http/tsuga` exporter's `sending_queue.batch`. `batch.sendBatchSize`, `batch.sendBatchMaxSize` and `batch.timeout` keep working and now set the exporter's `min_size`, `max_size` and `flush_timeout`. The exporter queue is sized in items (100000)
- `batch` is gone from every default pipeline but stays defined, so custom pipelines and `extraProcessors` that name it still load

### Upgrade notes
- Exporters added through `extraExporters` no longer get batched by the default pipelines. Set `sending_queue.batch` on them if they need it
- A custom pipeline that keeps `batch` and exports to `otlp_http/tsuga` batches twice, and the collector logs a warning at startup. Drop `batch` from that pipeline

## [opentelemetry-kube-stack-0.17.0] - 2026-11-27

### Added
- The agent turns every `exception` event recorded on a span into a log, through the `exceptions` connector and a new `logs/span_exceptions` pipeline. The log body is the exception message, and it carries the span's trace and span IDs, so it links back to the trace. Severity is ERROR, including for exceptions the application handled. On by default; disable with `agent.spanExceptions.enabled=false`

### Changed
- The collector version floor is v0.162.0, from v0.161.0. Below it the `exceptions` connector drops the span's resource, so its logs would carry no service, Kubernetes or cluster attributes

### Upgrade notes
- An image pinned to 0.161.x now fails the render. Pin 0.162.0 or newer
- Log volume grows by one record per span exception event, each with its stack trace. Applications that both record an exception on the span and log it themselves send that error twice; set `agent.spanExceptions.enabled=false` if that matters for you
- The new pipeline exports to `otlp_http/tsuga` and the logs pipeline's `extraExporters`. The logs pipeline's `extraProcessors` do not apply to it

## [opentelemetry-kube-stack-0.16.0] - 2026-11-01

### Changed
- Collectors and the eBPF profiler pinned to 0.164.0, from 0.161.0. 0.164.0 is the newest collector image: 0.164.1 only fixed Go module requirements and shipped no image
- The version floor stays at 0.161.0. Nothing in the default config needs a newer collector, so an image pinned to 0.161.0 through 0.163.x still renders

### Fixed
- `cumulative_to_delta` (agent and StatefulSet collectors) recovers correctly when a histogram or exponential histogram resets, so deltas after a reset are no longer computed against the pre-reset point (#50828, #51303)
- `cumulative_to_delta` no longer turns a NaN sum on an exponential histogram into a NaN delta on the next point (#51965)
- `cumulative_to_delta` keys a stream on its scope attributes too. Two scopes that differ only in their attributes used to be converted as one stream, producing bogus deltas; they now arrive as separate series (#52162)

### Upgrade notes
- If you mirror images, make sure 0.164.0 of `opentelemetry-collector-contrib` and `opentelemetry-collector-ebpf-profiler` is in your registry before upgrading
- `kubelet_stats` no longer has the `aws.volume.id`, `fs.type`, `gce.pd.name`, `glusterfs.endpoints.name`, `glusterfs.path` and `partition` resource attributes. They have been off by default since collector 0.150.0 and this chart never turns them on, but a `customConfig` or `extraReceivers` entry that enables one under `resource_attributes` now fails the collector at startup
- Feature gates removed upstream make the collector fail at startup if you still pass them: `-pkg.translator.prometheus.PermissiveLabelSanitization`, `processor.filter.defaultErrorModeIgnore`, `processor.transform.defaultErrorModeIgnore`, `ottl.set.allowNil` and `receiver.prometheusreceiver.IgnoreScopeInfoMetric`. Their behaviour was already the default, so only an explicit opt-out is affected. This chart sets none of them

## [opentelemetry-kube-stack-0.15.0] - 2026-10-26

### Added
- The cluster receiver reports `k8s.container.status.reason`
- `cluster.collectk8sobjects` also watches Deployments, ReplicaSets, StatefulSets and DaemonSets, in the same `k8s_objects` receiver as pods. Faulty-deployment detection reads revisions and rollout status from them
- `k8s.replicaset.name` is in the default `k8sAttributes.metadata`, so metrics, logs and traces from all three collectors carry it. It identifies a Deployment's revision. `profiling.k8sAttributesMetadata` is unchanged

### Upgrade notes
- More object logs: one record per workload object change, plus a snapshot of every Deployment, ReplicaSet, StatefulSet and DaemonSet on each collector restart. Kubernetes keeps up to 10 old ReplicaSets per Deployment, so ReplicaSets dominate that snapshot. The workload kinds cannot be turned off without also turning off pods (`cluster.collectk8sobjects=false`)
- If you already watch these kinds through your own `extraReceivers` entry (for example a `k8s_objects/inventory` receiver), remove them from it, or every object is ingested twice
- A custom `k8sAttributes.metadata` replaces the default list, so add `k8s.replicaset.name` to it yourself to get the attribute

## [opentelemetry-kube-stack-0.14.0] - 2026-10-13

### Changed
- The bundled OpenTelemetry Operator subchart is 0.124.1, which runs operator v0.160.0 (was 0.114.1, operator v0.152.0). The otel-crds CRDs are taken from operator v0.160.0
- The README and `deploy.sh` install the OpenTelemetry Operator at v0.160.0 instead of `latest`

### Upgrade notes
- With `opentelemetry-operator.enabled=true`, `helm upgrade` does not update the CRDs: Helm only installs CRDs from `crds/` and never upgrades them. Existing releases keep the v0.152.0 schemas while the operator moves to v0.160.0, so fields added since then are rejected or pruned. Apply the v0.160.0 CRDs before upgrading:
  ```bash
  for crd in opentelemetrycollectors opampbridges instrumentations targetallocators; do
    kubectl apply --server-side --force-conflicts \
      -f "https://raw.githubusercontent.com/open-telemetry/opentelemetry-operator/v0.160.0/config/crd/bases/opentelemetry.io_${crd}.yaml"
  done
  ```
  `--server-side` is required because the OpenTelemetryCollector CRD is too large for a client-side apply. `--force-conflicts` takes field ownership from Helm, which created the CRDs.

## [opentelemetry-kube-stack-0.13.2] - 2026-09-23

### Changed
- Profiles take `service.name` and the rest of the resource from the process's own OTel process context or `OTEL_SERVICE_NAME`/`OTEL_RESOURCE_ATTRIBUTES`, read by the profiler itself. `profiling.serviceNameEnvVar` now defaults to `""` and is only for a variable with another name
- Profiles carry `k8s.node.name`, `k8s.cronjob.name`, `k8s.job.name`, `container.image.name` and `container.image.tags`
- The profiling image takes the same 0.161.0 floor as the other collectors

### Fixed
- Host processes on profiles get a stable `service.name`. containerd's shims, named `containerd-shim-<container id>`, added one service per pod; they are now `containerd-shim`. Anything else without a name, such as kubelet, is `unknown_service:<executable>`, the OTel fallback, rather than `unknown`
- `transform/service_name` OTTL paths carry the `resource.` prefix, so the profiling collector no longer logs a path-rewrite message on every start
- The README rollout check selects profiling pods by `app.kubernetes.io/instance=<namespace>.<collector name>`. The old `component=profiling` selector matched nothing: the operator overwrites that label

## [opentelemetry-kube-stack-0.13.1] - 2026-09-23

### Fixed
- cluster.collectk8sevents watches core/v1 events, so Tsuga's Kubernetes Events view shows Message, Kind, Resource and Count
- Events are sent to the logs pipeline's `extraExporters` too. With Tsuga disabled and only those set, the cluster receiver failed to start

### Changed
- cluster.collectk8sevents defaults to true, so the Kubernetes Events view has data without extra configuration

## [opentelemetry-kube-stack-0.13.0] - 2026-09-23

### Changed
- **BREAKING** `container.image.tag` is now `container.image.tags`, a list of strings. Queries, monitors and filters on the old key return nothing. On metrics it arrives as a JSON-encoded string (`["1.2.3"]`). To keep the old key: put `container.image.tag` back in `k8sAttributes.metadata` and run with `--feature-gates=-processor.k8sattributes.DontEmitV0K8sConventions`
- **BREAKING** Collector floor raised to 0.161.0, from 0.157.0. Older collectors accept `container.image.tags` but never emit it, so the render fails instead. Stay on chart 0.12.x to keep an older image
- Collectors and the eBPF profiler pinned to 0.161.0

### Notes
- Label and annotation keys are unchanged: every chart rule sets `tag_name`. Set it on your `extraLabelMapping`/`extraAnnotationsMapping` rules too, or they get the new `k8s.pod.label.<key>` naming
- `deployment_name_from_replicaset` was removed upstream. Setting it via `customConfig` now fails the collector at startup
- `kubelet_stats` CPU usage is now computed between scrapes: values shift slightly, and nothing is reported on the first scrape after a restart
- `k8s_attributes` internal metrics moved to `otelcol.k8s.*`. Dashboards on `otelcol_otelsvc_k8s_*` go blank
- `redaction` applies `blocked_values` in configured order, so overlapping patterns mask consistently

## [opentelemetry-kube-stack-0.12.3] - 2026-09-22

### Removed
- The `target_allocator` block from the statefulset collector's prometheus receiver. The operator writes that block itself from the `opentelemetry.io/target-allocator` label, so the chart's copy was replaced before the collector read it, and its endpoint named a Service that does not exist. The generated collector config is unchanged

### Fixed
- statefulset.scrapeInterval is documented as setting the per-target scrape interval only. It never set how often the collector refreshes its target list from the Target Allocator: the operator writes that interval and pins it to 30s

## [opentelemetry-kube-stack-0.12.2] - 2026-09-22

### Changed
- `pods` is added to the default cluster.allocatableTypesToReport, so k8s.node.allocatable_pods is emitted. Without it a node pod-count alert has no capacity figure to compare its pod count against. One extra gauge per node

## [opentelemetry-kube-stack-0.12.1] - 2026-09-21

### Added
- agent.spanMetrics.aggregationTemporality, which sets the temporality of the generated RED metrics

### Fixed
- span_metrics now generates delta temporality instead of cumulative. Under cumulative the connector kept re-exporting series for pods that had stopped serving, and cumulative_to_delta turned that flatline into an endless run of zeros. Exported temporality is unchanged, since cumulative_to_delta forwards delta untouched. Set agent.spanMetrics.aggregationTemporality back to AGGREGATION_TEMPORALITY_CUMULATIVE only in a pipeline that drops cumulative_to_delta, which is where a running total still self-heals across a failed export

## [opentelemetry-kube-stack-0.12.0] - 2026-09-02

### Added
- An opt-in eBPF profiling collector, `profiling.enabled`. A privileged DaemonSet running the OpenTelemetry eBPF profiler distro, which samples CPU profiles from every process on the node with no application changes — no SDK, no re-instrumentation, no restart of the profiled workloads — and exports them to Tsuga. It is a separate collector rather than a pipeline on the agent because the `profiling` receiver ships only in that distro, and it needs `privileged` plus `hostPID`, which the agent does not. Requires a release namespace that admits privileged pods, and nodes on kernel 5.10 or newer
- `service.name` resolution in two tiers, since eBPF has no SDK to ask: `profiling.serviceNameEnvVar` (default `OTEL_SERVICE_NAME`) is read off each profiled process and promoted, then whatever it did not cover falls through to `k8s_attributes` and its OTel Kubernetes service-identity precedence. Without either, every profile lands under the literal `unknown`
- `profiling.k8sAttributesMetadata`, the Kubernetes metadata attached to profiles. Narrower than the other collectors' `k8sAttributes.metadata` — workload and container rather than individual pod, which is how profiles are usually grouped. The process identity the receiver sets (`container.id`, `process.pid`, `process.executable.path`, `process.executable.name`) is exported as-is: on this signal it is what tells one process apart from another inside a service
- `tsuga.enabledForProfiling`, mirroring the existing per-collector exporter toggles. Only read while `profiling.enabled` is true, so a Tsuga-less install that never asked for profiling is not dragged back into requiring the secret

### Notes
- The profiles pipeline has no `batch` processor. The batch processor registers traces, metrics and logs only, and a profiles pipeline that names it fails at startup; the receiver's own reporter interval groups profiles for export instead
- The profiling exporter pins `encoding: proto` and ignores `tsuga.encoding`. Tsuga's profiles intake takes OTLP/HTTP protobuf, so a chart-wide `tsuga.encoding: json` would otherwise break profiles alone while every other signal kept working
- `resourceDetection.enabled` reaches this collector as it does the other three: `resource_detection` runs first among the enrichment processors, before `transform/service_name`, so a `service.name` the collector's own `OTEL_RESOURCE_ATTRIBUTES` carried does not outrank the one the profiled process reports for itself
- `profiling.samplesPerSecond` defaults to 20 and should stay there. The rate is not carried on the exported profile, so it cannot be recovered at read time, and Tsuga converts samples into CPU time assuming 20 Hz

## [opentelemetry-kube-stack-0.11.4] - 2026-09-01

### Added
- service.name and service.version to the default k8sAttributes.metadata list, which activates the k8s_attributes processor's own implementation of the OTel k8s service-identity precedence: the resource.opentelemetry.io/* annotation this chart already mapped, then app.kubernetes.io/instance, app.kubernetes.io/name and the owner-kind ancestor chain, then (for service.version) app.kubernetes.io/version and a container-image-tag fallback. Previously only the annotation tier resolved
- k8s.container.name, container.id, container.image.name and container.image.tag to the default k8sAttributes.metadata list, for direct container-image visibility and to feed the container-image-tag fallback above

### Changed
- Dropped the labels-based resource.opentelemetry.io/service.name and .../service.version mapping in favor of the annotations-based one already present. The spec only defines these as pod annotations, and once app.kubernetes.io/instance/name are wired up, a same-named labels rule would silently lose precedence to them. If you were setting either as a pod label rather than an annotation, switch to the annotation

## [opentelemetry-kube-stack-0.11.3] - 2026-08-03

### Added
- agent.hostMetrics.scrapers, which holds the whole host_metrics scraper map and is rendered into the receiver as given, so mount point and filesystem type exclusions, network interface filters and individual metric toggles are all configurable from values instead of requiring customConfig. Overriding one field leaves the rest of the defaults in place, and setting a scraper to null drops it
- system.linux.memory.available, which is MemAvailable from /proc/meminfo and therefore the figure the kernel's own OOM accounting tracks. system.memory.usage{state=free} excludes reclaimable page cache, so it reads low on a warm node and is not a substitute
- system.network.conntrack.count and system.network.conntrack.max, collected when agent.collectNetwork is true. A full conntrack table drops connections node-wide and reaches applications only as unexplained timeouts

### Fixed
- Resolve one service account name for every path, so the collectors, the Target Allocator and the ClusterRoleBinding always name the same account. With `serviceAccount.create=false` the collectors now run under `serviceAccount.name`, or the release fullname when no name is given, instead of an account the operator names itself. Create that account before upgrading. Installs on the default `serviceAccount.create=true` are unchanged.
- Stop `targetAllocator.spec.serviceAccount` emitting the `serviceAccount` key twice
- Keep Helm's release metadata when a user annotation on the service account collides with it
- Point the documented auto-instrumentation exporter at `$(OTEL_NODE_IP)` instead of a Service this chart never creates
- The filesystem scraper no longer drops /var/lib/docker, /var/lib/kubelet and /var/lib/containers/storage when they are mounts of their own. The exclusions now match node_exporter's, which exclude what is mounted under those paths rather than the paths themselves, so a node with a dedicated image or ephemeral-storage volume reports the filesystem that fills up first instead of nothing
- Removed the /snap mount point exclusion, which was redundant: snap revisions mount as squashfs or erofs, both already excluded by filesystem type

## [opentelemetry-kube-stack-0.11.2] - 2026-07-31

### Added
- redaction.enabled, which masks credentials in the agent's logs, metrics and traces pipelines via the collector redaction processor, off by default
- redaction.config, passed to the collector as-is, defaulting to the credential rule set from the Tsuga redaction guide

## [opentelemetry-kube-stack-0.11.1] - 2026-07-29

### Fixed
- agent.collectProcesses no longer logs a permission error for every process on every scrape. Process collection is best effort — the agent reports what it can read on the node, and per-process details it has no access to are left off rather than logged

## [opentelemetry-kube-stack-0.11.0] - 2026-07-29

### Breaking Changes
- **BREAKING** Raise the collector version floor to 0.157.0
  Pinning agent.image, cluster.image, statefulset.image or the top-level image to a tag below 0.157.0 now fails the render instead of letting the collector crash-loop on an unknown component type. Move to a 0.157.0+ image, or stay on chart 0.10.x.
- **BREAKING** Rename the resourcedetection and cumulativetodelta processors to their canonical types
  resource_detection has been canonical since collector 0.153.0, cumulative_to_delta since 0.157.0; the old spellings are deprecated aliases that log a warning on every startup. If your own extraProcessors or extraPipelines reference the old names, update them: a pipeline entry is matched against literal config keys, so a stale reference fails the collector at startup even though the render succeeds.

### Changed
- Pin a concrete 0.157.0 image tag, replacing the untagged default, and declare it once in values.yaml as a shared top-level image rather than three times inside the templates
- All three collectors now run the contrib distribution. The statefulset collector previously used opentelemetry-collector-k8s; contrib is a strict superset of it, and the agent already pulls contrib onto every node, so the node running the statefulset stops pulling a second image
- agent.image, cluster.image and statefulset.image are now per-collector overrides of the shared image rather than independent defaults

### Fixed
- cluster.allocatableTypesToReport now defaults to ephemeral-storage instead of storage, which is not a node allocatable type and silently produced no metric, so k8s.node.allocatable_ephemeral_storage now appears where nothing did before
- Warning events are no longer reported a second time when the API server expires them
- Drop the net.host.name pod association from the statefulset collector. The prometheus receiver stopped setting that attribute when RemoveLegacyResourceAttributes went beta in collector 0.126.0, and 0.157.0 removes the gate entirely, so nothing can set it at this chart's floor
- Stop suffixed image tags such as 0.156.0-amd64 from bypassing the version floor check
- Correct the documented image defaults for all three collectors
- Fix the extra-service example, which referenced hostmetrics and otlphttp/tsuga rather than the keys the chart renders
- Correct the collector self-telemetry notes: internal metrics do reach Tsuga, and the operator does not override a user-supplied telemetry reader
- Document why self-telemetry bypasses the pipelines, and why its endpoint carries the signal path while the exporter's does not

### Upgrade notes
- If you pinned statefulset.image to the previously documented default, opentelemetry-collector-k8s, that value no longer matches the shared default and will diverge from the other two collectors on every future image bump. Drop the override to follow the shared image, or keep it and bump it yourself — every component the statefulset config uses exists in both distributions.
- The top-level image key was previously read only by the version check and set nothing, so a stale value there could fail an otherwise valid render. It now sets the image for all three collectors.
- Images now carry an explicit tag, so Kubernetes resolves imagePullPolicy to IfNotPresent instead of Always. If you mirror images, make sure 0.157.0 is present in your registry before upgrading.
- Collector 0.157.0 aggregates system.cpu.time and system.cpu.utilization across logical CPUs: the cpu attribute is now opt-in and absent by default. Anything grouping those metrics by cpu needs updating. Restore it by setting the metric's attributes to [cpu, state] through agent.config.extraReceivers.
- Collector 0.157.0 enables system.cpu.logical.count by default, adding one series per node.

## [opentelemetry-kube-stack-0.10.6] - 2026-07-29

### Added
- agent.kubeletStats.metricGroups, for controlling kubelet metric cardinality
- tsuga.encoding and tsuga.compression, for the OTLP exporter wire format
- Collection intervals: agent.kubeletStats.collectionInterval, agent.hostMetrics.collectionInterval, cluster.collectionInterval, statefulset.scrapeInterval
- agent.fileLog.include and agent.fileLog.exclude, for scoping log collection
- agent.spanMetrics.enabled and agent.spanMetrics.dimensions
- agent.otlp.grpcEndpoint, agent.otlp.httpEndpoint, and per-collector healthCheckEndpoint
- Kubelet TLS settings: agent.kubeletStats.authType, insecureSkipVerify and caFile
- Shared k8sAttributes.metadata and batch settings
- cluster.nodeConditionsToReport and cluster.allocatableTypesToReport

### Fixed
- The cluster receiver and statefulset collectors now get a health_check extension, so they have a liveness probe
- agent.fileLog.exclude is no longer discarded when agent.collectOtelLogs is true

## [opentelemetry-kube-stack-0.10.5] - 2026-07-28

### Added
- Collect Kubernetes Warning events, filtered at the API server, off by default

### Changed
- Document what disabling agent.kubeletStats.usePodsEndpoint costs, and keep long values comments out of the generated README table

## [opentelemetry-kube-stack-0.10.4] - 2026-07-28

### Added
- Collect container and volume metrics and limit/request utilization from the kubelet
- agent.kubeletStats.usePodsEndpoint, for clusters that cannot grant nodes/proxy

## [opentelemetry-kube-stack-0.10.3] - 2026-07-28

### Added
- Optional cloud and host resource detection, off by default

## [opentelemetry-kube-stack-0.10.2] - 2026-07-28

### Fixed
- Raise the collector version floor to 0.152.0, the version the configured component names require

## [opentelemetry-kube-stack-0.10.1] - 2026-07-27

### Added
- Describe the collectors as configured by @gus-tsuga

### Fixed
- Run memory_limiter first and batch last in every pipeline by @gus-tsuga
- Stamp k8s.node.name on telemetry that arrives without one by @gus-tsuga
- Drop dead and inert collector config by @gus-tsuga
- Pin the cluster receiver to a single replica by @gus-tsuga
- Exclude pseudo filesystems from the hostmetrics filesystem scraper by @gus-tsuga

### Changed
- Bump to 0.10.1 and regenerate the changelog by @gus-tsuga

## [opentelemetry-kube-stack-0.10.0] - 2026-07-27

### Breaking Changes
- **BREAKING** Require clusterName by @gus-tsuga
  Installs and upgrades now fail if clusterName is empty. Pass --set clusterName=<name>; --reuse-values does not supply it, because the stored value is the empty string.

### Added
- Pass clusterName in every documented install path by @gus-tsuga

### Changed
- Group breaking changes in generated release notes by @gus-tsuga

## [opentelemetry-kube-stack-0.9.0] - 2026-07-16

### Added
- Enable cluster.collectk8sobjects by default by @gus-tsuga

### Fixed
- Guard cluster receiver pipelines with memory_limiter by @gus-tsuga

## [opentelemetry-kube-stack-0.7.4] - 2026-07-13

### Fixed
- Render service.telemetry.resource as a map (#111) by @abruneau in [#111](https://github.com/tsuga-dev/helm-charts/pull/111)

### Changed
- Making placeholders explicits by @gus-tsuga

## [opentelemetry-kube-stack-0.7.3] - 2026-07-01

### Added
- Align demo and kube-stack with OTel naming conventions (#95) by @abruneau in [#95](https://github.com/tsuga-dev/helm-charts/pull/95)

### Fixed
- List-form telemetry headers + collector version guard (#107) by @abruneau in [#107](https://github.com/tsuga-dev/helm-charts/pull/107)

### Changed
- Fix Old otel conventions (#98) by @abruneau in [#98](https://github.com/tsuga-dev/helm-charts/pull/98)
- Docs/readme charts update (#104) by @abruneau in [#104](https://github.com/tsuga-dev/helm-charts/pull/104)
- Remove payment log pod annotation and default to contrib image (#106) by @abruneau in [#106](https://github.com/tsuga-dev/helm-charts/pull/106)

## [opentelemetry-kube-stack-0.7.2] - 2026-06-11

### Changed
- Fix the configs with the new naming conventions from Otel (#93) by @abruneau in [#93](https://github.com/tsuga-dev/helm-charts/pull/93)

## [opentelemetry-kube-stack-0.7.1] - 2026-06-08

### Added
- Add cluster name and instance ID to collector telemetry (#89) by @abruneau in [#89](https://github.com/tsuga-dev/helm-charts/pull/89)

## [opentelemetry-kube-stack-0.7.0] - 2026-06-05

### Added
- Add pod watch, memory metrics, bump to 0.7.0 (#84) by @abruneau in [#84](https://github.com/tsuga-dev/helm-charts/pull/84)

### Fixed
- Export collector metrics through OTLP (#83) by @abruneau in [#83](https://github.com/tsuga-dev/helm-charts/pull/83)

## [opentelemetry-kube-stack-0.6.3] - 2026-05-20

### Added
- Add tusga-less example and update chart changelogs by @abruneau

### Changed
- Standardize YAML formatting checks (#82) by @abruneau in [#82](https://github.com/tsuga-dev/helm-charts/pull/82)
- Update default spanmetrics dims (#77) by @gus-tsuga in [#77](https://github.com/tsuga-dev/helm-charts/pull/77)

## [opentelemetry-kube-stack-0.6.2] - 2026-03-16

### Added
- Add per-chart changelogs and release notes from git-cliff by @abruneau
- Add per-component Tsuga exporter toggles by @abruneau

### Changed
- Update changelog templates and enhance validation by @abruneau

## [opentelemetry-kube-stack-0.6.1] - 2026-03-16

### Added
- Add k8sattributes to cluster receiver and k8s-objects example by @abruneau

### Changed
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.6.0] - 2026-03-13

### Added
- Enhance cluster receiver and daemonset metrics collection by @gus-tsuga
- Add permissions for Kubernetes events collection by @gus-tsuga

### Changed
- Bump chart version to 0.6.0 and update documentation by @gus-tsuga
- Make collectk8sobjects optional by @abruneau

## [opentelemetry-kube-stack-0.5.1] - 2026-03-12

### Added
- Add extraLabelMapping and extraAnnotationsMapping to statefulset by @abruneau

### Changed
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.4.1] - 2026-02-27

### Added
- Add statefulset collector template by @abruneau
- Add TargetAllocator CR template by @abruneau
- Complete targetAllocator and statefulset values by @abruneau
- Fix statefulset values documentation by @abruneau
- Add PrometheusCR RBAC rules for Target Allocator by @abruneau
- Add schema for targetAllocator and statefulset values by @abruneau
- Add target-allocator example by @abruneau

### Fixed
- Make replicas conditional, document TA coupling by @abruneau
- Guard TargetAllocator serviceAccount on serviceAccount.create by @abruneau
- Tolerations type, add serviceAccount guard test by @abruneau
- Add TA endpoint, POD_NAME, memory_limiter to statefulset collector by @abruneau
- Add EndpointSlices RBAC for TargetAllocator service discovery by @abruneau
- Fix replicas schema type (string → integer) by @abruneau
- Gate EndpointSlices RBAC on targetAllocator.enabled by @abruneau
- Add placeholder scrape_config for TargetAllocator override by @abruneau
- Shorten statefulset CR name to avoid 63-char label limit by @abruneau
- Add net.host.name and cumulativetodelta to statefulset collector by @abruneau
- Fix tolerations type for agent and cluster by @abruneau

### Changed
- Add statefulset collector-TA link tests by @abruneau
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.4.0] - 2026-02-17

### Added
- Add dynamic receiver discovery and multiline logs by @abruneau
- Make clusterName optional with warning by @abruneau
- Document operator and cert-manager requirements by @abruneau

### Fixed
- Update gitignore and operator condition by @abruneau

### Changed
- Add auto-instrumentation examples and testing framework by @abruneau
- Remove unused otel-crds dependency by @abruneau
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.3.0] - 2026-02-02

### Added
- Add auto-instrumentation support by @abruneau

## [opentelemetry-kube-stack-0.2.16] - 2026-02-02

### Added
- Configure batch processor with optimized settings by @abruneau

### Changed
- Merge commit '6ede1ed41f9b4daef4edba0a2907b60abe42b25c' by @abruneau
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.2.15] - 2026-01-14

### Changed
- Add 'addLogsVolumes' option to agent configuration for log collection in OpenTelemetry stack by @abruneau
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.2.14] - 2026-01-12

### Fixed
- Fix custom config not being taken in count by @abruneau

### Changed
- Enhance OpenTelemetry configuration by adding k8s_observer extension for improved Kubernetes resource observation. Update daemonset and service templates to include new logging receiver and adjust extraExtensions handling. by @abruneau
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.2.13] - 2026-01-12

### Changed
- Update OpenTelemetry configuration in README, schema, and values files to change 'extraExtensions' from object to array type for both agent and cluster services. by @abruneau
- Bump opentelemetry-kube-stack chart version to 0.2.13 by @abruneau

## [opentelemetry-kube-stack-0.2.12] - 2026-01-05

### Changed
- Bump chart version to 0.2.12 and remove 'exclude_dimensions' from daemonset configuration by @abruneau

## [opentelemetry-kube-stack-0.2.11] - 2026-01-05

### Changed
- Bump chart version to 0.2.11 and update spanmetrics connector configuration by @abruneau

## [opentelemetry-kube-stack-0.2.10] - 2025-12-17

### Changed
- Update OpenTelemetry kube-stack to version 0.2.10 and modify configuration to use NODE_IP for endpoint resolution by @abruneau

## [opentelemetry-kube-stack-0.2.9] - 2025-12-17

### Changed
- Add host filesystem support in daemonset configuration by @abruneau
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.2.8] - 2025-12-16

### Changed
- Add conditional log collection configuration in daemonset template by @abruneau
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.2.7] - 2025-12-15

### Changed
- Add Helm ownership annotations to all resources by @abruneau
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.2.6] - 2025-12-12

### Changed
- Fix regex in cluster name validation to allow underscores in addition to hyphens. by @abruneau
- Add annotations to OpenTelemetry configuration in _config.tpl by @abruneau
- Add OpenTelemetry configuration schema and enhance values.yaml by @abruneau
- Fix templates by @abruneau
- Add extraConnectors configuration to OpenTelemetry schema and values.yaml by @abruneau
- Fix _service.tpl by @abruneau
- Bump versions by @abruneau
- Update Doc by @abruneau
- Revert "Otel-demo-improvement" by @abruneau
- Add OpenTelemetry configuration and CI enhancements by @abruneau

## [opentelemetry-kube-stack-0.2.5] - 2025-10-31

### Changed
- Update OpenTelemetry Kube Stack to v0.2.5 by @abruneau
- Remove duplicated attributes by @abruneau
- Fix grammar by @abruneau
- Fix indentation in _config.tpl to properly align k8sattributes and labels sections by @abruneau

## [opentelemetry-kube-stack-0.2.4] - 2025-10-17

### Changed
- Remove 'k8sattributes' processor from cluster receiver configuration in example YAML files and Helm template. by @abruneau
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.2.3] - 2025-10-17

### Changed
- Add collection settings configuration to deploy script by @abruneau
- Add cluster name configuration to deploy script and Helm templates by @abruneau
- Update release workflow and increment OpenTelemetry Kube Stack chart version by @abruneau

## [opentelemetry-kube-stack-0.2.2] - 2025-10-07

### Changed
- Bump version by @abruneau

## [opentelemetry-kube-stack-0.2.1] - 2025-10-06

### Changed
- Enhance OpenTelemetry Kube Stack configuration and examples by @abruneau
- Update Helm chart and README for Tsuga integration by @abruneau

## [opentelemetry-kube-stack-0.2.0] - 2025-10-06

### Changed
- First commit by @abruneau
- Add Makefile for example generation and validation; update Helm chart configurations by @abruneau
[opentelemetry-kube-stack-0.10.1]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.10.0...opentelemetry-kube-stack-0.10.1

[opentelemetry-kube-stack-0.10.0]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.9.0...opentelemetry-kube-stack-0.10.0

[opentelemetry-kube-stack-0.9.0]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.7.4...opentelemetry-kube-stack-0.9.0

[opentelemetry-kube-stack-0.7.4]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.7.3...opentelemetry-kube-stack-0.7.4

[opentelemetry-kube-stack-0.7.3]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.7.2...opentelemetry-kube-stack-0.7.3

[opentelemetry-kube-stack-0.7.2]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.7.1...opentelemetry-kube-stack-0.7.2

[opentelemetry-kube-stack-0.7.1]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.7.0...opentelemetry-kube-stack-0.7.1

[opentelemetry-kube-stack-0.7.0]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.6.3...opentelemetry-kube-stack-0.7.0

[opentelemetry-kube-stack-0.6.3]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.6.2...opentelemetry-kube-stack-0.6.3

[opentelemetry-kube-stack-0.6.2]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.6.1...opentelemetry-kube-stack-0.6.2

[opentelemetry-kube-stack-0.6.1]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.6.0...opentelemetry-kube-stack-0.6.1

[opentelemetry-kube-stack-0.6.0]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.5.1...opentelemetry-kube-stack-0.6.0

[opentelemetry-kube-stack-0.5.1]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.5.0...opentelemetry-kube-stack-0.5.1

[opentelemetry-kube-stack-0.5.0]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.4.1...opentelemetry-kube-stack-0.5.0

[opentelemetry-kube-stack-0.4.1]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.4.0...opentelemetry-kube-stack-0.4.1

[opentelemetry-kube-stack-0.4.0]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.3.0...opentelemetry-kube-stack-0.4.0

[opentelemetry-kube-stack-0.3.0]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.16...opentelemetry-kube-stack-0.3.0

[opentelemetry-kube-stack-0.2.16]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.15...opentelemetry-kube-stack-0.2.16

[opentelemetry-kube-stack-0.2.15]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.14...opentelemetry-kube-stack-0.2.15

[opentelemetry-kube-stack-0.2.14]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.13...opentelemetry-kube-stack-0.2.14

[opentelemetry-kube-stack-0.2.13]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.12...opentelemetry-kube-stack-0.2.13

[opentelemetry-kube-stack-0.2.12]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.11...opentelemetry-kube-stack-0.2.12

[opentelemetry-kube-stack-0.2.11]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.10...opentelemetry-kube-stack-0.2.11

[opentelemetry-kube-stack-0.2.10]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.9...opentelemetry-kube-stack-0.2.10

[opentelemetry-kube-stack-0.2.9]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.8...opentelemetry-kube-stack-0.2.9

[opentelemetry-kube-stack-0.2.8]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.7...opentelemetry-kube-stack-0.2.8

[opentelemetry-kube-stack-0.2.7]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.6...opentelemetry-kube-stack-0.2.7

[opentelemetry-kube-stack-0.2.6]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.5...opentelemetry-kube-stack-0.2.6

[opentelemetry-kube-stack-0.2.5]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.4...opentelemetry-kube-stack-0.2.5

[opentelemetry-kube-stack-0.2.4]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.3...opentelemetry-kube-stack-0.2.4

[opentelemetry-kube-stack-0.2.3]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.2...opentelemetry-kube-stack-0.2.3

[opentelemetry-kube-stack-0.2.2]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.1...opentelemetry-kube-stack-0.2.2

[opentelemetry-kube-stack-0.2.1]: https://github.com/tsuga-dev/helm-charts/compare/opentelemetry-kube-stack-0.2.0...opentelemetry-kube-stack-0.2.1

<!-- generated by git-cliff -->
