# The sandbox on a local k3d cluster

`make up` runs the whole sandbox on a local Kubernetes cluster (k3d: k3s in
Docker): the Fabric network, the phylum, the shiroclient gateway and the
oracle. The mars Ansible roles and Helm charts that deploy a sandbox on EKS
deploy each piece, so a chart or role that breaks on a cluster breaks here
the same way, and you can debug it with kubectl.

```sh
make up            # about 5 minutes; the oracle is then on http://localhost:8080
make integration   # the martin e2e tests against it
make upgrade       # the phylum and oracle you just built, on the running network
make k3d-check     # every peer on the channel, chaincode committed
make down
```

It needs Docker, [k3d](https://k3d.io) and kubectl. `make integration` runs
martin on the host's network to reach the forwarded oracle, which on macOS
needs Docker Desktop's host networking turned on.

`FABRIC_COMPOSE=true make up` (and `down`, `upgrade`, `integration`) runs the
old Docker Compose network instead, for now. Tracing (`TRACING=1`) still
needs it. `make mem-up` is unchanged.

## Why

The compose network ran the peers, gateway and oracle as plain containers
from fabric-network-builder's compose files, while a deployed sandbox runs
on EKS from the mars roles and charts. A bug in that second path (a chart
value, a role, a Fabric script) showed only on a cluster in the cloud. Now
the same roles and charts run on a laptop and in CI (the `k3d` job of
`sandbox.yml`).

## How it works

fabric-network-builder's `k3d/k3d.sh`, from the release `FNB_K3D_VERSION`
pins, makes the cluster and the crypto material and runs mars's plays from
the mars image `MARS_VERSION` pins. This directory is the mars project they
run in:

1. `k3d.sh cluster`: a one-node k3d cluster named `sandbox`.
2. `k3d.sh crypto`: crypto material from fabric-network-builder, sized by
   `inventories/k3d/group_vars/all/env.yaml` (1 org, 1 peer, 1 orderer, as
   the compose network).
3. `k3d.sh fabric`: mars's `local/k3d/fabric.yaml`, the orderer, CA, peer,
   channel and the substrate chaincode as a service.
4. `k3d image import`: the `sandbox/oracle` image that `make portal-image`
   built. The oracle chart is told never to pull it.
5. `k3d.sh phylum`: the phylum `make phylum` built, under a new version each
   run, as the compose network did.
6. `k3d.sh playbook app.yaml`: the gateway and oracle by mars's umbrella
   role, with the values in `inventories/k3d/group_vars/all/sandbox.yaml`.
7. A `kubectl port-forward` puts the oracle on `localhost:8080`.

`make upgrade` runs steps 4 to 7 again.

The gateway runs in substrate's demo mode, as the compose network does
without `.luther-license.yaml`: the network stops after 1,500 blocks or 7
days. The deployed sandbox's ingress (an AWS load balancer) and connectorhub
are not here yet.

To try a mars change, set `MARS_DEV_ROOT` to a mars checkout: its roles and
plays replace the image's. `FNB_K3D_DIR=<builder checkout>/k3d` does the same
for the script. `K3D_NESTED=true` and `K3D_CA_BUNDLE` are for a cluster
inside a container (fabric-network-builder `k3d/README.md`).
