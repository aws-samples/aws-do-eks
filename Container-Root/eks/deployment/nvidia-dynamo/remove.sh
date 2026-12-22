#!/bin/bash

# Remove the NVIDIA Dynamo platform and return the cluster to its pre-deploy state.
# Ref: https://docs.nvidia.com/dynamo/kubernetes-deployment/deployment-guide

export DYNAMO_NAMESPACE=${DYNAMO_NAMESPACE:-dynamo-system}

# 1. Delete all Dynamo custom resources first so their finalizers run while the operator is alive.
for CRD in $(kubectl get crd -o name | grep "nvidia.com" | grep -E "dynamo|podsnapshot|snapshotjob|lpxgraphdeployment"); do
    RESOURCE=$(basename $CRD | cut -d. -f1)
    kubectl delete $RESOURCE --all -A --ignore-not-found --timeout=120s
done

# 2. Uninstall the platform release (operator, etcd, NATS).
helm delete dynamo-platform -n $DYNAMO_NAMESPACE

# 2b. 1.7.x preflight hook objects survive `helm delete` (hook-delete-policy before-hook-creation).
#     The upgrade-path check's ServiceAccount/Role/RoleBinding are namespaced and go with the
#     namespace below; the Grove preflight (only when an external Grove is enabled) also leaves a
#     cluster-scoped ClusterRole/ClusterRoleBinding named <release>-dynamo-operator-check-grove-*.
kubectl get clusterrolebinding,clusterrole -o name | grep "dynamo-operator-check-grove" | xargs -r kubectl delete

# 3. Delete the Dynamo CRDs. Match every group the operator/chart installs: dynamo*.nvidia.com,
#    podsnapshot*.nvidia.com (a bare "dynamo" grep leaves these behind), snapshotjobs (when the
#    snapshot subchart was installed) and, from 1.7.x, lpxgraphdeployments.nvidia.com. The
#    externally-installed LPX scheduler CRDs (scheduling.lpu.nvidia.com) are left alone.
kubectl get crd -o name | grep "nvidia.com" | grep -E "dynamo|podsnapshot|snapshotjob|lpxgraphdeployment" | xargs -r kubectl delete

# 4. Delete the PVCs helm leaves behind (etcd data, NATS JetStream), then the namespace.
kubectl delete pvc --all -n $DYNAMO_NAMESPACE --ignore-not-found --timeout=120s
kubectl delete namespace $DYNAMO_NAMESPACE --ignore-not-found --timeout=120s

# 5. Verify zero residue - all five checks should print nothing.
echo ""
echo "Verifying removal (all of the following should be empty):"
kubectl get crd | grep "nvidia.com" | grep -E "dynamo|podsnapshot|snapshotjob|lpxgraphdeployment"
kubectl get namespace $DYNAMO_NAMESPACE 2>/dev/null
helm list -n $DYNAMO_NAMESPACE 2>/dev/null | grep dynamo-platform
kubectl get pv 2>/dev/null | grep $DYNAMO_NAMESPACE
kubectl get clusterrolebinding,clusterrole -o name | grep "dynamo-operator-check-grove"
echo "Done."
