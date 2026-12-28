# Changelog

Notable user-facing changes for each release. Unreleased entries summarize changes since the latest tag. Past entries are reconstructed from the repository's Git tags and commit history; GitHub release notes were not available.

## Unreleased

- No unreleased changes.

## v26.12.28.0

- **Feature:** Added `Read-ConfigValue` and `Read-ConfigTableCount` to BT.Common for reading typed TOML configuration values (`String`, `Boolean`, `Integer`, `Float`) with defaults, required keys and empty-string checks, and for counting `[[array]]` records. Errors use the new exit codes `820`–`824`.
- **Feature:** `BT-Backup` and `BT-Plan` now read the configuration with these helpers, loading the minimal configuration (`[bt-backup]` / `[bt-plan]`, `[runtime]`, `[mail]`) before the remaining sections. Type errors in the remaining sections are therefore detected after the mail settings are loaded and are reported by e-mail; previously the whole file was checked first and such errors ended with `105` without an e-mail.
- **Feature:** Configuration structure errors in `BT-Backup` and `BT-Plan` now return `820`–`824`; `105` (`ParamParse`) was removed. A missing `backup_name`, `backup_data` or `plan_name` returns `823` (was `105`) and an empty one `824` (was `102`). An empty `temp_path`, `lock_path` or `rclone_prog` now returns `824`; `temp_path` and `lock_path` no longer fall back to the default, and `rclone_prog` previously returned `102`.
- **Feature:** `BT-Backup` now returns `133` (`DecodePassword`) when the rclone config password cannot be decoded (was `106`, shared with the destination check). The destination storage check now returns `203` (`RcloneStorage`, was `106` `ParamDest`).
- **Feature:** Renumbered exit codes into ranges: shared `0`–`199` (defined in BT.Common), `BT-Backup` `200`–`249`, `BT-Plan` `400`–`449`, helper scripts `600`–`649` (`BT-Rclone-Config` `600`–`609`) and BT.Common `800`–`899`. Shared codes are grouped as configuration file `121`–`122`, credentials and passwords `131`–`134` and mail `141`–`144`; BT.Common shutdown codes moved from `807`–`808` to `811`–`812`.
- **Feature:** When `BT-Plan` stops reading `[[jobs]]` because of a configuration error, the e-mail job table shows the unread jobs as `Not Loaded`.
- **Refactor:** Replaced `ConfigFileParameters` in `BT-Backup` and `BT-Plan` with `BackupCoreConfig` / `PlanCoreConfig` and `SessionConfig`, and split job handling in `BT-Plan` into loading (`ProcessParamJobsOrIssue`) and readiness and scheduling checks (`ProcessJobsReadiness`).
- **Refactor:** Reworked `if` conditions in `BT-Backup` and `BT-Plan` to check function results against `$null` and assign them inline when needed. Behavior is unchanged.
- **Refactor:** Named the local retry limits and delays for coordinator lock acquisition and session temporary directory cleanup in `BT.Common`, without changing their behavior.
- **Feature:** `BT-Backup` and `BT-Plan` session lock files now use `.` instead of `_` to separate the prefix from the configuration name: `BT-Backup.<backup_name>.lock` (was `BT-Backup_<backup_name>.lock`) and `BT-Plan.<plan_name>.lock` (was `BT-Plan_<plan_name>.lock`).
- **Feature:** `BT-Backup` and `BT-Plan` now reject configuration file base names that contain a dot anywhere (previously only names beginning with a dot were rejected), so `backup_name` and `plan_name` can no longer contain dots.
- **Documentation:** Updated the lock file names in the `BT-Backup` and `BT-Plan` documentation and in the example configuration files.
- **Documentation:** Updated the configuration file base name rules in the `BT-Backup` and `BT-Plan` documentation.
- **Documentation:** Documented the BT.Common configuration readers and exit codes `820`–`824`. Updated the exit codes, configuration defaults and empty-value rules in the `BT-Backup` and `BT-Plan` documentation.
- **Documentation:** Updated the exit code tables in all tool documentation to the new numbering.
- **Documentation:** Corrected the `BT-Backup` documentation: PSToml parses the `.BT-Backup` file, `rclone_credentials` is a `.BT-File-Credentials` file, and rclone is expected in its default location.
- **Documentation:** Added the [BT-Backup Recipes](Docs/BT-Backup-Recipes.md) guide with ready-to-use `[source]` settings for a local folder, OneDrive, iCloud Drive, iCloud Photos and an HTTP server, and `[destination]` settings for colocated, split local and split OneDrive backups.
- **Documentation:** Backup Toolkit is now tested against Rclone `v1.76.0`; updated the tested Rclone version in the README.

## v26.11.02.0

- **Feature:** Added shutdown event inspection to BT.Common, including detection of a pending system shutdown.
- **Feature:** Added coordinator lock helpers to BT.Common (`Open-CoordinatorLockFile` / `Close-CoordinatorLockFile`).
- **Feature:** `BT-Backup` and `BT-Plan` now check for a pending or ongoing system shutdown and use a coordinator lock during startup.
- **Feature:** `BT-Backup` and `BT-Plan` now reject configuration filenames beginning with `.`.
- **Feature:** Write-Log now prefixes debug messages with [Debug] in console output and message dialogs, and after the timestamp in log files.
- **Refactor:** Renamed BT.Common session helpers: `CreateSessionLockFile` → `Open-SessionLockFile`, `RemoveSessionLockFile` → `Close-SessionLockFile`, `CreateSessionTemporaryDir` → `Initialize-SessionTemporaryDirectory`, `RemoveSessionTemporaryDir` → `Remove-SessionTemporaryDirectory`.
- **Refactor:** BT.Common exit codes are now `801`–`808`.
- **Website:** Customized the public project website's appearance with a Primer stylesheet override.
- **Documentation:** Prepared the main README for publication on the [public Backup-Toolkit project site](https://maciej-smigielski.github.io/Backup-Toolkit/).
- **Documentation:** Added a "Support and responsibilities" section to the README.
- **Documentation:** Updated all relevant documentation for the changes above.

## v26.10.28.0

- Initial public release of Backup Toolkit.
