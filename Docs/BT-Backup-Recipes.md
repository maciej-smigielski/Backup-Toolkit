# BT-Backup Recipes

These recipes show how to configure the source and destination for common backup scenarios, with notes on their requirements and limitations. Start with the base `.BT-Backup` configuration below, then choose one source and one destination recipe. Adapt the settings to your environment before running the backup.

For the full setup, see the [Setup Guide](./Setup-Guide.md#step-5-create-a-backup). For all keys and their defaults, see [BT-Backup](./BT-Backup.md#configuration-file). Terms in **bold** are defined in the [Glossary](./Glossary.md).

---

## Overview

| Source | Description | Rclone remote type | Examples |
| --- | --- | --- | --- |
| [Local folder](#source-local-folder) | Folder on a local drive or network share | — | [1](../Examples/README.md#backup-example-1-back-up-local-files), [2](../Examples/README.md#backup-example-2-back-up-local-files-with-separate-storage) |
| [OneDrive](#source-onedrive) | Files in Microsoft OneDrive | `onedrive` | — |
| [iCloud Drive](#source-icloud-drive) | Files in Apple iCloud Drive | `iclouddrive` | — |
| [iCloud Photos](#source-icloud-photos) | Apple iCloud Photos library | `iclouddrive` | — |
| [HTTP server](#source-http-server) | Files published on a web server | `http` | [3](../Examples/README.md#backup-example-3-back-up-files-from-a-remote), [4](../Examples/README.md#backup-example-4-back-up-remote-files-with-separate-storage) |

| Destination | Description | Rclone remote type | Examples |
| --- | --- | --- | --- |
| [Colocated](#destination-colocated) | Data stored with the configuration and logs | — | [1](../Examples/README.md#backup-example-1-back-up-local-files), [3](../Examples/README.md#backup-example-3-back-up-files-from-a-remote) |
| [Split local](#destination-split-local) | Data in a separate local folder | — | [2](../Examples/README.md#backup-example-2-back-up-local-files-with-separate-storage), [4](../Examples/README.md#backup-example-4-back-up-remote-files-with-separate-storage) |
| [Split OneDrive](#destination-split-onedrive) | Data in Microsoft OneDrive | `onedrive` | — |

Examples link to the sample backups in the [Examples guide](../Examples/README.md).

---

## Using the recipes

Each recipe extends a configuration with the required `[bt-backup]` section. For `my-backup.BT-Backup` in `%USERPROFILE%\BTRepository\BackupData\my-backup\`, start with:

```toml
[bt-backup]
backup_name = "my-backup"
backup_data = '%USERPROFILE%\BTRepository\BackupData'
```

Add one source recipe and choose a destination recipe. Replace the example paths and remote names with your own. Add other sections as needed, such as `[rclone]`, `[mail]` and `[runtime]`; see [BT-Backup](./BT-Backup.md#configuration-file). For folder setup and rclone configuration, see the [Setup Guide](./Setup-Guide.md#step-5-create-a-backup).

> **Warning:** A normal run uses `rclone sync` and can replace or remove files in `current/`. Check the configuration with `-ValidateOnly`, then use `-DryRun` to check the destination layout and preview changes [before running the backup](./Setup-Guide.md#validate-preview-and-run).

---

## Source recipes

### Source: Local folder

Backs up a folder on a local or attached drive. No rclone remote is needed.

```toml
[source]
source_path = 'D:\Documents'
# source_filter = true    # requires a <backup_name>.BT-Filter file
source_renames = true
```

- Omit `source_system`; an empty value means a local path.
- To back up a whole drive, set `source_path = 'D:\'`.
- For a network share, use a UNC path (`'\\server\share\folder'`) instead of a mapped drive letter; mapped drives are usually not available to scheduled tasks.
- `source_renames = true` works with local and OneDrive destinations because a local source can compute any hash, including OneDrive's QuickXorHash. For other destinations, remove it or check the requirements in [Notes](#notes).

### Source: OneDrive

Backs up files from Microsoft OneDrive through an rclone `onedrive` remote.

```toml
[source]
source_system = "my-onedrive"
source_path = "Documents"
# source_filter = true    # requires a <backup_name>.BT-Filter file
source_renames = true
```

- Create `my-onedrive` with [BT-Rclone-Config](./BT-Rclone-Config.md) (**c** Config, storage type `onedrive`). [Protect the configuration](./Setup-Guide.md#step-3-protect-the-rclone-configuration) because it contains an access token.
- This reads `my-onedrive:Documents`. Use forward slashes for nested folders. Omit `source_path` to back up the whole OneDrive to a different drive or account.
- `source_renames = true` works with local and OneDrive destinations because both can compute OneDrive's QuickXorHash. For other destinations, remove it or check the requirements in [Notes](#notes).

### Source: iCloud Drive

Backs up files from iCloud Drive through an rclone `iclouddrive` remote.

```toml
[source]
source_system = "my-icloud"
source_path = "Documents"
# source_filter = true    # requires a <backup_name>.BT-Filter file
```

- Create the remote with storage type `iclouddrive` and, at the `service` prompt, choose **1** (`drive`, the default). Always use `drive`, also for iCloud Photos.
- Sign in with the regular Apple ID password and a 2FA code; app-specific passwords are not accepted.
- On the iPhone, **Settings > Apple Account > iCloud > Access iCloud Data on the Web** must be enabled. With Advanced Data Protection, approve the access request on a trusted device.
- **Rclone's iCloud trust token expires after 30 days.** Then reconnect the remote with `rclone config reconnect my-icloud:`, using the same rclone configuration as the backup.
- Leave `source_iphotos` at its default (`false`) to read files from the `drive` service.

### Source: iCloud Photos

Backs up the iCloud Photos library through an rclone `iclouddrive` remote. iCloud Photos is read-only, so it can only be used as a source.

```toml
[source]
source_system = "my-icloud"
source_path = "PrimarySync/All Photos"
source_iphotos = true
```

- Use the same `drive` remote as for [iCloud Drive](#source-icloud-drive). `source_iphotos = true` switches it to iCloud Photos by adding `--iclouddrive-service photos` to the rclone command. Do not create a separate remote with service `photos`.
- Sign in with the regular Apple ID password and a 2FA code; app-specific passwords are not accepted.
- On the iPhone, **Settings > Apple Account > iCloud > Access iCloud Data on the Web** must be enabled. With Advanced Data Protection, approve the access request on a trusted device.
- **Rclone's iCloud trust token expires after 30 days.** Then reconnect the remote with `rclone config reconnect my-icloud:`, using the same rclone configuration as the backup.
- `--iclouddrive-service photos` applies to the whole rclone command, so do not combine `source_iphotos = true` with an iCloud Drive destination.
- `PrimarySync/All Photos` selects the personal library. For a single album, use its path, for example `PrimarySync/Favorites`. Shared libraries appear as `SharedSync-<id>`.
- The first listing of a large album can take several minutes. Rclone caches album listings under `[runtime].temp_path` (default `%TEMP%`).

### Source: HTTP server

Backs up files published on a web server through an rclone `http` remote. The remote is read-only, so it can only be used as a source.

```toml
[source]
source_system = "my-http"
source_path = "files/"
# source_filter = true
```

- Create `my-http` with [BT-Rclone-Config](./BT-Rclone-Config.md) (**c** Config, storage type `http`) and set `url`, for example `https://example.com/`. Use `https://` so the transfer is protected by TLS. If the URL contains a user name and password (`https://user:pass@example.com/`), [protect the configuration](./Setup-Guide.md#step-3-protect-the-rclone-configuration).
- The server must return directory listings, such as those generated by Apache, Nginx or Caddy.
- `source_path` is resolved relative to `url`; a path starting with `/` is resolved from the server root. End it with `/` so rclone treats it as a folder without an extra HEAD request.
- To back up only some files, set `source_filter = true` and list them in `<backup_name>.BT-Filter`. Backup examples 3 and 4 read `weather/text_forecasts/txt/` from the public DWD server `https://opendata.dwd.de/` this way.
- HTTP servers provide no checksums, so leave `source_renames` at its default (`false`). When it is enabled, rclone logs `Ignoring --track-renames as the source and destination do not have a common hash`.

---

## Destination recipes

### Destination: Colocated

Omit `[destination]` for a **Colocated Backup**. The data, configuration and logs share the same **BackupHome** under `<backup_data>\<backup_name>\`. For the example above, create:

```text
%USERPROFILE%\BTRepository\BackupData\my-backup\current\
%USERPROFILE%\BTRepository\BackupData\my-backup\archive\
```

### Destination: Split local

Keep the configuration and logs in the repository but store the data in a separate local folder (**Split Backup**). The folder can be on the same drive or a different one.

```toml
[destination]
destination_storage = 'E:\BTStorage'
```

- Set `destination_storage` to the **BackupStorage** root, not the backup folder. `BT-Backup` appends `backup_name`. Here, create `E:\BTStorage\my-backup\current\` and `E:\BTStorage\my-backup\archive\`.
- Omit `destination_system`; for local destinations `destination_posix` is ignored and Windows paths are always used.
- For a network share, use a UNC path (`'\\nas\BTStorage'`). For a removable drive, assign a fixed drive letter.

### Destination: Split OneDrive

Stores the payload on Microsoft OneDrive through an rclone `onedrive` remote — a **Split Backup** on a remote.

```toml
[destination]
destination_system = "my-onedrive"
destination_storage = "BTStorage"
```

- Configure `my-onedrive` as in the [OneDrive source recipe](#source-onedrive), with write access. In OneDrive, create `BTStorage/my-backup/current/` and `BTStorage/my-backup/archive/`. `BT-Backup` checks these folders with `rclone lsjson`.
- Keep the default `destination_posix = true`, so rclone paths use forward slashes.
- Archived versions stay in `archive/` and count towards the OneDrive storage quota.
- If rclone reports that upload chunks are taking too long, try reducing `chunk_size` in the OneDrive remote's advanced settings, not in `.BT-Backup`. Use a multiple of 320 KiB.

---

## Notes

- A missing `current/` or `archive/` directory causes the destination check to fail with `203`. `-ValidateOnly` skips that check; use `-DryRun` before the first real run.
- `source_renames` defaults to `false`. When enabled, it adds `--track-renames --track-renames-strategy hash`, so rclone matches renamed files by hash. Enable it only if the source and destination share a hash algorithm and the destination supports server-side copy or move. See [rclone rename tracking](https://rclone.org/docs/#track-renames).
- With `source_filter = true`, files excluded by the filter are also removed from `current/` by default. Set `destination_de = false` in `[destination]` to keep them.

---

## Related Documentation

- [Setup Guide](./Setup-Guide.md)
- [Examples guide](../Examples/README.md)
- [BT-Backup](./BT-Backup.md)
- [BT-Backup Recipes](./BT-Backup-Recipes.md)
- [BT-Rclone-Config](./BT-Rclone-Config.md)
- [BT-File-Credentials](./BT-File-Credentials.md)
- [Glossary](./Glossary.md)
