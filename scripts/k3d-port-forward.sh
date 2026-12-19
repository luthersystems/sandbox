#!/usr/bin/env bash
# Put a Service of the k3d sandbox on a localhost port, as the compose network
# publishes the oracle on 8080 and its tracing stack Grafana on 3000.
#
# Usage: scripts/k3d-port-forward.sh NAME NS DEPLOY SVC LOCAL:REMOTE APP KUBECTL...
#   NAME      the forward's name: build/k3d-port-forward-NAME.{pid,log}
#   NS        namespace of the Deployment and Service
#   DEPLOY    the Deployment behind the Service, waited for first
#   SVC       the Service to forward
#   APP       the pods' app.kubernetes.io/name label
#   KUBECTL... runs kubectl against the k3d cluster (k3d.mk passes
#   fabric-network-builder's `k3d.sh kubectl`).
#
# Why a script: a bare background `kubectl port-forward` fails quietly, and
# make up would still report the service as up.
#   - After a helm upgrade (make upgrade) the old pod can still be
#     terminating. port-forward to a Service picks one pod, often the one
#     that has been ready longest, so it can bind to the old pod and exit when
#     that pod goes. So wait for the rollout and for the old pods to go first.
#   - If something else holds the port (a mem-up or compose network), kubectl
#     exits at once, and only its log says why. So check that it is still
#     running and answering before saying the service is up.
# nohup: CI runs make under `script`, whose pty sends SIGHUP to background
# jobs when make exits.
set -euo pipefail

[ $# -ge 7 ] || { echo "usage: $0 NAME NS DEPLOY SVC LOCAL:REMOTE APP KUBECTL..." >&2; exit 2; }
NAME="$1" NS="$2" DEPLOY="$3" SVC="$4" PORTS="$5" APP="$6"
shift 6
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/build"
PIDFILE="$DIR/k3d-port-forward-$NAME.pid"
LOG="$DIR/k3d-port-forward-$NAME.log"
LOCAL="${PORTS%%:*}"
mkdir -p "$DIR"

if [ -f "$PIDFILE" ]; then
    kill "$(cat "$PIDFILE")" 2>/dev/null || true
    rm -f "$PIDFILE"
fi

"$@" -n "$NS" rollout status "deploy/$DEPLOY" --timeout=180s
want="$("$@" -n "$NS" get "deploy/$DEPLOY" -o jsonpath='{.spec.replicas}')"
for _ in $(seq 1 60); do
    have="$("$@" -n "$NS" get pods -l "app.kubernetes.io/name=$APP" --no-headers | wc -l)"
    [ "$have" -le "$want" ] && break
    sleep 2
done

nohup "$@" -n "$NS" port-forward "svc/$SVC" "$PORTS" >"$LOG" 2>&1 &
echo $! >"$PIDFILE"

for _ in $(seq 1 15); do
    sleep 1
    if ! kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
        echo "k3d-port-forward: kubectl port-forward of $SVC exited:" >&2
        tail -n 5 "$LOG" >&2
        rm -f "$PIDFILE"
        exit 1
    fi
    if curl -s -o /dev/null "http://localhost:$LOCAL/"; then
        echo "$NAME: http://localhost:$LOCAL (log build/k3d-port-forward-$NAME.log)"
        exit 0
    fi
done
echo "k3d-port-forward: nothing answers on localhost:$LOCAL:" >&2
tail -n 5 "$LOG" >&2
exit 1
