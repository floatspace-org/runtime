# Floatspace runtime

Container image for Floatspace: QEMU/KVM with Neptune-accelerated
virtio-gpu (virglrenderer render server + DXVK-native D3D11), run rootless with
Podman on a Linux host.

Build requirements: `podman`, `python3`, and an x86_64 host.

```sh
bin/update-lock && bin/build   # refresh pins to upstream heads, build localhost/floatspace-runtime:0.1.0-latest
```

The image is described by `lock/latest.json` (Fedora base digest, upstream
revisions, guest tools ISO). `project.env` holds the project, org and image names.
Project patches, if any, live in `patches/<component>/` and are applied in order.

Licensed under the MIT licence, see `LICENSE`. Upstream components keep their
own licences and source revisions recorded in the lockfile.
