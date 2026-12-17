# linuxptp, built statically against musl and shipped on scratch.
ARG ALPINE_VERSION=3.21

# musl as Alpine builds it: the upstream tarball plus Alpine's recipe and
# patches, both verified against pinned checksums. The recipe is pinned by
# aports commit and its tarball by the checksum of its uncompressed content.
# The build stage fails when the musl-dev it links against is not the package
# this recipe builds.
FROM alpine:${ALPINE_VERSION} AS musl-src
ARG ALPINE_VERSION
ARG MUSL_VERSION=1.2.5
ARG MUSL_SHA256=a9a118bbe84d8764da0ea0d28b3ab3fae8477fc7e4085d90102b8596fc7c75e4
ARG APORTS_COMMIT=5245849e14d213abe18d589b4b80d65793327940
ARG APORTS_TAR_SHA256=188d89a295883927b324872aa7f2cd84bc25f068eced1e108c04578c728712fc

WORKDIR /musl
RUN wget -q "https://distfiles.alpinelinux.org/distfiles/v${ALPINE_VERSION}/musl-${MUSL_VERSION}.tar.gz" \
    && echo "${MUSL_SHA256}  musl-${MUSL_VERSION}.tar.gz" | sha256sum -c - \
    && wget -q -O aports.tar.gz "https://gitlab.alpinelinux.org/alpine/aports/-/archive/${APORTS_COMMIT}/aports-${APORTS_COMMIT}.tar.gz?path=main/musl" \
    && test "$(gunzip -c aports.tar.gz | sha256sum | cut -d' ' -f1)" = "${APORTS_TAR_SHA256}" \
    && mkdir aports \
    && tar -xzf aports.tar.gz -C aports --strip-components=1 \
    && test "$(sed -n 's/^pkgver=//p' aports/main/musl/APKBUILD)" = "${MUSL_VERSION}" \
    && pkgrel="$(sed -n 's/^pkgrel=//p' aports/main/musl/APKBUILD)" \
    && mkdir -p /out \
    && echo "musl-dev-${MUSL_VERSION}-r${pkgrel}" > /out/musl-dev-package \
    && tar -xzOf "musl-${MUSL_VERSION}.tar.gz" "musl-${MUSL_VERSION}/COPYRIGHT" \
         > /out/COPYRIGHT

FROM alpine:${ALPINE_VERSION} AS build

# Upstream linuxptp, pinned to a release tag and verified by the commit that
# tag points at. The tag is the source this image redistributes; see LICENSE.
ARG LINUXPTP_REPO=https://github.com/richardcochran/linuxptp.git
ARG LINUXPTP_REF=v4.4
ARG LINUXPTP_COMMIT=0188667308e62b6ac61151193320ec052e2fd023

RUN apk add --no-cache build-base git linux-headers bsd-compat-headers

COPY --from=musl-src /out/ /musl/
RUN test "$(apk list -I musl-dev | cut -d' ' -f1)" = "$(cat /musl/musl-dev-package)" \
    || { echo "ERROR: musl-dev is not $(cat /musl/musl-dev-package), the version the README names as source"; exit 1; }

WORKDIR /src
RUN git clone --depth 1 --branch "${LINUXPTP_REF}" "${LINUXPTP_REPO}" . \
    && test "$(git rev-parse HEAD^{commit})" = "${LINUXPTP_COMMIT}"

RUN make -j"$(nproc)" EXTRA_LDFLAGS=-static ptp4l phc2sys pmc

# Staged root. /var/run has to exist: ptp4l opens its management socket at
# /var/run/ptp4l and there is no shell in the final image to create it.
RUN mkdir -p /out/usr/sbin /out/var/run /out/usr/share/licenses/linuxptp \
         /out/usr/share/licenses/musl \
    && cp ptp4l phc2sys pmc /out/usr/sbin/ \
    && strip /out/usr/sbin/ptp4l /out/usr/sbin/phc2sys /out/usr/sbin/pmc \
    && cp COPYING /out/usr/share/licenses/linuxptp/COPYING \
    && cp /musl/COPYRIGHT /out/usr/share/licenses/musl/COPYRIGHT \
    && for b in ptp4l phc2sys pmc; do \
         ldd "/out/usr/sbin/$b" 2>&1 | grep -q "Not a valid dynamic program" \
           || { echo "ERROR: $b is not statically linked"; exit 1; }; \
       done

FROM scratch
LABEL org.opencontainers.image.title="linuxptp" \
      org.opencontainers.image.description="linuxptp built statically and shipped on scratch" \
      org.opencontainers.image.source="https://github.com/qvest-digital/dmf-talos-linuxptp" \
      org.opencontainers.image.licenses="GPL-2.0-or-later" \
      com.qvest-digital.corresponding-source="https://github.com/qvest-digital/dmf-talos-linuxptp#sources"
COPY --from=build /out/ /
ENTRYPOINT ["/usr/sbin/ptp4l"]
