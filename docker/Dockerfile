# syntax=docker/dockerfile:1.7
#
# ghcr.io/dataoneorg/dataone-keycloak: Keycloak with the DataONE providers and themes, pre-built
# with `kc.sh build` so pods can run `kc.sh start --optimized` without a build step at startup.
#
# Build from the repository root (the build context must contain themes/):
#   docker buildx build -f docker/Dockerfile -t dataone-keycloak:test --load .
# For a release, use docker/build-image.sh, which builds both platforms, checks them and prints the
# tag and digest for values.yaml.
#
# The ARGs below hold the default version of everything in the image; override any of them with
# --build-arg. The image is tagged with the repository's release version (the chart version, e.g.
# 1.4.0); the Keycloak version is in the org.opencontainers.image.base.name label. The chart's
# keycloakx.image in values.yaml selects which published image (tag and digest) to deploy.

# Official Keycloak image, pinned by tag and digest
ARG KC_BASE=quay.io/keycloak/keycloak:26.8.2-3@sha256:7e66a96e4739239070aeaf72e4c5decf0f7f682cfc725b9f7ea2b336eaba38b3
# EOSC keycloak-orcid identity provider: https://github.com/eosc-kc/keycloak-orcid/releases
# (sha256 of the release asset keycloak-orcid.jar)
ARG ORCID_VERSION=1.5.0
ARG ORCID_SHA256=d70830f63796769bb181d30cf3bfe9ffe3594dab6295cd8455f88b5048cdb640

FROM ${KC_BASE} AS builder

ARG ORCID_VERSION
ARG ORCID_SHA256

# Build-time options. They are fixed into the image by `kc.sh build`, and they must match what the
# chart sets at runtime (the keycloakx subchart sets the first four, values.yaml sets KC_VAULT).
# If they differ, Keycloak logs a warning and the pod ignores --optimized. All other options are
# run-time options, set by the chart.
ENV KC_DB=postgres \
    KC_HEALTH_ENABLED=true \
    KC_METRICS_ENABLED=true \
    KC_HTTP_RELATIVE_PATH=/ \
    KC_VAULT=file

ADD --checksum=sha256:${ORCID_SHA256} --chown=keycloak:root --chmod=0644 \
    https://github.com/eosc-kc/keycloak-orcid/releases/download/${ORCID_VERSION}/keycloak-orcid.jar \
    /opt/keycloak/providers/keycloak-orcid-${ORCID_VERSION}.jar

COPY --chown=keycloak:root themes/dataone /opt/keycloak/themes/dataone

RUN /opt/keycloak/bin/kc.sh build


FROM ${KC_BASE}

ARG KC_BASE
ARG ORCID_VERSION
ARG IMAGE_VERSION=dev
ARG REVISION=unknown
ARG CREATED

# Same build-time options as the builder stage, so that a `kc.sh build` in the pod
# (global.runtimeBuild.enabled) produces the same result.
ENV KC_DB=postgres \
    KC_HEALTH_ENABLED=true \
    KC_METRICS_ENABLED=true \
    KC_HTTP_RELATIVE_PATH=/ \
    KC_VAULT=file

COPY --from=builder /opt/keycloak/ /opt/keycloak/

LABEL org.opencontainers.image.title="dataone-keycloak" \
      org.opencontainers.image.description="Keycloak with the DataONE ORCID provider and dataone theme, pre-built" \
      org.opencontainers.image.source="https://github.com/DataONEorg/dataone-keycloak" \
      org.opencontainers.image.url="https://github.com/DataONEorg/dataone-keycloak" \
      org.opencontainers.image.documentation="https://github.com/DataONEorg/dataone-keycloak#readme" \
      org.opencontainers.image.created="${CREATED}" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.version="${IMAGE_VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.base.name="${KC_BASE}" \
      org.dataone.keycloak-orcid.version="${ORCID_VERSION}"
