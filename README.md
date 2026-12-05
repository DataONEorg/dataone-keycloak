# DataONE Keycloak Deployment

- **Authors**: Jones, Matthew B. (https://orcid.org/0000-0003-0077-4738);
- **License**: [Apache 2](http://opensource.org/licenses/Apache-2.0)
- [Package source code on GitHub](https://github.com/DataONEorg/dataone-keycloak)
- [**Submit Bugs and feature requests**](https://github.com/DataONEorg/dataone-keycloak/issues)
- Contact us: support@dataone.org
- [DataONE discussions](https://github.com/DataONEorg/dataone/discussions)


[Keycloak](https://www.keycloak.org/) provides OAuth2 and OIDC authentication services for applications. This chart is configured to provide
an OIDC endpoint for DataONE, enabling client applications to log in and use authenticated credentials for accessing
DataONE services and member repositories.

DataONE in general is an open source, community project.  We [welcome contributions](./CONTRIBUTING.md) in many forms, including code, graphics, documentation, bug reports, testing, etc.  Use the [DataONE discussions](https://github.com/DataONEorg/dataone/discussions) to discuss these contributions with us.

This helm chart deploys the CNCF [Keycloak](https://www.keycloak.org/) platform as a component within the [DataONE](https://dataone.org) authentication infrastructure.  This chart depends on the [Codecentric `keycloakx` helm chart](https://github.com/codecentric/helm-charts/releases/tag/keycloakx-7.1.9), which in turn uses the stock Keycloak image and deploys it as configured. It does not install its own database, so one must provide a database instance and configure the chart to point at it.

## Install pre-requisite secrets

Kubernetes `secrets` are needed to configure the underlying postgres database (provided by CloudNative Postgres, CNPG, described below), as well as secrets for keycloak and the keycloak vault. Customize secrets files and create the secrets before proceeding with the subsequent install steps. Example secrets files are provided in the `admin` directory.

```zsh
# CNPG secret configuring database user and password (see below)
❯ kubectl apply -n keycloak -f admin/keycloakx-cnpg-secret-prod.yaml
secret/keycloak-pg created

# Keycloak `kcadmin` user password to bootstrap cluster administration
❯ kubectl apply -n keycloak -f admin/keycloak-secret-prod.yaml
secret/keycloak created

# Keycloak vault passwords used in Realm configuration (see below)
❯ kubectl apply -n keycloak -f admin/kc-vault-secret-prod.yaml
secret/kc-vault created
```

## Keycloak Vault for Realm secrets

When keycloak is authenticating with LDAP for user federation and with providers like ORCID as IdPs, it needs authentication credentials. Keycloak provides a vault feature that supports looking up these credentials from SPI-compliant vault providers, including from plain text files that are mounted in the container. This is useful in kubernetes where the credentials can be added to secrets and then mounted in the container at a known filepath. We configure keystore to use vault credentials mounted from a secret named `kc-vault` for both:

- DataONE LDAP user-federation (use ${vault.ldap} as the config key)
- DataONE ORCID provider (use ${vault.orcid-secret} as the config key)

Within the Keycloak vault, requests for these vault secrets get mapped to requests for mounted files with the naming pattern `realm_key`, where `realm` is the Keycloak realm for the provider (typically `dataone` for us), and `key` is the name of the provider key we used to create the secret. To deploy in our typical configuration for DataONE, you should create a secret with two keys, one named `dataone_ldap` and one named `dataone_orcid-secret`. Each secret should contain the password value for that provider.  When configuring the `dataone` realm, we then use `${vault.ldap}` to represent the LDAP password, and `${vault.orcid-secret}` to represent the ORCID provider password. These secrets are included in the `kc-vault` secret created in the previous section, and should be set appropriately for your installation.

## Install the dataone-keycloak helm chart

The chart's `values.yaml` holds the defaults shared by every cluster. Settings that differ between clusters go in a per-cluster override file, such as `values-dev-overrides.yaml` or `values-prod-overrides.yaml` (both ignored by git). Copy [admin/values-overrides-example.yaml](admin/values-overrides-example.yaml) to start one. At a minimum it must set `global.realm.frontend` (the public URL, which also sets the ingress host), the ORCID client, and the database storage class. Keycloak is configured with environment variables in `keycloakx.extraEnv`, so the override file does not need `command`, `args` or `ingress` settings.

Make sure you're in the correct k8s context, then:

```txt
❯ helm upgrade --install keycloakx -n keycloak -f values-prod-overrides.yaml \
       oci://ghcr.io/dataone/charts/dataone-keycloak --version [version]
Release "keycloakx" has been upgraded. Happy Helming!
NAME: keycloakx
LAST DEPLOYED: Mon Sep 15 14:39:24 2025
NAMESPACE: keycloak
STATUS: deployed
REVISION: 11
TEST SUITE: None
NOTES:
1. Get the application URL by running these commands:
```

## Adding ORCID provider

DataONE uses [orcid.org](https://orcid.org) as an identity provider for common subject identifiers for people across the repository network for both authentication and access control purposes. This chart installs the [EOSC keycloak-orcid](https://github.com/eosc-kc/keycloak-orcid) provider plugin to enable login via ORCID identitities. 

## Deployment Options

The chart deploys Keycloak using an init container and a runtime build. A pre-built image is in development (see [issue #32](https://github.com/DataONEorg/dataone-keycloak/issues/32)).

### Init container with runtime build (current default)

The default `values.yaml` works as follows:

1. The `ghcr.io/dataoneorg/keycloak-init` init container copies the ORCID provider and the `dataone` theme into shared volumes.
2. The Keycloak container runs `kc.sh build` at startup to apply the build-time options.
3. Keycloak starts with `kc.sh start --optimized`.

### Pre-built Keycloak image (in development)

A `ghcr.io/dataoneorg/keycloak-dataone` image is being developed. It has the providers and theme baked in and is built ahead of time, so pods skip the runtime build. It is **not yet published or supported**. `docker/Dockerfile.keycloak` and `values-prebuilt.yaml` are work in progress and shouldn't be used for deployments yet.

## Building the `keycloak-init` image

This deployment depends on the `ghcr.io/dataoneorg/keycloak-init` image, which is used in an init container to provision providers and themes before the main Keycloak container starts.
- The image is based on Alpine.
- It contains the [EOSC keycloak-orcid](https://github.com/eosc-kc/keycloak-orcid) provider, which provides ORCID logins, and our customized `dataone` theme.
- It must be rebuilt and pushed to ghcr.io whenever the ORCID provider or the `dataone` theme changes. Then update the image tag in `values.yaml`.

`docker buildx` can build for several platforms at once: first create a builder for the platforms you want, then use it to build and publish the image. The example below builds for arm64 and amd64 and pushes the result to GHCR. You need to log in first with a GitHub PAT.

```sh
echo $GITHUB_PAT | docker login ghcr.io -u mbjones --password-stdin

docker buildx create --use --platform=linux/arm64,linux/amd64 --name multi-platform-builder
docker buildx inspect --bootstrap

docker buildx build --platform linux/arm64/v8,linux/amd64 --push -t ghcr.io/dataoneorg/keycloak-init:0.2.0 .
```

## Setting up CloudNativePG postgres database

The helm chart creates a CloudNativePG postgres cluster (`keycloakx-cnpg`) with one read-write node and two read-only replicas. The defaults generally work fine, as long as the `keycloak-pg` secret is created as described above. The key value is `keycloakx.database.image.name`, the full CNPG postgres image reference, which defaults to `ghcr.io/cloudnative-pg/postgresql:17.12-standard-trixie`. Prefer a dated tag or `@sha256:` digest. Image catalogs (`image.catalog`) are not supported.

**Minor upgrades** (e.g., 17.5 → 17.12): change `image.name` and run `helm upgrade`. CNPG updates the replicas first, then switches the primary over to an updated replica (`primaryUpdateMethod: switchover`). Expect a few seconds of DB unavailability and a few Keycloak connection errors. When the image changes, the chart also runs a one-shot `keycloakx-cnpg-collation-<hash>` Job. If the OS collation library changed, it reindexes the Keycloak database and refreshes its collation version. Check it with `kubectl logs job/keycloakx-cnpg-collation-<hash> -n keycloak`. Retry with `collationRefresh.force=true`.

**Before upgrading prod:** take an on-demand backup (`admin/backup-ondemand.yaml`).

**After an OS-changing image** (e.g., the legacy bare `17.x` tags are Debian bullseye; `-trixie` is a newer Debian release): once the Job finishes, refresh the system databases, which the Job can't do without superuser credentials:

```bash
kubectl cnpg psql keycloakx-cnpg -n keycloak -- \
  -c 'ALTER DATABASE postgres REFRESH COLLATION VERSION' \
  -c 'ALTER DATABASE template1 REFRESH COLLATION VERSION'
```

**Major upgrades** (e.g., 17 → 18) can't be done in place by this chart. Don't change the major version.

After a few minutes from chart creation, CNPG will spin up the postgres replicas, and you can view the status of the cluster using the `kubectl cnpg` plugin:

```bash
❯ kubectl cnpg status keycloakx-cnpg -n keycloak
Cluster Summary
Name                 keycloak/keycloakx-cnpg
System ID:           7538165093337247771
PostgreSQL Image:    ghcr.io/cloudnative-pg/postgresql:17.12-standard-trixie
Primary instance:    keycloakx-cnpg-1
Primary start time:  2025-08-13 20:10:44 +0000 UTC (uptime 1m28s)
Status:              Cluster in healthy state
Instances:           3
Ready instances:     3
Size:                126M
Current Write LSN:   0/6000060 (Timeline: 1 - WAL File: 000000010000000000000006)

Continuous Backup status
Not configured

Streaming Replication status
Replication Slots Enabled
Name             Sent LSN   Write LSN  Flush LSN  Replay LSN  Write Lag  Flush Lag  Replay Lag  State      Sync State  Sync Priority  Replication Slot
----             --------   ---------  ---------  ----------  ---------  ---------  ----------  -----      ----------  -------------  ----------------
keycloakx-cnpg-2  0/6000060  0/6000060  0/6000060  0/6000060   00:00:00   00:00:00   00:00:00    streaming  async       0              active
keycloakx-cnpg-3  0/6000060  0/6000060  0/6000060  0/6000060   00:00:00   00:00:00   00:00:00    streaming  async       0              active

Instances status
Name             Current LSN  Replication role  Status  QoS         Manager Version  Node
----             -----------  ----------------  ------  ---         ---------------  ----
keycloakx-cnpg-1  0/6000060    Primary           OK      BestEffort  1.27.0           k8s-dev-node-3
keycloakx-cnpg-2  0/6000060    Standby (async)   OK      BestEffort  1.27.0           k8s-dev-node-1
keycloakx-cnpg-3  0/6000060    Standby (async)   OK      BestEffort  1.27.0           k8s-dev-node-2
```

Now there are three keycloak Postgres replicas up and running. The primary `keycloakx-cnpg-rw` should be used for read-write operations, and the other replicas (`keycloakx-cnpg-ro`, `keycloakx-cnpg-r`) can be used for read queries and will help scale the application. Under heavy loads, in theory we can create more replicas with `kubectl scale` to serve higher read-only query loads, but keycloak generally requires a write connection. Therefore, these replica nodes really represent hot-backups that could be promoted to the primary read-write node if needed to keep the cluster operational.

```bash
❯ kubectl -n keycloak get services
NAME                       TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)                    AGE
keycloakx-cnpg-r            ClusterIP   10.111.28.124    <none>        5432/TCP                   3m43s
keycloakx-cnpg-ro           ClusterIP   10.110.90.138    <none>        5432/TCP                   3m43s
keycloakx-cnpg-rw           ClusterIP   10.109.57.188    <none>        5432/TCP                   3m43s
keycloakx-headless         ClusterIP   None             <none>        80/TCP                     4d23h
keycloakx-http             ClusterIP   10.101.226.135   <none>        9000/TCP,80/TCP,8443/TCP   4d23h
```

## Database backups

The chart comes with preconfigured templates supporting the use of volume snapshots to perform CloudNativePG hot backups. To configure this, you must set `backup.enabled: true` and be sure to set the `backup.volumeSnapshot.className` and `backup.schedule` to reasonable values for your cluster. Once this has been created, a `ScheduledBackup` will be created, generating one or more CNPG `Backup` objects with their associated snapshot at the designated time.

By default, the backups will be retained for the number of days defined in values.yaml as: `backup.retentionPolicy.days`, after which the backups and their underlying volumeSnapshots will be deleted. (This automatic cleanup is recommended, but can be be controlled via the `backup.volumeSnapshot.snapshotOwnerReference` parameter - see decumentation in values.yaml).

## Parameters

### Global Properties Shared Across Sub-Charts Within This Deployment

| Name                          | Description                                                                                                                                                      | Value                            |
| ----------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------- |
| `global.defaultStorageClass`  | Default StorageClass for the database volumes, used when `keycloakx.database.storageClass` is empty. Leave both empty to use the cluster's default StorageClass. | `""`                             |
| `global.orcid.clientId`       | ORCID client identifier from orcid.org. Required when `global.realm.import` is true.                                                                             | `""`                             |
| `global.orcid.baseUrl`        | Endpoint URL for base ORCID auth services (sandbox: `https://sandbox.orcid.org/oauth`)                                                                           | `https://orcid.org/oauth`        |
| `global.orcid.userInfoUrl`    | Endpoint URL for accessing user info from ORCID (sandbox: `https://api.sandbox.orcid.org/v3.0`)                                                                  | `https://api.orcid.org/v3.0`     |
| `global.client.rootUrl`       | Root URL for the default OIDC client (`d1-confidential`). Required when `global.realm.import` is true.                                                           | `""`                             |
| `global.client.clientSecret`  | Client secret for the default OIDC client (`d1-confidential`). Required when `global.realm.import` is true.                                                      | `""`                             |
| `global.realm.frontend`       | Required. Public URL of Keycloak, e.g. `https://auth.example.org`. Sets the Keycloak hostname, the ingress host and the realm frontend URL.                      | `""`                             |
| `global.realm.import`         | Import the `dataone` realm from `realms/dataone-realm.json` at startup                                                                                           | `false`                          |
| `global.runtimeBuild.enabled` | Run `kc.sh build` in each pod at startup, with providers and themes copied in by an init container                                                               | `true`                           |
| `global.logLevel`             | Keycloak log level (`KC_LOG_LEVEL`): a root level, optionally followed by comma-separated `category:level` entries                                               | `info,org.keycloak.events:debug` |

### Keycloak Configuration

| Name                                                          | Description                                                                                                                                                                                                                                                                                                              | Value                                                                                                      |
| ------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------- |
| `keycloakx.replicas`                                          | The number of keycloak replicas to create (has no effect if autoscaling enabled)                                                                                                                                                                                                                                         | `3`                                                                                                        |
| `keycloakx.image.repository`                                  | The Keycloak image repository                                                                                                                                                                                                                                                                                            | `quay.io/keycloak/keycloak`                                                                                |
| `keycloakx.image.tag`                                         | The Keycloak image tag                                                                                                                                                                                                                                                                                                   | `26.8.2-3`                                                                                                 |
| `keycloakx.image.digest`                                      | Optional image digest (e.g. `sha256:...`); when set it is used instead of the tag                                                                                                                                                                                                                                        | `sha256:7e66a96e4739239070aeaf72e4c5decf0f7f682cfc725b9f7ea2b336eaba38b3`                                  |
| `keycloakx.image.pullPolicy`                                  | The Keycloak image pull policy                                                                                                                                                                                                                                                                                           | `IfNotPresent`                                                                                             |
| `keycloakx.serviceAccount.create`                             | Specifies whether a ServiceAccount should be created                                                                                                                                                                                                                                                                     | `false`                                                                                                    |
| `keycloakx.extraInitContainers`                               | Init containers; used only when `global.runtimeBuild.enabled` is true                                                                                                                                                                                                                                                    | `see values.yaml`                                                                                          |
| `keycloakx.command`                                           | Overrides the default entrypoint of the Keycloak container                                                                                                                                                                                                                                                               | `see values.yaml`                                                                                          |
| `keycloakx.args`                                              | Arguments for `command`                                                                                                                                                                                                                                                                                                  | `see values.yaml`                                                                                          |
| `keycloakx.extraEnv`                                          | Environment variables that configure Keycloak                                                                                                                                                                                                                                                                            | `see values.yaml`                                                                                          |
| `keycloakx.extraVolumes`                                      | Additional volumes: the Keycloak vault, plus the volumes for runtime-build mode and realm import                                                                                                                                                                                                                         | `see values.yaml`                                                                                          |
| `keycloakx.extraVolumeMounts`                                 | Mounts for `extraVolumes`                                                                                                                                                                                                                                                                                                | `see values.yaml`                                                                                          |
| `keycloakx.ingress.enabled`                                   | If `true`, an Ingress is created                                                                                                                                                                                                                                                                                         | `true`                                                                                                     |
| `keycloakx.ingress.ingressClassName`                          | The name of the Ingress Class associated with this ingress                                                                                                                                                                                                                                                               | `traefik`                                                                                                  |
| `keycloakx.ingress.servicePort`                               | The Service port targeted by the Ingress                                                                                                                                                                                                                                                                                 | `http`                                                                                                     |
| `keycloakx.ingress.annotations`                               | optional ingress annotations                                                                                                                                                                                                                                                                                             | `see values.yaml`                                                                                          |
| `keycloakx.ingress.rules[0].host`                             | Ingress hostname for the keycloak service, taken from `global.realm.frontend`                                                                                                                                                                                                                                            | `{{ (urlParse (required "global.realm.frontend is required" .Values.global.realm.frontend)).host }}`       |
| `keycloakx.ingress.rules[0].paths[0].path`                    | Ingress path for the keycloak service                                                                                                                                                                                                                                                                                    | `{{ trimSuffix "/" (tpl .Values.http.relativePath $) }}/`                                                  |
| `keycloakx.ingress.rules[0].paths[0].pathType`                | Ingress pathType for the keycloak service                                                                                                                                                                                                                                                                                | `Prefix`                                                                                                   |
| `keycloakx.ingress.tls[0].hosts`                              | TLS hostname for the keycloak service                                                                                                                                                                                                                                                                                    | `["{{ (urlParse (required \"global.realm.frontend is required\" .Values.global.realm.frontend)).host }}"]` |
| `keycloakx.ingress.tls[0].secretName`                         | TLS secret name for the keycloak service                                                                                                                                                                                                                                                                                 | `ingress-tls-cert`                                                                                         |
| `keycloakx.database.database`                                 | The name of the database used by the keycloak service.                                                                                                                                                                                                                                                                   | `keycloak`                                                                                                 |
| `keycloakx.database.image.name`                               | Required. Full PostgreSQL image reference, e.g. ghcr.io/cloudnative-pg/postgresql:17.12-standard-trixie (a dated tag or @sha256: digest is recommended). Changing it and running helm upgrade performs a rolling minor upgrade. Image catalogs are not supported.                                                        | `ghcr.io/cloudnative-pg/postgresql:17.12-202611230809-standard-trixie`                                     |
| `keycloakx.database.primaryUpdateStrategy`                    | `unsupervised` (the default): the operator updates the primary automatically after the replicas. `supervised`: the operator updates the replicas, then waits for an admin to finish the primary with `kubectl cnpg promote` or `kubectl cnpg restart`.                                                                   | `unsupervised`                                                                                             |
| `keycloakx.database.primaryUpdateMethod`                      | `switchover`: promote an already-updated replica and restart the old primary as a replica, so the database is unavailable for only a few seconds. `restart` (CNPG default): restart the primary in place, so there is no primary until it comes back.                                                                    | `switchover`                                                                                               |
| `keycloakx.database.smartShutdownTimeout`                     | Seconds Postgres waits in "smart" shutdown (no new connections, existing ones may finish) before CNPG switches to a "fast" shutdown. Keycloak's connection pool never closes its connections on its own, so a smart shutdown always waits the full timeout. 30s is plenty for in-flight transactions. CNPG default: 180. | `30`                                                                                                       |
| `keycloakx.database.collationRefresh.enabled`                 | Create the collation refresh Job when the PostgreSQL image changes                                                                                                                                                                                                                                                       | `true`                                                                                                     |
| `keycloakx.database.collationRefresh.force`                   | Create the Job even if the image is unchanged, e.g. to retry a failed run                                                                                                                                                                                                                                                | `false`                                                                                                    |
| `keycloakx.database.collationRefresh.timeoutSeconds`          | Maximum time the Job may run, including waiting for the rollout                                                                                                                                                                                                                                                          | `3600`                                                                                                     |
| `keycloakx.database.collationRefresh.ttlSecondsAfterFinished` | How long the finished Job and its logs are kept                                                                                                                                                                                                                                                                          | `604800`                                                                                                   |
| `keycloakx.database.replicas`                                 | The number of database replicas used by the keycloak service.                                                                                                                                                                                                                                                            | `3`                                                                                                        |
| `keycloakx.database.storageClass`                             | StorageClass for the CloudNativePG volumes. Empty means `global.defaultStorageClass`.                                                                                                                                                                                                                                    | `""`                                                                                                       |
| `keycloakx.database.size`                                     | The size to be used by CloudNativePG to create storage volumes.                                                                                                                                                                                                                                                          | `100Gi`                                                                                                    |
| `keycloakx.database.username`                                 | Name of the application database owner and user for keycloak                                                                                                                                                                                                                                                             | `keycloak`                                                                                                 |
| `keycloakx.database.existingSecret`                           | Secret to be used for postgres password                                                                                                                                                                                                                                                                                  | `keycloak-pg`                                                                                              |
| `keycloakx.database.existingSecretKey`                        | name of the key in the existingSecret containing the password field                                                                                                                                                                                                                                                      | `password`                                                                                                 |
| `keycloakx.database.vendor`                                   | name of the database vendor, only `postgres` supported in Keycloak now                                                                                                                                                                                                                                                   | `postgres`                                                                                                 |
| `keycloakx.database.hostname`                                 | the hostname of the database service.                                                                                                                                                                                                                                                                                    | `keycloakx-cnpg-rw`                                                                                        |
| `keycloakx.database.port`                                     | the port used for connecting to the database                                                                                                                                                                                                                                                                             | `5432`                                                                                                     |
| `keycloakx.proxy.enabled`                                     | true if keycloak is installed behind a proxy like a k8s Ingress                                                                                                                                                                                                                                                          | `true`                                                                                                     |
| `keycloakx.proxy.mode`                                        | set to `xforwarded` if `X-Forwarded` headers are set by the proxy                                                                                                                                                                                                                                                        | `xforwarded`                                                                                               |
| `keycloakx.proxy.http.enabled`                                | true if keycloak is proxy uses http                                                                                                                                                                                                                                                                                      | `true`                                                                                                     |
| `keycloakx.http.relativePath`                                 | The path at which the ingress will respond, typically `/auth`                                                                                                                                                                                                                                                            | `/`                                                                                                        |

### Database Backups

| Name                                           | Description                                                                | Value                        |
| ---------------------------------------------- | -------------------------------------------------------------------------- | ---------------------------- |
| `backup.enabled`                               | If backups are enabled, configure the method with the values in `backup.*` | `true`                       |
| `backup.volumeSnapshot.className`              | VolumeSnapshotClass to be used to make backups                             | `csi-cephfsplugin-snapclass` |
| `backup.volumeSnapshot.snapshotOwnerReference` | Set the owner of the VolumeSnapshots                                       | `backup`                     |
| `backup.schedule`                              | six-term cron schedule for creating snapshots                              | `0 0 3 * * *`                |
| `backup.retentionPolicy.days`                  | Maximum time to live (TTL) in days, for each backup                        | `60`                         |
| `backup.retentionPolicy.cleanupSchedule`       | How often to find and delete expired backups                               | `0 */12 * * *`               |

## License

```txt
Copyright [2025-2026] [Regents of the University of California]

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
```

## Acknowledgements

Work on this package was supported by:

- [DataONE](https://dataone.org)
- Arctic Data Center: NSF grant #2550586 to M.B. Jones, J. Regetz, and N. Greco, and grant #2042102 to M. B. Jones, A. Budden, M. Schildhauer, and J. Dozier

Additional support was provided for collaboration by the National Center for Ecological Analysis and Synthesis, a Center funded by the University of California, Santa Barbara, and the State of California.

[![DataONE_footer](https://user-images.githubusercontent.com/6643222/162324180-b5cf0f5f-ae7a-4ca6-87c3-9733a2590634.png)](https://dataone.org)

[![nceas_footer](https://www.nceas.ucsb.edu/sites/default/files/2020-03/NCEAS-full%20logo-4C.png)](https://www.nceas.ucsb.edu)
