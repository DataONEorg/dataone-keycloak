#!/usr/bin/env bash
#
# Build the ghcr.io/dataoneorg/dataone-keycloak image for linux/amd64 and linux/arm64, check it, and
# print the tag and digest to put in values.yaml (keycloakx.image). It pushes only with --push.
#
# Usage: docker/build-image.sh [--push] [--no-cache] <dataone-version>
#   <dataone-version>  the DataONE part of the tag, e.g. 1.0.0 or 1.0.0-rc2. The tag is
#                      <Keycloak tag>-dataone-<dataone-version>, e.g. 26.8.2-3-dataone-1.0.0.
#   --push             push the image after a successful build and check. Refuses if the tag already
#                      exists in the registry, because published tags must not change.
#   --no-cache         build from scratch.
#
# Versions: the Keycloak base image and the ORCID provider version and checksum are the ARG defaults
# in the Dockerfile; this script reads them from there. To build with different ones, change the
# Dockerfile, or set KC_BASE, ORCID_VERSION and ORCID_SHA256 in the environment (each one set is passed
# as a --build-arg).
#
# Needs Docker with the containerd image store (Docker Desktop's default), so that a multi-platform
# build can be loaded locally and checked before it is pushed. Push needs `docker login ghcr.io`.

set -euo pipefail

IMAGE=ghcr.io/dataoneorg/dataone-keycloak
DOCKERFILE=docker/Dockerfile.keycloak
PLATFORMS=(linux/amd64 linux/arm64)

usage() { sed -n '6,12p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

push=false
cache_flag=()
version=""
while [ $# -gt 0 ]; do
  case "$1" in
    --push) push=true ;;
    --no-cache) cache_flag=(--no-cache) ;;
    -h|--help) usage 0 ;;
    -*) echo "Unknown option: $1" >&2; usage 1 >&2 ;;
    *) [ -z "$version" ] || { echo "Only one <dataone-version> allowed" >&2; exit 1; }; version="$1" ;;
  esac
  shift
done
[ -n "$version" ] || { echo "Missing <dataone-version>" >&2; usage 1 >&2; }
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || {
  echo "<dataone-version> must look like 1.0.0 or 1.0.0-rc2, not '$version'" >&2; exit 1; }

# Run from the repository root: the build context is the root (see .dockerignore).
cd "$(dirname "$0")/.."
[ -f "$DOCKERFILE" ] || { echo "No $DOCKERFILE; run this from a checkout of the repo" >&2; exit 1; }

# The default value of ARG <name> in the Dockerfile.
arg_default() {
  sed -n "s/^ARG $1=\(.*\)$/\1/p" "$DOCKERFILE" | head -1
}

build_args=()
for name in KC_BASE ORCID_VERSION ORCID_SHA256; do
  if [ -n "${!name:-}" ]; then
    build_args+=(--build-arg "$name=${!name}")
  else
    printf -v "$name" '%s' "$(arg_default "$name")"
    [ -n "${!name}" ] || { echo "Can't read ARG $name from $DOCKERFILE" >&2; exit 1; }
  fi
done

# The Keycloak tag: KC_BASE is <repo>:<tag>[@<digest>].
kc_ref="${KC_BASE%%@*}"
kc_tag="${kc_ref##*:}"
[ "$kc_tag" != "$kc_ref" ] || { echo "KC_BASE has no tag: $KC_BASE" >&2; exit 1; }
tag="${kc_tag}-dataone-${version}"
ref="$IMAGE:$tag"

echo "Image:    $ref"
echo "Base:     $KC_BASE"
echo "ORCID:    $ORCID_VERSION"
echo "Push:     $push"
if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
  echo "Note:     the working tree has uncommitted changes; the image is built from them."
fi
echo

if $push && docker buildx imagetools inspect "$ref" >/dev/null 2>&1; then
  echo "$ref already exists in the registry; published tags must not change. Use a new version." >&2
  exit 1
fi

platform_list=$(IFS=,; echo "${PLATFORMS[*]}")
docker buildx build --builder default --platform "$platform_list" ${cache_flag[@]+"${cache_flag[@]}"} \
  -f "$DOCKERFILE" ${build_args[@]+"${build_args[@]}"} --build-arg "IMAGE_VERSION=$tag" \
  -t "$ref" --load .

echo
echo "Checking each platform..."
for platform in "${PLATFORMS[@]}"; do
  out=$(docker run --rm --platform "$platform" --entrypoint /bin/sh "$ref" -c '
    echo "arch=$(uname -m) uid=$(id -u)"
    ls /opt/keycloak/providers | grep -x "keycloak-orcid-.*\.jar" || echo "MISSING orcid jar"
    [ -f /opt/keycloak/themes/dataone/login/theme.properties ] || echo "MISSING dataone theme"
    /opt/keycloak/bin/kc.sh show-config 2>/dev/null | grep -E "kc\.optimized" || echo "MISSING optimized"
  ')
  echo "$platform: $(echo "$out" | tr '\n' ' ')"
  if echo "$out" | grep -q MISSING || ! echo "$out" | grep -q "uid=1000"; then
    echo "Check failed for $platform" >&2; exit 1
  fi
done

local_digest=$(docker image inspect --format '{{.Id}}' "$ref")

if $push; then
  echo
  # A first push of a new ghcr package can be refused once with "denied"; re-running it works.
  docker push "$ref"
  digest=$(docker buildx imagetools inspect "$ref" --format '{{.Manifest.Digest}}')
  if [ "$digest" != "$local_digest" ]; then
    echo "Warning: registry digest $digest differs from the local $local_digest" >&2
  fi
else
  digest=$local_digest
fi

echo
if $push; then
  echo "Pushed. For values.yaml (keycloakx.image):"
else
  echo "Built and checked; not pushed (use --push). For values.yaml (keycloakx.image), after pushing:"
fi
cat <<EOF
    repository: $IMAGE
    tag: "$tag"
    digest: "$digest"
EOF
