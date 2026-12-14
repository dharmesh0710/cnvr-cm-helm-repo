{{/*
Expand the name of the chart.
*/}}
{{- define "cnvr-cm.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "cnvr-cm.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Chart label value.
*/}}
{{- define "cnvr-cm.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels.
*/}}
{{- define "cnvr-cm.labels" -}}
helm.sh/chart: {{ include "cnvr-cm.chart" . }}
{{ include "cnvr-cm.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: cnvr
environment: {{ .Values.environment | quote }}
{{- end }}

{{/*
Selector labels (includes k8s-app: cm to align with existing CNCO label conventions).
*/}}
{{- define "cnvr-cm.selectorLabels" -}}
app.kubernetes.io/name: {{ include "cnvr-cm.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
k8s-app: {{ .Values.appLabel | default "cm" }}
{{- end }}

{{/*
ServiceAccount name.
*/}}
{{- define "cnvr-cm.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "cnvr-cm.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}
