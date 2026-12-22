#!/bin/bash

# Deploy the NVIDIA Dynamo platform (operator, CRDs, etcd, NATS) on a clean EKS cluster.
# Ref: https://docs.nvidia.com/dynamo/kubernetes-deployment/deployment-guide/quickstart
#
# Assumes a vanilla cluster (GPU/EFA device plugins, FSx CSI, LWS CRD already installed).
# Fresh-install only: to move between Dynamo versions run ./remove.sh first, then this.
# In-place upgrades are not supported (etcd 3.5->3.6 data-dir and kai-scheduler CRD conflicts).
# From 1.7.x the chart also enforces this: a pre-install/pre-upgrade hook Job
# (<release>-dynamo-operator-check-upgrade-path) fails `helm upgrade` when it would skip a minor
# release (e.g. a live 1.5.x -> 1.7.1). On a clean namespace it finds no operator and passes.

export DYNAMO_NAMESPACE=${DYNAMO_NAMESPACE:-dynamo-system}
export DYNAMO_VERSION=${DYNAMO_VERSION:-"1.7.1"}

# 1.7.1 notes (vs 1.5.1):
# - Still no CRD pre-apply: the operator's crd-apply init container installs its CRDs. That set
#   adds dynamopoolrelays and lpxgraphdeployments.nvidia.com (the LPX integration stays off,
#   dynamo-operator.lpx.enabled=false). The experimental DGDR v1beta2 Run/Candidate CRDs install
#   only with dynamo-operator.dgdrV1Beta2.enabled=true (left false in values.yaml).
# - The preflight hook Jobs run docker.io/library/python:3.12-slim, so nodes need Docker Hub
#   egress, or override dynamo-operator.upgradePreflight.job.image and
#   dynamo-operator.grovePreflight.image to point at a mirror.
# - With an external Grove (global.grove.enabled=true, install=false), a Grove preflight requires
#   Grove >= v0.2.0-beta1 (the chart's dynamo.nvidia.com/grove-version annotation).
# - values.yaml is rebased on the 1.7.1 chart defaults (grove.crdInstaller.enabled was renamed
#   to upgradeCRDs, and new upgradePreflight/grovePreflight/lpx/dgdrV1Beta2 blocks were added). The
#   same local overrides are kept: bundled etcd + NATS, gp2 storage, empty operator image tag.

helm fetch https://helm.ngc.nvidia.com/nvidia/ai-dynamo/charts/dynamo-platform-${DYNAMO_VERSION}.tgz

helm upgrade --install dynamo-platform dynamo-platform-${DYNAMO_VERSION}.tgz --namespace "$DYNAMO_NAMESPACE" --create-namespace -f values.yaml

# Verify: Running is not started - wait for the operator rollout and the data plane to be Ready.
kubectl -n "$DYNAMO_NAMESPACE" rollout status deploy/dynamo-platform-dynamo-operator-controller-manager --timeout=300s
kubectl -n "$DYNAMO_NAMESPACE" wait pod dynamo-platform-etcd-0 --for=condition=Ready --timeout=300s
kubectl -n "$DYNAMO_NAMESPACE" wait pod dynamo-platform-nats-0 --for=condition=Ready --timeout=300s

echo ""
echo "Dynamo CRDs:"
kubectl get crd | grep "nvidia.com" | grep -E "dynamo|podsnapshot|snapshotjob|lpxgraphdeployment"
echo ""
kubectl -n "$DYNAMO_NAMESPACE" get pods
