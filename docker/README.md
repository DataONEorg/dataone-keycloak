# DataONE Keycloak Docker Images

This directory contains Dockerfiles for building custom Keycloak images used in the DataONE deployment.

## Images

### 1. keycloak-init (Dockerfile)

A lightweight Alpine-based image containing only the providers and themes needed for DataONE Keycloak. This image is used as an init container in the legacy deployment approach.

**Contents:**
- ORCID provider plugin (downloaded from GitHub releases)
- DataONE custom themes (copied from `../themes/`)

**Usage:** Init container that copies files to shared volumes

**Build:**
```bash
cd /path/to/dataone-keycloak
docker build -f Dockerfile -t ghcr.io/dataoneorg/keycloak-init:0.2.0 .
```

### 2. keycloak-dataone (Dockerfile.keycloak)

A pre-built, optimized Keycloak image with DataONE providers and themes baked in. This eliminates the need for init containers and runtime build steps, resulting in much faster pod startup times.

**Contents:**
- Base Keycloak 26.5.5 image from quay.io
- ORCID provider plugin (pre-downloaded)
- DataONE custom themes
- Pre-compiled and optimized Keycloak build

**Benefits:**
- 30-60 second faster pod startup (no runtime build)
- Consistent deployment (all pods use identical pre-built image)
- Reduced resource usage (no CPU/memory for build at runtime)
- Simpler pod configuration (no init containers needed)

**Build:**
```bash
cd /path/to/dataone-keycloak

# First, ensure providers directory exists and download ORCID provider
mkdir -p providers
wget -O providers/keycloak-orcid-1.5.0.jar \
  https://github.com/eosc-kc/keycloak-orcid/releases/download/1.5.0/keycloak-orcid.jar

# Build the image
docker build -f docker/Dockerfile.keycloak \
  -t ghcr.io/dataoneorg/keycloak-dataone:26.5.5-dataone-1.0.0 .

# Multi-platform build (for arm64 and amd64)
docker buildx create --use --platform=linux/arm64,linux/amd64 --name multi-platform-builder
docker buildx build --platform linux/arm64/v8,linux/amd64 \
  -f docker/Dockerfile.keycloak \
  -t ghcr.io/dataoneorg/keycloak-dataone:26.5.5-dataone-1.0.0 \
  --push .
```

## Directory Structure

The build process expects the following structure:

```
dataone-keycloak/
├── docker/
│   ├── Dockerfile.keycloak    # Pre-built Keycloak image
│   └── README.md              # This file
├── Dockerfile                 # Init container image (legacy)
├── providers/                 # Created during build
│   └── keycloak-orcid-1.5.0.jar
└── themes/
    └── dataone/              # DataONE custom theme
```

## Deployment

### Using the Pre-built Image

To use the pre-built `keycloak-dataone` image, apply the `values-prebuilt.yaml` overrides:

```bash
helm upgrade --install keycloakx -n keycloak \
  -f values.yaml -f values-prebuilt.yaml \
  oci://ghcr.io/dataone/charts/dataone-keycloak --version [version]
```

### Using the Init Container (Legacy)

The default `values.yaml` uses the init container approach with the `keycloak-init` image.

## Versioning

Image tags follow the pattern: `{keycloak-version}-dataone-{dataone-version}`

Example: `26.5.5-dataone-1.0.0`
- `26.5.5` - Keycloak version from quay.io/keycloak/keycloak
- `dataone-1.0.0` - DataONE customization version

## Updating

When updating providers or themes:

1. Update the provider JAR or theme files
2. Increment the DataONE version in the tag
3. Rebuild and push the image
4. Update `values-prebuilt.yaml` with the new tag
5. Deploy the updated chart

## CI/CD Integration

The image build can be automated in GitHub Actions. See `.github/workflows/` for examples.
