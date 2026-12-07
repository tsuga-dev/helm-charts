{{/*
OpenTelemetry Collector Configuration Helper Templates
*/}}

{{/*
Generate environment variables for OpenTelemetry Collector
*/}}
{{- define "opentelemetry-kube-stack.collectorEnv" -}}
{{- if include "opentelemetry-kube-stack.tsugaEnabled" . }}
- name: TSUGA_OTLP_ENDPOINT
  valueFrom:
    secretKeyRef:
      name: {{ include "opentelemetry-kube-stack.secretName" . }}
      key: {{ include "opentelemetry-kube-stack.secretKey" (dict "keyName" "TSUGA_OTLP_ENDPOINT" "Values" .Values) }}
- name: TSUGA_API_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "opentelemetry-kube-stack.secretName" . }}
      key: {{ include "opentelemetry-kube-stack.secretKey" (dict "keyName" "TSUGA_API_KEY" "Values" .Values) }}
{{- end }}
- name: MY_POD_IP
  valueFrom:
    fieldRef:
      apiVersion: v1
      fieldPath: status.podIP
- name: NODE_IP
  valueFrom:
    fieldRef:
      apiVersion: v1
      fieldPath: status.hostIP
- name: POD_NAME
  valueFrom:
    fieldRef:
      apiVersion: v1
      fieldPath: metadata.name
- name: POD_UID
  valueFrom:
    fieldRef:
      apiVersion: v1
      fieldPath: metadata.uid
- name: K8S_NODE_NAME
  valueFrom:
    fieldRef:
      apiVersion: v1
      fieldPath: spec.nodeName
{{- end }}

{{/*
The resource_detection processor, shared by all three collectors.

override: false, against the processor's own default of true, so a detected
value never replaces a cloud.* or host.* attribute an instrumented application
already set.

timeout falls back to 15s rather than rendering as 0s, which would expire the
detection context before the first call and fail Start(). Config squashes
confighttp.ClientConfig, so this one value is both the HTTP client timeout and
the deadline for the whole detection pass — it is not applied per detector.
*/}}
{{- define "opentelemetry-kube-stack.resourceDetection" -}}
resource_detection:
  detectors:
    {{- toYaml .Values.resourceDetection.detectors | nindent 4 }}
  timeout: {{ .Values.resourceDetection.timeout | default "15s" }}
  override: false
{{- end }}

{{/*
The batch processor, shared by all three collectors. No default pipeline uses it:
batching happens in the exporter's sending_queue (see tsugaExporters). It stays
defined only so user extraPipelines/extraProcessors that name batch keep loading.

send_batch_max_size defaults to the same value as send_batch_size so the timeout
can never assemble a batch larger than the exporter will accept. timeout is only
emitted when set, so the processor's own 200ms default applies otherwise.
*/}}
{{- define "opentelemetry-kube-stack.batch" -}}
batch:
  send_batch_size: {{ .Values.batch.sendBatchSize | default 5000 }}
  send_batch_max_size: {{ .Values.batch.sendBatchMaxSize | default 5000 }}
  {{- with .Values.batch.timeout }}
  timeout: {{ . }}
  {{- end }}
{{- end }}

{{/*
The Kubernetes metadata that k8s_attributes attaches, shared by all three
collectors. Emitted as a bare list, so callers supply their own indentation.

service.name and service.version are not just static fields: including them
here activates the processor's own built-in implementation of the OTel k8s
service.name/service.version precedence (see
https://opentelemetry.io/docs/specs/semconv/non-normative/k8s-attributes/) —
app.kubernetes.io/instance and app.kubernetes.io/name pod labels, the full
owner-kind ancestor chain (deployment, replicaset, statefulset, daemonset,
cronjob, job), and, for service.version, the app.kubernetes.io/version label
and a container-image-tag fallback. That's also why each collector's
extract.labels has no service.name/service.version entry of its own: the spec
defines those only as pod annotations, and a same-named labels rule runs
before the app.kubernetes.io/instance/name copy above, so it would silently
lose precedence to them.

k8s.replicaset.name identifies a Deployment's revision, which is what
faulty-deployment detection keys on. While k8s.pod.name or k8s.pod.uid is
in the list it adds no series: each pod belongs to exactly one ReplicaSet for
its whole life.

k8s.container.name, container.id, container.image.name and
container.image.tags are added for direct container-image visibility, and
service.version's image-tag tier resolves without them. They resolve for any
single-container pod without extra wiring; a multi-container pod only resolves
them on the logs pipeline, where the file_log receiver's container parser
operator already sets k8s.container.name as an incoming resource attribute (the
association the processor needs — see its README, "Additional container level
attributes").
*/}}
{{- define "opentelemetry-kube-stack.k8sAttributesMetadata" -}}
{{ toYaml (.Values.k8sAttributes.metadata | default (list "k8s.namespace.name" "k8s.deployment.name" "k8s.replicaset.name" "k8s.statefulset.name" "k8s.daemonset.name" "k8s.cronjob.name" "k8s.job.name" "k8s.node.name" "k8s.pod.name" "k8s.pod.uid" "k8s.pod.start_time" "service.name" "service.version" "k8s.container.name" "container.id" "container.image.name" "container.image.tags")) }}
{{- end }}

{{/*
Generate Tsuga exporters configuration

Batching happens here rather than in a batch processor, sized by the same
batch.* values. The queue is sized in items: left at the default requests sizer,
batch.sizer would inherit it and be rejected (batch accepts items or bytes
only), and 1000 un-batched requests would hold far less than the 1000 full
batches the processor used to queue. 100000 items is 20 default batches, enough
to keep the exporter's 10 default consumers busy.
*/}}
{{- define "opentelemetry-kube-stack.tsugaExporters" -}}
otlp_http/tsuga:
  endpoint: ${TSUGA_OTLP_ENDPOINT}
  headers:
    Authorization: Bearer ${TSUGA_API_KEY}
  encoding: {{ .Values.tsuga.encoding | default "json" }}
  compression: {{ .Values.tsuga.compression | default "gzip" }}
  sending_queue:
    sizer: items
    queue_size: 100000
    batch:
      min_size: {{ .Values.batch.sendBatchSize | default 5000 }}
      max_size: {{ .Values.batch.sendBatchMaxSize | default 5000 }}
      {{- with .Values.batch.timeout }}
      flush_timeout: {{ . }}
      {{- end }}
{{- end }}

{{/*
Fail the render if the given collector image is older than v0.162.0. The fail
message below carries the reasons; the point of checking is that the symptom
would otherwise be silently missing attributes rather than a crash.

Takes one image string: the image the collector being rendered will actually run.
Each collector template calls this for its own image, and only when it is
rendering the default config — a collector using customConfig is not bound by
what the default config happens to reference.

Only a parseable semver tag can be checked; ":latest" resolves at runtime and is
skipped.
*/}}
{{- define "opentelemetry-kube-stack.assertCollectorVersion" -}}
{{- if . -}}
{{- $tag := trimPrefix "v" (. | toString | splitList ":" | last) -}}
{{/*
Compare only the leading major.minor.patch: semver treats a suffixed tag like
0.156.0-amd64 as a prerelease, and excludes prereleases from a constraint that
has none, so comparing the whole tag would let it past the floor.
*/}}
{{- $core := regexFind "^[0-9]+\\.[0-9]+\\.[0-9]+" $tag -}}
{{- if $core -}}
{{- if semverCompare "< 0.162.0" $core -}}
{{- fail (printf "collector image %q is older than v0.162.0. This chart's default config extracts container.image.tags, which a collector only emits from v0.161.0, once processor.k8sattributes.EmitV1K8sConventions is enabled by default. Its exceptions connector only copies the span's resource (service, Kubernetes and cluster attributes) onto the logs it generates from v0.162.0. Below that the config loads and those attributes are silently absent. Either pin a v0.162.0+ image, or stay on chart 0.16.x." .) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Collector self-telemetry, shared by all three collectors. This configures the
collector's own embedded SDK, which sits outside the pipeline graph, so these
metrics still arrive when a pipeline is wedged.

The endpoint carries the /v1/metrics path while the otlp_http/tsuga exporter
takes the bare endpoint. That asymmetry is required: the collector's otlphttp
exporter appends the signal path itself, whereas the SDK's declarative config
expects it already present. Harmonising them breaks self-telemetry.
*/}}
{{- define "opentelemetry-kube-stack.otelTelemetry" -}}
{{/*
An inline map, not the resource.attributes array the collector prefers. The
operator types resource as map[string]*string, so the array form fails to
unmarshal and it replaces the whole telemetry block with an empty map, dropping
every attribute. Migrate this with the operator bump, not before.

service.name is per component: left unset, every collector reports as
otelcol-contrib and the agent, cluster receiver, statefulset and profiling
collectors cannot be told apart in their own metrics.
*/}}
resource:
  service.name: otel-collector-{{ .component }}
  k8s.cluster.name: {{ include "opentelemetry-kube-stack.clusterName" .root }}
  service.instance.id: ${POD_UID}
{{- if include "opentelemetry-kube-stack.tsugaEnabled" .root }}
metrics:
    readers:
    - periodic:
        exporter:
            otlp:
                protocol: http/protobuf
                headers:
                    - name: Authorization
                      value: Bearer ${TSUGA_API_KEY}
                endpoint: ${TSUGA_OTLP_ENDPOINT}/v1/metrics
{{- end }}
{{- end }}
