# Plan: pre-built `keycloak-dataone` image

Status as of 2026-11-23. Work in progress on branch `feature-XX-pre-built-image`.

## Goal

Replace the init container and in-pod `kc.sh build` with a Keycloak image that already contains the
ORCID provider and the `dataone` theme and is pre-built with `kc.sh build`. Pods would then start
directly with `kc.sh start --optimized`, with no runtime build.

## What exists now

| File | State |
|---|---|
| [docker/Dockerfile.keycloak](docker/Dockerfile.keycloak) | Two-stage build on `quay.io/keycloak/keycloak:26.5.5`. Copies `providers/*` and `themes/`, then runs `kc.sh build --vault=file`. |
| [docker/README.md](docker/README.md) | Build and usage instructions for both `keycloak-init` and `keycloak-dataone`. |
| [.dockerignore](.dockerignore) | Excludes git, Helm, admin, values and manifest files, `*.md` and `templates/`. |
| `values-prebuilt.yaml` | Override file that switches to the pre-built image. **Ignored by `.gitignore` (line 176)**, so it isn't in the repo. |
| README.md (uncommitted) | Replaces the "Building the `keycloak-init` image" section with "Deployment Options" (pre-built image as Option 1, "Recommended"; init container as Option 2, "Legacy") and "Building Custom Images". |
| `README.md.patch` | Identical to the uncommitted README.md diff. Redundant. |
| `README.md.new` | Appears to be the April README (`dbe3054`) with the same edit applied. Older than the working copy. Redundant. |

## How well the README changes match the code

| README claim | What's actually there |
|---|---|
| Option 1, `ghcr.io/dataoneorg/keycloak-dataone`, is "Recommended" | **Not published.** ghcr.io refuses to list that repository (it doesn't exist or is private). `keycloak-init` is published at 0.1.0 and 0.2.0. Dev and prod both run stock `quay.io/keycloak/keycloak:26.5.5` with the init container. |
| Install with `-f values-prebuilt.yaml` | The file is gitignored, so nobody else has it. |
| "30-60 seconds faster startup" | Not measured. |
| `Dockerfile.keycloak` produces a pre-optimised image | The build is run without any of the build-time options the subchart sets at runtime. See TODO 1. |
| Build steps in `docker/README.md` | Mostly accurate, but they assume a `providers/` directory that doesn't exist and isn't gitignored. The "CI/CD Integration" section refers to `.github/workflows/`, which doesn't exist. |
| Option 2 (init container) is the default "legacy" path | Accurate. It's what both clusters run. |
| The `keycloak-init` build instructions were replaced | Its build is now only described in `docker/README.md`. That still matches the root [Dockerfile](Dockerfile): Alpine, `keycloak-init` 0.2.0, ORCID 1.5.0. |

`values-prebuilt.yaml` has also drifted from [values.yaml](values.yaml) since April:

- It uses the old `--spi-theme-static-max-age` syntax. values.yaml now uses the Keycloak 26 form, `--spi-theme--…`.
- It repeats `--log-level=` several times, so only the last one takes effect. values.yaml uses `--log-level-<category>=…`.
- It hardcodes `--hostname=https://auth.test.dataone.org`.

## TODOs

### Needed before the image can be used

1. **Bake the subchart's build-time options into the image.** On dev, the StatefulSet sets these:

   ```
   KC_DB=postgres
   KC_CACHE=ispn
   KC_CACHE_STACK=jdbc-ping
   KC_HEALTH_ENABLED=true
   KC_METRICS_ENABLED=true
   KC_HTTP_RELATIVE_PATH=/
   ```

   The in-pod `kc.sh build` picks these up today; the Dockerfile build doesn't. With `--optimized`,
   Keycloak ignores build-time values that differ from the built ones and only logs a warning. The
   image would then start on the default `dev-file` H2 database instead of Postgres, with the wrong
   cache stack and no health or metrics endpoints. Set them as `ENV` or as `kc.sh build` flags in
   the builder stage, and keep them in step with the subchart's settings.

2. **Commit a usable pre-built configuration.** Either un-ignore `values-prebuilt.yaml` and remove the
   hostname from it, or (better) add a chart switch such as `keycloakx.prebuilt.enabled` that changes
   the image, init container, command and volumes in templates.

   The current layering also breaks. `values-dev-overrides.yaml` and `values-prod-overrides.yaml` set
   their own `command` and `args`, and Helm replaces lists entirely. With
   `-f values-prebuilt.yaml -f values-prod-overrides.yaml`, the runtime build comes back. Getting the
   hostname from an env variable (for example `KC_HOSTNAME`, from `global.realm.frontend`) would
   remove it from the args altogether.

3. **Update the args in `values-prebuilt.yaml` to the current values.yaml syntax:** the
   `--spi-theme--…` form and `--log-level-<category>=…`.

4. **Handle the provider JAR properly.** Download it in the Dockerfile, using `ARG ORCID_VERSION` and
   a checksum, the way the root Dockerfile does, rather than relying on a manual `wget` into
   `providers/`. If `providers/` stays, add it to `.gitignore`.

5. **Build and push `keycloak-dataone`** for both amd64 and arm64. Check its package visibility on
   ghcr.io: it must be public, or the clusters need an image pull secret.

### Validation

6. **Deploy to dev with the pre-built image** and check:
   - The startup logs have no "build time options differ" warnings, and Keycloak is on Postgres, not H2.
   - ORCID login, the `dataone` theme and the vault secrets all work.
   - JDBC_PING clustering shows 3 members in the `jgroups_ping` table.
   - The health and metrics endpoints respond.

7. **Measure the startup difference** before keeping the "30-60 s" claim. Compare the pod
   start-to-Ready time for both approaches.

8. **Consider turning theme caching back on** for the pre-built image. It's disabled now
   (`--spi-theme--cache-themes=false` and similar), which made sense for live theme editing in volumes
   but costs performance once the theme is baked in.

### Docs and housekeeping

9. **Rewrite the README section** to describe what's actually true:
   - Don't call Option 1 "Recommended" until it's tested.
   - Keep the `keycloak-init` build command, or point to it, because it's still the default path.
   - Explain how the image tag and the chart version relate.

10. **Fix `docker/README.md`.** Remove the `.github/workflows` reference, or add a workflow that builds
    both images on tag. Fix the "Directory Structure" `providers/` entry to match TODO 4.

11. **Keep the versions in one place.** Keycloak 26.5.5 is currently hardcoded twice in the
    Dockerfile, the default image tag comes from the subchart, and ORCID 1.5.0 appears in three places.
    Use build args, and add a note to bump them together.

12. **Delete `README.md.new` and `README.md.patch`.**

13. **Review `.dockerignore`.** It excludes all `*.md`; `!docker/README.md` is pointless because the
    image never uses it. Excluding `admin/` and `values-*.yaml` is fine. Check it doesn't exclude
    anything under `themes/` that the theme needs.

### Unrelated, but noticed

- `JAVA_OPTS_APPEND` still sets `-Djgroups.dns.query=…-headless`. That's for DNS_PING, but the cluster
  now discovers its members through the database table (JDBC_PING2), so the setting appears to do
  nothing.
- `KEYCLOAK_ADMIN` has been deprecated since Keycloak 26 in favour of `KC_BOOTSTRAP_ADMIN_USERNAME`.
