# linuxptp and chrony, built statically against musl and shipped on scratch.
ARG ALPINE_VERSION=3.21

# musl's licence text, taken from the upstream tarball verified against a
# pinned checksum. MUSL_PKGREL is the Alpine package revision of that musl;
# the build stage fails when the musl-dev it links against is not
# musl-dev-${MUSL_VERSION}-r${MUSL_PKGREL}.
FROM alpine:${ALPINE_VERSION} AS musl-src
ARG ALPINE_VERSION
ARG MUSL_VERSION=1.2.5
ARG MUSL_PKGREL=12
ARG MUSL_SHA256=a9a118bbe84d8764da0ea0d28b3ab3fae8477fc7e4085d90102b8596fc7c75e4

WORKDIR /musl
RUN wget -q "https://distfiles.alpinelinux.org/distfiles/v${ALPINE_VERSION}/musl-${MUSL_VERSION}.tar.gz" \
    && echo "${MUSL_SHA256}  musl-${MUSL_VERSION}.tar.gz" | sha256sum -c - \
    && mkdir -p /out \
    && echo "musl-dev-${MUSL_VERSION}-r${MUSL_PKGREL}" > /out/musl-dev-package \
    && tar -xzOf "musl-${MUSL_VERSION}.tar.gz" "musl-${MUSL_VERSION}/COPYRIGHT" \
         > /out/COPYRIGHT

FROM alpine:${ALPINE_VERSION} AS build

# Upstream linuxptp, pinned to a release tag and verified by the commit that
# tag points at. The tag is the source this image redistributes; see LICENSE.
ARG LINUXPTP_REPO=https://github.com/richardcochran/linuxptp.git
ARG LINUXPTP_REF=v4.4
ARG LINUXPTP_COMMIT=0188667308e62b6ac61151193320ec052e2fd023

# Upstream chrony, pinned and verified the same way.
ARG CHRONY_REPO=https://gitlab.com/chrony/chrony.git
ARG CHRONY_REF=4.8
ARG CHRONY_COMMIT=9e8541e3c4c89bfb7a60b404f646fab57c69ce59

RUN apk add --no-cache build-base git linux-headers bsd-compat-headers

COPY --from=musl-src /out/ /musl/
RUN test "$(apk list -I musl-dev | cut -d' ' -f1)" = "$(cat /musl/musl-dev-package)" \
    || { echo "ERROR: musl-dev is not $(cat /musl/musl-dev-package), the version the README names as source"; exit 1; }

WORKDIR /src
RUN git clone --depth 1 --branch "${LINUXPTP_REF}" "${LINUXPTP_REPO}" . \
    && test "$(git rev-parse HEAD^{commit})" = "${LINUXPTP_COMMIT}"

RUN make -j"$(nproc)" EXTRA_LDFLAGS=-static ptp4l phc2sys pmc

# Plain NTP against a clock source: no NTS, no privilege drop, no libraries
# beyond musl.
WORKDIR /chrony
RUN git clone --depth 1 --branch "${CHRONY_REF}" "${CHRONY_REPO}" . \
    && test "$(git rev-parse HEAD^{commit})" = "${CHRONY_COMMIT}" \
    && echo "${CHRONY_REF}" > version.txt \
    && LDFLAGS=-static ./configure --prefix=/usr --disable-readline --disable-sechash \
         --disable-nts --without-libcap --without-seccomp \
    && make -j"$(nproc)" chronyd
WORKDIR /src

# Staged root. /var/run has to exist: ptp4l opens its management socket at
# /var/run/ptp4l and there is no shell in the final image to create it.
# /etc/passwd has to name root: chronyd looks its user up and exits without it.
RUN mkdir -p /out/etc /out/usr/sbin /out/var/run /out/usr/share/licenses/linuxptp \
         /out/usr/share/licenses/musl /out/usr/share/licenses/chrony \
    && cp ptp4l phc2sys pmc /chrony/chronyd /out/usr/sbin/ \
    && strip /out/usr/sbin/* \
    && echo 'root:x:0:0:root:/:/sbin/nologin' > /out/etc/passwd \
    && cp /chrony/COPYING /out/usr/share/licenses/chrony/COPYING \
    && cp COPYING /out/usr/share/licenses/linuxptp/COPYING \
    && cp /musl/COPYRIGHT /out/usr/share/licenses/musl/COPYRIGHT \
    && for b in ptp4l phc2sys pmc chronyd; do \
         ldd "/out/usr/sbin/$b" 2>&1 | grep -q "Not a valid dynamic program" \
           || { echo "ERROR: $b is not statically linked"; exit 1; }; \
       done

FROM scratch
LABEL org.opencontainers.image.title="linuxptp" \
      org.opencontainers.image.description="linuxptp and chrony built statically and shipped on scratch" \
      org.opencontainers.image.source="https://github.com/qvest-digital/dmf-talos-linuxptp" \
      org.opencontainers.image.licenses="GPL-2.0-or-later AND GPL-2.0-only" \
      com.qvest-digital.corresponding-source="https://github.com/qvest-digital/dmf-talos-linuxptp#sources"
COPY --from=build /out/ /
ENTRYPOINT ["/usr/sbin/ptp4l"]
