#!/bin/bash
kind delete cluster --name kind-cilium-mesh-1 
kind delete cluster --name kind-cilium-mesh-2

set -euo pipefail

KUBE_SYSTEM_NAMESPACE="kube-system"

CILIUM_NAMESPACE="${KUBE_SYSTEM_NAMESPACE}"
CILIUM_VERSION="v1.18.4"
CLUSTER_NAME_PREFIX="kind-cilium-mesh-"
CLUSTER_1_NAME="${CLUSTER_NAME_PREFIX}1"
CLUSTER_1_CONTEXT="kind-${CLUSTER_1_NAME}"
CLUSTER_2_NAME="${CLUSTER_NAME_PREFIX}2"
CLUSTER_2_CONTEXT="kind-${CLUSTER_2_NAME}"
NS=kube-system
ROOT="$(git rev-parse --show-toplevel)"

read GUSER PASS <<< $(echo cgr.dev | docker-credential-cgr get | jq -r '"\(.Username) \(.Secret)"')

function info() {
    echo "=> ${1}"
}

pushd "${ROOT}" > /dev/null

info "Creating the clusters..."
kind create cluster --name "${CLUSTER_1_NAME}" --config "${CLUSTER_1_NAME}/kind.yaml"
kind create cluster --name "${CLUSTER_2_NAME}" --config "${CLUSTER_2_NAME}/kind.yaml"



info "Installing Cilium...."
kubectl config use "${CLUSTER_1_CONTEXT}"

kubectl -n $NS create secret docker-registry cgrcred --docker-server=cgr.dev --docker-username=$GUSER --docker-password=$PASS
cilium install --set cluster.name="${CLUSTER_1_NAME}" --set cluster.id="${CLUSTER_1_NAME/${CLUSTER_NAME_PREFIX}/}" --set ipam.mode=kubernetes  --version "${CILIUM_VERSION}" \
  --set clustermesh.apiserver.image.repository=cgr.dev/chainguard-private/cilium-clustermesh-apiserver \
  --set clustermesh.apiserver.image.useDigest="false" \
  --set imagePullSecrets[0].name=cgrcred


kubectl config use "${CLUSTER_2_CONTEXT}"
kubectl -n $NS create secret docker-registry cgrcred --docker-server=cgr.dev --docker-username=$GUSER --docker-password=$PASS
cilium install --set cluster.name="${CLUSTER_2_NAME}" --set cluster.id="${CLUSTER_2_NAME/${CLUSTER_NAME_PREFIX}/}" --set ipam.mode=kubernetes  --version "${CILIUM_VERSION}" \
  --set clustermesh.apiserver.image.repository=cgr.dev/chainguard-private/cilium-clustermesh-apiserver \
  --set clustermesh.apiserver.image.digest="" \
  --set imagePullSecrets[0].name=cgrcred


info "Creating the cluster mesh..."
cilium clustermesh enable --context "${CLUSTER_1_CONTEXT}" --service-type NodePort
cilium clustermesh enable --context "${CLUSTER_2_CONTEXT}" --service-type NodePort
cilium clustermesh status --context "${CLUSTER_1_CONTEXT}" --wait
cilium clustermesh status --context "${CLUSTER_2_CONTEXT}" --wait
cilium clustermesh connect --context "${CLUSTER_1_CONTEXT}" --destination-context "${CLUSTER_2_CONTEXT}"
cilium clustermesh status --context "${CLUSTER_1_CONTEXT}" --wait
cilium clustermesh status --context "${CLUSTER_2_CONTEXT}" --wait

info "Deploying the test application..."
kubectl config use "${CLUSTER_1_CONTEXT}"
kubectl apply -f "${ROOT}/common/rebel-base.yaml" -f "https://raw.githubusercontent.com/cilium/cilium/${CILIUM_VERSION}/examples/kubernetes/clustermesh/cluster1.yaml"
kubectl config use "${CLUSTER_2_CONTEXT}"
kubectl apply -f "${ROOT}/common/rebel-base.yaml" -f "https://raw.githubusercontent.com/cilium/cilium/${CILIUM_VERSION}/examples/kubernetes/clustermesh/cluster2.yaml"

popd > /dev/null
