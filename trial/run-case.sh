#!/usr/bin/env bash
# usage: run-case.sh mount|extract|null N
set -euo pipefail
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
mode=$1 n=$2 pod=trial-tool-layers-$1-$2
nv() { awk '$3=="nvme0n1"{print $10*512}' /proc/diskstats; }
k3sw() { awk '$1=="259:0"{sub("wbytes=","",$3);print $3}' /sys/fs/cgroup/system.slice/k3s.service/io.stat; }
if [[ $mode == null ]]; then d0=$(nv); sleep "${NULL_SECONDS:-40}"; d1=$(nv); echo "RESULT $mode $n disk_delta=$((d1-d0)) seconds=${NULL_SECONDS:-40}"; exit 0; fi
vols=""; mounts=""; env=""
if [[ $mode == mount ]]; then
vols='
  - name: layer-rust
    image: {reference: "localhost:5000/tool-layer:trial-rust-1.95", pullPolicy: IfNotPresent}
  - name: layer-node
    image: {reference: "localhost:5000/tool-layer:trial-node-22", pullPolicy: IfNotPresent}'
mounts='
    - {name: layer-rust, mountPath: /opt/tool-layers/rust-1.95, readOnly: true}
    - {name: layer-node, mountPath: /opt/tool-layers/node-22, readOnly: true}'
else
env='
    env: [{name: TOOL_LAYER_REGISTRY, value: "10.42.0.1:5000"}, {name: TOOL_LAYER_REPO, value: tool-layer}]'
fi
d0=$(nv); k0=$(k3sw); t0=$(date +%s)
cat <<YAML | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: {name: $pod, namespace: default, labels: {trial: tool-layers}}
spec:
  hostUsers: false
  automountServiceAccountToken: false
  nodeName: homelab
  restartPolicy: Never
  terminationGracePeriodSeconds: 1
  containers:
  - name: runner
    image: ghcr.io/antimatter-studios/actions-runner:2.338.2-f8eda1f@sha256:45cd08946393074174d4b8117ea050887f20927c94c93787cf1d8a90f5394567
    imagePullPolicy: IfNotPresent
    command: [bash, -c, "bash /trial/job.sh; sleep 3600"]$env
    securityContext:
      allowPrivilegeEscalation: true
      appArmorProfile: {type: Unconfined}
      capabilities: {add: [SYS_ADMIN]}
      seccompProfile: {type: RuntimeDefault}
    resources:
      limits: {devic.es/fuse: "1", memory: 4Gi, ephemeral-storage: 10Gi}
      requests: {devic.es/fuse: "1", cpu: 250m, memory: 128Mi}
    volumeMounts:
    - {name: work, mountPath: /home/runner/_work}
    - {name: tmp, mountPath: /tmp}
    - {name: trial, mountPath: /trial, readOnly: true}$mounts
  volumes:
  - {name: work, emptyDir: {sizeLimit: 10Gi}}
  - {name: tmp, emptyDir: {}}
  - name: trial
    configMap: {name: trial-tool-layers, defaultMode: 0555}$vols
YAML
for i in $(seq 1 240); do
  ph=$(kubectl get pod $pod -o jsonpath='{.status.phase}' 2>/dev/null || true)
  kubectl logs $pod 2>/dev/null | grep -q JOB_DONE && break
  [[ $ph == Failed ]] && break
  sleep 1
done
t1=$(date +%s); sleep 2
uid=$(kubectl get pod $pod -o jsonpath='{.metadata.uid}')
cg=$(ls -d /sys/fs/cgroup/kubepods.slice/*/*pod${uid//-/_}.slice 2>/dev/null || ls -d /sys/fs/cgroup/kubepods.slice/*pod${uid//-/_}.slice 2>/dev/null)
pw=$(awk '$1=="259:0"{sub("wbytes=","",$3);print $3}' $cg/io.stat 2>/dev/null || echo NA)
d1=$(nv); k1=$(k3sw)
kubectl logs $pod > /home/chris/tmp/claude-1000/-mnt-storage-projects-captainsalvage-cth-b7ff3cb6-b14ebe2ae8459c0e/e672c835-c93f-47d0-af25-12c93f46cebe/scratchpad/log-$pod.txt 2>&1 || true
kubectl describe pod $pod | sed -n '/Events:/,$p' | tail -8
kubectl delete pod $pod --wait=false >/dev/null
echo "RESULT $mode $n pod_cgroup_wbytes=$pw k3s_cgroup_wbytes=$((k1-k0)) disk_delta=$((d1-d0)) seconds=$((t1-t0))"
