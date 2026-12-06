# Docker and Podman inside the guest

The entrypoint starts `dockerd` and stops it when the main command exits or the
entrypoint receives a stop signal. Podman is daemonless. With crun 1.31 and
libkrun 1.19.8, host-side `podman stop` did not forward the stop signal into the
guest. Stop workloads from inside the guest when they need a clean shutdown.

Engine images, containers, and volumes survive restarts in the writable layer
and are lost on recreation. Runtime files under `/run` reset on guest boot.
Both engines use `vfs` storage, which uses more space and is slower than
overlay. Podman resolves short image names to Docker Hub, like Docker.
Builds share the guest's CPU and memory limits (4 CPUs and 4 GB by default).

## Networking

- Use `docker run --network host`, `network_mode: host` in inner Compose files,
  and `docker build --network=host`. Podman builds have network by default.
  Stock `krun` uses a socket relay (TSI) and its kernel lacks the iptables
  support Docker's NAT needs. [`docker-daemon.json`](../docker-daemon.json)
  disables Docker's firewall rules and default bridge. Bridge networking,
  service-name DNS between inner containers, and `-p` publishing are unavailable.
- Host-network workloads share the guest's ports. Assign each a distinct port
  and reach it from the host [through GOST](proxy.md#use-from-the-host).
- If GOST cannot resolve `opencode` (observed with Ubuntu's rootless Podman 4.9),
  use the OpenCode guest's Compose-network IP from `podman inspect`.

## Smoke test

On a host with `krun` registered:

```sh
docker build -t opencode-tools:local .
docker run --rm --runtime=krun opencode-tools:local docker run --rm --network host hello-world
docker run --rm --runtime=krun opencode-tools:local podman run --rm --network host hello-world
```

Select `runtime: krun` alone; the executable already sets its handler, and
crun 1.30 rejects setting it twice.

On rootless Podman, if `/dev/kvm` is group-owned, start from a session with
the `kvm` group and pass `--device /dev/kvm --group-add keep-groups` to the
outer `podman run`. With a Compose provider that passes these options through,
use `devices: ["/dev/kvm"]` and `group_add: [keep-groups]` on each `krun` service.

If registry DNS times out, try a read-only bind to `/etc/resolv.conf` and run
outer Podman with `--dns none`. The resolver file should contain
`nameserver <upstream-ip>` and `options use-vc` on separate lines. Use a
reachable resolver that supports DNS over TCP. This bypasses Compose DNS for
that guest; it does not fix GOST's lookup of Compose service names.
