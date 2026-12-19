#!/usr/bin/env bash
# Put the k3d oracle on localhost:8080, as the compose network publishes it.
#
# Usage: scripts/k3d-port-forward.sh PIDFILE LOG KUBECTL...
#   KUBECTL... runs kubectl against the k3d cluster (k3d.mk passes
#   fabric-network-builder's `k3d.sh kubectl`).
#
# Why a script: a bare background `kubectl port-forward` fails quietly, and
# make up would still report the oracle as up.
#   - After a helm upgrade (make upgrade) the old oracle pod can still be
#     terminating. port-forward to the Service picks one pod, often the one
#     that has been ready longest, so it can bind to the old pod and exit when
#     that pod goes. So wait for the rollout and for the old pods to go first.
#   - If something else holds 8080 (a mem-up or compose oracle), kubectl
#     exits at once, and only its log says why. So check that it is still
#     running and answering before saying the oracle is up.
# nohup: CI runs make under `script`, whose pty sends SIGHUP to background
# jobs when make exits.
set -euo pipefail

PIDFILE="$1"
LOG="$2"
shift 2
NS=sandbox
DEPLOY=umbrella-oracle

if [ -f "$PIDFILE" ]; then
    kill "$(cat "$PIDFILE")" 2>/dev/null || true
    rm -f "$PIDFILE"
fi

"$@" -n "$NS" rollout status "deploy/$DEPLOY" --timeout=180s
want="$("$@" -n "$NS" get "deploy/$DEPLOY" -o jsonpath='{.spec.replicas}')"
for _ in $(seq 1 60); do
    have="$("$@" -n "$NS" get pods -l app.kubernetes.io/name=oracle --no-headers | wc -l)"
    [ "$have" -le "$want" ] && break
    sleep 2
done

nohup "$@" -n "$NS" port-forward "svc/$DEPLOY" 8080:80 >"$LOG" 2>&1 &
echo $! >"$PIDFILE"

for _ in $(seq 1 15); do
    sleep 1
    if ! kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
        echo "k3d-port-forward: kubectl port-forward exited:" >&2
        tail -n 5 "$LOG" >&2
        rm -f "$PIDFILE"
        exit 1
    fi
    if curl -s -o /dev/null http://localhost:8080/; then
        echo "Oracle: http://localhost:8080 (log $LOG)"
        exit 0
    fi
done
echo "k3d-port-forward: nothing answers on localhost:8080:" >&2
tail -n 5 "$LOG" >&2
exit 1
