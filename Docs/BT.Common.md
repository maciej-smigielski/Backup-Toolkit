# BT.Common

Shared PowerShell 5.1 module used by the core runtime tools and supporting utilities, including `BT-Backup`, `BT-Plan`, `BT-File-Credentials`, `BT-Mail-Credentials`, `BT-File-Get-Password`, `BT-Mail-Send`, and `BT-Rclone-Config`. It bundles common building blocks that scripts should not reimplement:

- a shared `$BTCommon` PSCustomObject for communication between the module and its consumers,
- a common logger with e-mail hooks (`Write-Log`, `Write-LogError`),
- a message dialog with a caller-supplied title and message (`Show-MessageDialog`),
- save and open file dialogs with caller-supplied titles and filters; the save dialog also accepts a default filename and both return the selected path or `$null` if canceled,
- a New/Open/Close choice dialog with a caller-supplied title and prompt (`Select-NewOrOpenFile`),
- a common timestamp format,
- helpers for reading shutdown events from the Windows System log and checking whether shutdown is pending,
- session and coordinator lock helpers, plus session temporary directory helpers,
- formatting helpers for elapsed time and byte size,
- typed readers for values and record counts of a parsed TOML configuration (`Read-ConfigValue`, `Read-ConfigTableCount`),
- a controlled exit routine that respects the `NoPause` / non-interactive contract.

The module is loaded by every consumer script via `Import-Module` and exposes both its state variable and its functions.

Part of the **Backup-Toolkit** — a PowerShell-based backup automation platform for Windows.

---

## Purpose

`BT.Common` exists so that every Backup-Toolkit script sees the same logging, locking and cleanup semantics without copy-pasting boilerplate. Concretely it lets a script:

- initialise a session by calling `Initialize-BTCommon` (sets `NoPause`, `DebugMode`, `DebugToConsole`, and `ApplicationTitle` on `$BTCommon`),
- write a single line to console, log file and outgoing mail body with one `Write-Log` call,
- turn any caught exception into a uniform `Error: (code)[file:line/…]` line via `Write-LogError`,
- show a message dialog or prompt for a file path through shared Windows Forms helpers,
- create timestamps in the common `yyyy-MM-dd HH:mm:ss` format with `Get-Timestamp`,
- read shutdown events since boot with `Get-ShutdownEventsSinceBoot` and determine pending shutdown state with `Test-ShutdownPending`,
- acquire and release a per-session lock file that records `PID`, `COMMAND` and `LOG`,
- acquire and release a coordinator lock file derived from the lock directory name,
- create and reliably clean up a per-session temporary directory (with retry),
- format durations (`Get-ElapsedDurationString`) and byte sizes (`Format-ByteSizeString`) consistently across summary lines and logs,
- read and type-check configuration values with defaults, required keys and empty-string rules (`Read-ConfigValue`), and count `[[array]]` table records (`Read-ConfigTableCount`), with uniform log lines and error codes,
- exit with a stable exit code while honouring `NoPause` / `NonInteractive` (`Exit-Pause`).

The module does **not** manage backup semantics (rclone, plans, credentials); those live in the individual tools.

---

## Location

| Item | Path |
| --- | --- |
| Module manifest | `Tools/Modules/BT.Common/BT.Common.psd1` |
| Module script | `Tools/Modules/BT.Common/BT.Common.psm1` |
| Related documentation | `Docs/Glossary.md` |

---

## Requirements

- Windows PowerShell 5.1
- Read access to the Windows System event log is required when using the shutdown event helpers.
- Windows Forms is required when using the dialog helpers.
- `Set-StrictMode -Version Latest` compatible callers (the module runs in strict mode itself)

No network access. No external modules.

---

## Module State — `$BTCommon`

The module exports a single `PSCustomObject` named `$BTCommon` that carries the session state between the module and its consumers:

- `NoPause` — pause flag for `Exit-Pause`; set by `Initialize-BTCommon`.
- `DebugMode` — enables `-DebugLevel` log lines; set by `Initialize-BTCommon`.
- `DebugToConsole` — writes debug-level lines to the console; set by `Initialize-BTCommon`.
- `ApplicationTitle` — title used by message dialogs requested through the logger; set by `Initialize-BTCommon`.
- `LogDir` — session log directory; set by the consumer script.
- `LogFile` — session log file; set by the consumer script.
- `MailBody` — accumulated `Segment`/`Line` entries for the outgoing mail; filled by `Write-Log`.
- `LockDir` — session lock directory; set by the consumer script.
- `SessionLockFile` — session lock file path; set by the consumer script.
- `SessionLockFileHandle` — open handle held while the session lock is active; set by `Open-SessionLockFile`.
- `CoordinatorLockFile` — coordinator lock file path; derived from `LockDir` by `Open-CoordinatorLockFile`.
- `CoordinatorLockFileHandle` — open handle held while the coordinator lock is active; set by `Open-CoordinatorLockFile`.
- `TempDir` — parent temp directory; set by the consumer script.
- `ProcessTempDir`, `ProcessTempDirCreated` — per-session temp folder and its created flag; set by `Initialize-SessionTemporaryDirectory`.

`$BTCommon` is exported by `Export-ModuleMember -Variable BTCommon`, so all assignments in a consumer script mutate the module's own state.

---

## Lock Files

The session lock path is supplied by the consumer in `SessionLockFile`. `Open-SessionLockFile` writes `PID`, `COMMAND` and `LOG`, then keeps the file open with `FileShare.Read`; `Close-SessionLockFile` closes the handle and deletes the file.

The coordinator lock is separate. `Open-CoordinatorLockFile` derives its filename from the leaf name of `LockDir`, prefixes it with a dot, and places it inside `LockDir`. It writes the same metadata and keeps the file open with `FileShare.Read`; `Close-CoordinatorLockFile` closes the handle and deletes it.

---

## Exit Definitions — `$BTExit`

The module exports `$BTExit`, a hashtable of shared and module-defined results. Each entry contains a `Code` and a `Message`. A result can be logged without becoming the process exit code.

| Reserved range | Owner |
| --- | --- |
| `0`–`199` | Shared results defined in `$BTExit`. |
| `200`–`249` | Local results defined by `BT-Backup`. |
| `400`–`449` | Local results defined by `BT-Plan`. |
| `600`–`649` | Reserved for helper scripts; each script defines its own local results. |
| ↳ `600`–`609` | `BT-Rclone-Config` |
| `800`–`899` | Results from `BT.Common` helpers, defined in `$BTExit`. |

### Shared results

| Code | Key | Meaning |
| --- | --- | --- |
| `0` | `Success` | Completed successfully. |
| `1` | `Unhandled` | Unhandled exception. |
| `101` | `General` | General error that stops the script. |
| `102` | `Param` | Invalid configuration parameter. |
| `111` | `Multiple` | More than one error was recorded. |
| `121` | `ConfigFileRead` | Unable to read or parse the configuration file. |
| `122` | `ConfigFileShow` | Unable to render the parsed configuration for diagnostic output. |
| `131` | `CredentialsFileRead` | Unable to read or validate the credential file. |
| `132` | `CredentialsFileWrite` | Unable to write the credential file. |
| `133` | `DecodePassword` | Unable to decode the stored password. |
| `134` | `EmptyPassword` | Password is empty. |
| `141` | `MailAttachement` | Unable to prepare the mail attachment. |
| `142` | `MailCredentials` | Unable to decode the password when preparing a mail report. |
| `143` | `MailRecipients` | No recipients remain after parsing the recipient list. |
| `144` | `MailSend` | Unable to send mail. |

### Helper results

| Key | Code | Message |
| --- | --- | --- |
| `CoordinatorLock` | 801 | Coordinator lock process failed |
| `CoordinatorUnlock` | 802 | Coordinator unlock process failed |
| `SessionLock` | 803 | Session lock process failed |
| `SessionUnlock` | 804 | Session unlock process failed |
| `SessionTempDirCreate` | 805 | Temporary directory creation failed |
| `SessionTempDirRemove` | 806 | Temporary directory cleanup failed |
| `ShutdownStarted` | 811 | Operating system is shutting down |
| `ShutdownPending` | 812 | Operating system shutdown is pending |
| `ConfigArgumentConflict` | 820 | Invalid parameter combination for reading configuration |
| `ConfigTableType` | 821 | Configuration table has invalid type |
| `ConfigElementType` | 822 | Configuration element has invalid type |
| `ConfigElementMissing` | 823 | Configuration element is required but missing |
| `ConfigElementEmpty` | 824 | Configuration element is an empty or whitespace-only string |

Lock, temporary-directory and configuration-reader helpers return `$null` on success or one of these definitions on failure. `Test-ShutdownPending` returns `$null` when no shutdown is pending, otherwise `$BTExit.ShutdownStarted` or `$BTExit.ShutdownPending`. Consumer scripts propagate the returned object into their own exit / error handling.

---

## Functions

- `Initialize-BTCommon` — sets `NoPause`, `DebugMode`, `DebugToConsole`, and `ApplicationTitle` on `$BTCommon`.
- `Exit-Pause` — exits the script with the given code, pausing for Enter only when `$BTCommon.NoPause -eq $false`.
- `Write-Log` — writes one line to any combination of host, log file and mail body, with an optional debug level and `-ShowDialogBox` option. A `-DebugLevel` line reaches the console only when both `DebugMode` and `DebugToConsole` are enabled.
- `Write-LogError` — builds a uniform error / warning line (with call-stack and optional exit code), forwards it to `Write-Log`, and supports `-ShowDialogBox`.
- `Get-ShutdownEventsSinceBoot` — reads Windows System log events since the last boot: shutdown requests (1074), cancellations (1075), and shutdown-start events (13). Returns objects with `RecordId`, `TimeCreated`, `Id`, `Description`, and `Message`, and writes diagnostic details through `Write-Log`.
- `Test-ShutdownPending` — returns `$null` when no shutdown is pending; returns `$BTExit.ShutdownStarted` if shutdown has started (event 13), or `$BTExit.ShutdownPending` if the latest shutdown request (event 1074) has not been followed by a cancellation (event 1075).
- `Open-CoordinatorLockFile` — derives and creates the coordinator lock file in `LockDir`, retrying up to 30 times at one-second intervals; logs the successful attempt number, writes `PID`, `COMMAND` and `LOG`, and keeps its handle open.
- `Close-CoordinatorLockFile` — releases the coordinator lock handle and deletes the coordinator lock file.
- `Open-SessionLockFile` — creates the session lock file with `PID`, `COMMAND` and `LOG`, and keeps the handle open.
- `Close-SessionLockFile` — releases the handle and deletes the session lock file.
- `Initialize-SessionTemporaryDirectory` — creates a per-session `<TempDir>/{GUID}` folder.
- `Remove-SessionTemporaryDirectory` — deletes the per-session temp folder, retrying on transient failures.
- `Get-ElapsedDurationString` — formats an elapsed time as a compact `d h m s` string.
- `Format-ByteSizeString` — formats a byte count as `B`, `KiB`, `MiB`, `GiB` or `TiB`.
- `Get-Timestamp` — returns the current time as `yyyy-MM-dd HH:mm:ss`.
- `Show-MessageDialog` — shows a message using the supplied `-Title` and `-Message`.
- `Show-ConfirmationDialog` — asks for confirmation using `-Title` and `-Message`; returns `$true` when confirmed, otherwise `$false`.
- `Show-SaveFileDialog` — shows a save dialog with `-Title`, `-Filter`, and `-DefaultFileName`; returns the selected path or `$null` if canceled.
- `Show-OpenFileDialog` — shows an open dialog with `-Title` and `-Filter`; returns the selected path or `$null` if canceled.
- `Select-NewOrOpenFile` — displays New/Open/Close choices using `-Title` and `-Prompt`; returns `New`, `Open`, or `Close`.
- `Read-ConfigValue` — reads key `-KeyName` from table `-TableName` of a parsed TOML object (`-ConfigFileContent`, e.g. from `ConvertFrom-Toml`), checks it against `-ValueType` (`String`, `Boolean`, `Integer`, `Float`) and stores it in the variable passed as `-ValueOutput [ref]`. A missing table or key uses `-DefaultValue`, or fails with `$BTExit.ConfigElementMissing` when `-Required` is given instead. A present table that is not an `OrderedDictionary` fails with `$BTExit.ConfigTableType`; a value (or default) of the wrong type fails with `$BTExit.ConfigElementType`. `Integer` expects `Int64` (an `Int32` default is converted); `Float` expects a finite `Double`. For `String`, an empty or whitespace-only value (or default) fails with `$BTExit.ConfigElementEmpty` unless `-AllowEmptyValue` is set; using `-AllowEmptyValue` with any other type fails with `$BTExit.ConfigArgumentConflict`.
- `Read-ConfigTableCount` — counts records of array table `-TableName` (`[[TableName]]` in TOML) in `-ConfigFileContent` and stores the count in `-CountOutput [ref]`. A missing section or an empty array gives `0`; a section that is not an array, or a record that is not an `OrderedDictionary`, fails with `$BTExit.ConfigTableType` and leaves the count at `0`.

---

## Exported Members

`Export-ModuleMember` declares the public surface explicitly:

- **Functions**: `Initialize-BTCommon`, `Exit-Pause`, `Write-Log`, `Write-LogError`, `Get-ShutdownEventsSinceBoot`, `Test-ShutdownPending`, `Open-CoordinatorLockFile`, `Close-CoordinatorLockFile`, `Open-SessionLockFile`, `Close-SessionLockFile`, `Initialize-SessionTemporaryDirectory`, `Remove-SessionTemporaryDirectory`, `Get-Timestamp`, `Get-ElapsedDurationString`, `Format-ByteSizeString`, `Show-MessageDialog`, `Show-ConfirmationDialog`, `Show-SaveFileDialog`, `Show-OpenFileDialog`, `Select-NewOrOpenFile`, `Read-ConfigValue`, `Read-ConfigTableCount`.
- **Variables**: `BTCommon`, `BTExit`.

Members not on these lists (e.g. internal helpers, `$BTExit` keys used only inside the module) are inaccessible from the consumer scope.

---

## Integration Points

| Component | Relationship |
| --- | --- |
| [BT-Backup](./BT-Backup.md) | Uses every helper — logging, locking, session temp, byte / duration formatting, configuration readers for the `.BT-Backup` file. |
| [BT-Plan](./BT-Plan.md) | Same lifecycle as `BT-Backup`, including configuration readers for the `.BT-Plan` file; also drives plan-level `MailBody` segments. |
| [BT-File-Credentials](./BT-File-Credentials.md) | Uses the shared logger, error reporting, and credential-file dialogs. |
| [BT-Mail-Credentials](./BT-Mail-Credentials.md) | Uses the shared logger, error reporting, and credential-file dialogs. |
| [BT-File-Get-Password](./BT-File-Get-Password.md) | Uses the shared logger and error reporting. |
| [BT-Mail-Send](./BT-Mail-Send.md) | Uses the shared logger and error reporting. |
| [BT-Rclone-Config](./BT-Rclone-Config.md) | Uses the shared logger and error reporting. |

---

## Notes

- The module is strict-mode-safe (`Set-StrictMode -Version Latest` inside the module and expected on the caller side).
- `Write-Log` swallows nothing — it only writes; failures on `Add-Content` propagate to the caller.
- Log lines carry a `yyyy-MM-dd HH:mm:ss:` timestamp prefix.
- The mail body stores raw lines and lets `BT-Mail-Send` decide on formatting.
- Retry logic in `Remove-SessionTemporaryDirectory` is intentional — files in the temp directory may still be transiently held after use (for example, an attachment file after `Send-MailMessage` completes or fails, or files being scanned by antivirus or a sync client).
- `-ValueOutput` / `-CountOutput` must reference a variable (`[ref]$Value`), not an object property; callers read into a local variable and then assign it.
- `Read-ConfigValue` reads keys of a single table only. To read fields of an `[[array]]` record, wrap the record as a one-table dictionary, e.g. `@{ "jobs[1]" = $Content['jobs'][0] }`, and pass `jobs[1]` as `-TableName`.
- No function opens files with `FileShare.None` — the lock file is intentionally readable while held so operators can inspect `PID`, `COMMAND`, `LOG` of a running session.

---

## Related Documentation

- [Architecture](./Architecture.md)
- [Components](./Components.md)
- [BT-Backup](./BT-Backup.md)
- [BT-Backup Recipes](./BT-Backup-Recipes.md)
- [BT-Plan](./BT-Plan.md)
- [Glossary](./Glossary.md)
