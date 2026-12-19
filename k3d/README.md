# The sandbox on a local k3d cluster

`make k3d-up` runs the whole sandbox on a local Kubernetes cluster (k3d:
k3s in Docker): the Fabric network, the phylum, the shiroclient gateway and
the oracle. The mars roles that make a deployed sandbox make each piece, so
a local run is the same shape as a deployment. `make up` still runs the Docker
Compose network, which is the quicker loop for phylum work.

```sh
make k3d-up            # about 5 minutes in a dev container; the oracle is then on http://localhost:8080
make k3d-integration   # the martin e2e tests against it
make k3d-check         # every peer on the channel, chaincode committed
make k3d-down
```

It needs Docker, [k3d](https://k3d.io) and kubectl. `make k3d-integration`
runs martin on the host's network to reach the forwarded oracle, which on
macOS needs Docker Desktop's host networking turned on.

## Why

The compose network runs the peers, gateway and oracle as plain containers,
from fabric-network-builder's compose files. A deployed sandbox runs on EKS,
from the mars Ansible roles and Helm charts. A bug in that second path (a
chart value, a role, a Fabric script) showed only on a cluster in AWS. Here
the same roles and charts run on a laptop and in CI (the `k3d` job of
`sandbox.yml`).

## How it works

mars's `local/k3d/k3d.sh` (luthersystems/mars `docs/local-k3d.md`) does the
work. `k3d.mk` takes a copy of it from the mars image that `MARS_VERSION`
pins, so the local network runs a known mars release:

1. `k3d.sh cluster`: a one-node k3d cluster named `sandbox`.
2. `k3d image import`: the `sandbox/oracle` image that `make portal-image`
   built. The oracle chart is told never to pull it.
3. `k3d.sh crypto`: crypto material from fabric-network-builder, sized by
   `inventories/k3d/group_vars/all/env.yaml` (1 org, 1 peer, 1 orderer, as
   the compose network).
4. `k3d.sh fabric`: orderer, CA, peer, channel and the substrate chaincode as
   a service.
5. `k3d.sh phylum`: the phylum `make phylum` built, under a new version
   each run, as `make up` does.
6. `k3d.sh playbook app.yaml`: the gateway and oracle by mars's umbrella
   role, with the values in `inventories/k3d/group_vars/all/sandbox.yaml`.
7. A `kubectl port-forward` puts the oracle on `localhost:8080`.

The gateway runs in substrate's demo mode, as the compose network does
without `.luther-license.yaml`: the network stops after 1,500 blocks or 7
days. The deployed sandbox's ingress (an AWS load balancer) and
connectorhub are not here yet.

To try a mars change, point `MARS_K3D_DIR` at a mars checkout's
`local/k3d`; its roles are then used too. `K3D_NESTED=true` and
`K3D_CA_BUNDLE` are for a cluster inside a container (mars
`docs/local-k3d.md`).
