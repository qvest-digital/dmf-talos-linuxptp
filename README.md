# dmf-talos-linuxptp

linuxptp and chrony on `scratch`: four statically linked binaries and their
licence texts.

It exists because immutable, container-optimised Linux distributions such as
Talos Linux have no package manager, so PTP has to arrive as a container. We
use it for SMPTE ST 2059-2 time sync on ST 2110 media networks, where PTP runs
in the host network namespace against the NIC's PTP hardware clock and pods
read the time from there.

## Image

```
ghcr.io/qvest-digital/dmf-talos-linuxptp:<version>
```

`/usr/sbin/ptp4l`, `/usr/sbin/phc2sys`, `/usr/sbin/pmc`, `/usr/sbin/chronyd`.
`ptp4l` is the entrypoint. `/var/run` exists because `ptp4l` opens its
management socket at `/var/run/ptp4l` and there is no shell in the image to
create the directory later.

## Running

```
docker run --rm --network host \
  --cap-add NET_ADMIN --cap-add SYS_TIME \
  --device /dev/ptp0 \
  -v "$PWD/ptp4l.conf:/etc/ptp4l.conf:ro" \
  ghcr.io/qvest-digital/dmf-talos-linuxptp:<version> \
  -f /etc/ptp4l.conf -i eth0 -H
```

From the host it needs:

- the host network namespace, since PTP is exchanged on a real interface
- the PTP hardware clock of that interface as `/dev/ptpN`, for `ptp4l -H` and
  for `phc2sys`
- `CAP_NET_ADMIN`, to turn hardware timestamping on for the interface
- `CAP_SYS_TIME`. `ptp4l` needs it too, not only `phc2sys`: without it the
  kernel clock status and TAI offset cannot be set and it logs `failed to set
  the clock status: Operation not permitted` on every start

Interface names are not portable between machines. Pass `-i` at launch from
something that resolved the name on the host rather than fixing it in the
config file.

`chronyd` disciplines the system clock from NTP and needs `CAP_SYS_TIME` only.
It takes its directives as arguments, so it runs without a configuration file:

```
docker run --rm --network host --cap-drop ALL --cap-add SYS_TIME \
  --entrypoint /usr/sbin/chronyd \
  ghcr.io/qvest-digital/dmf-talos-linuxptp:<version> \
  -d "server <address> iburst" rtcsync "cmdport 0" "bindcmdaddress /" "pidfile /"
```

It is built without NTS, privilege drop and seccomp filter.

The image carries no configuration. linuxptp ships profile configs in its
source tree; mount the one you want.

## Versions

Releases are cut by release-please from Conventional Commits, and the version
is this repository's, not linuxptp's. The linuxptp version is pinned in the
`Dockerfile` and reported by `ptp4l -v`, the chrony version by `chronyd -v`.

## Licence

linuxptp is GPL-2.0-or-later, chrony GPL-2.0-only. The `Dockerfile` pins the
exact upstream tags and commits the binaries are built from, and the image ships
linuxptp's licence text at `/usr/share/licenses/linuxptp/COPYING`, chrony's is
at `/usr/share/licenses/chrony/COPYING`. The binaries are linked statically
against musl libc (MIT), whose licence text is at
`/usr/share/licenses/musl/COPYRIGHT`.

## Sources

The binaries are built from these sources, pinned in the `Dockerfile`. The
image label `com.qvest-digital.corresponding-source` points to this section.

- linuxptp: tag
  [v4.4](https://github.com/richardcochran/linuxptp/tree/v4.4), commit
  `0188667308e62b6ac61151193320ec052e2fd023`
- chrony: tag [4.8](https://gitlab.com/chrony/chrony/-/tree/4.8), commit
  `9e8541e3c4c89bfb7a60b404f646fab57c69ce59`
- musl:
  [musl-1.2.5.tar.gz](https://distfiles.alpinelinux.org/distfiles/v3.21/musl-1.2.5.tar.gz),
  SHA-256 `a9a118bbe84d8764da0ea0d28b3ab3fae8477fc7e4085d90102b8596fc7c75e4`
- Alpine's recipe and patches for that musl (package musl-dev 1.2.5-r12, the
  revision the build checks the linked musl-dev against):
  [aports main/musl](https://gitlab.alpinelinux.org/alpine/aports/-/tree/5245849e14d213abe18d589b4b80d65793327940/main/musl)
  at commit `5245849e14d213abe18d589b4b80d65793327940`

When one of these pins changes in the `Dockerfile`, this list changes with
it. The aports commit is the one that carries that package revision.
