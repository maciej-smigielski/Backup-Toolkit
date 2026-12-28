<#
.SYNOPSIS
    BT-Backup.ps1 - Narzędzie do tworzenia backupów przy użyciu rclone.

.DESCRIPTION
    Skrypt wykorzystuje rclone do tworzenia i synchronizacji kopii zapasowych.

.PARAMETER ConfigFile
    (Required) Ścieżka do pliku konfiguracyjnego. Musi wskazywać plik konfiguracyjny (*.BT-Backup).

.PARAMETER LogPath
    (Optional) Ścieżka do katalogu logów. Jeżeli nie podany, używany jest domyślny katalog logów.

.PARAMETER ValidateOnly
    (Optional) Przełącznik uruchamiający skrypt w trybie walidacji, nie wykonuje rclone sync i nie wysyła maila.

.PARAMETER DryRun
    (Optional) Przełącznik powoduje wywołanie rclone w trybie dry-run, nie wykonuje faktycznych zmian.

.PARAMETER NoMail
    (Optional) Przełącznik wyłączający wysyłanie maila po wykonaniu backupu.

.PARAMETER FromPlan
    (Optional) Przełącznik wskazujący, że backup został uruchomiony z poziomu planu BT-Plan.
    Wyświetla na output zawartość maila.
    Włącza NoPause.

.PARAMETER NoPause
    (Optional) Przełącznik wyłączający pauzę na końcu wykonania.

.PARAMETER Debug
    (Optional) Włącza tryb debugowania i dodatkowe informacje diagnostyczne.

.EXAMPLE
    .\BT-Backup.ps1 -ConfigFile config.BT-Backup
    Uruchamia skrypt w trybie standardowym.

.EXAMPLE
    .\BT-Backup.ps1 -ConfigFile config.BT-Backup -LogPath C:\Logs
    Uruchamia skrypt w trybie standardowym, z określonym katalogiem logów.

.EXAMPLE
    .\BT-Backup.ps1 -ConfigFile config.BT-Backup -ValidateOnly
    Uruchamia skrypt w trybie walidacji, nie wykonuje rclone sync i nie wysyła maila.

.EXAMPLE
    .\BT-Backup.ps1 -ConfigFile config.BT-Backup -DryRun
    Uruchamia rclone w trybie dry-run, nie wykonuje faktycznych zmian.

.EXAMPLE
    .\BT-Backup.ps1 -ConfigFile config.BT-Backup -NoMail
    Uruchamia skrypt w trybie standardowym, bez wysyłania maila po wykonaniu backupu.

.EXAMPLE
    .\BT-Backup.ps1 -ConfigFile config.BT-Backup -NoPause
    Uruchamia skrypt w trybie standardowym, bez pauzy na końcu.

.EXAMPLE
    .\BT-Backup.ps1 -ConfigFile config.BT-Backup -Debug
    Uruchamia skrypt w trybie debugowania.

.NOTES
    Autor: Maciej-Smigielski
    Dokumentacja: Docs/BT-Backup.md
#>

[CmdletBinding()]
param(
    # Wymagany plik konfiguracyjny w formacie BT-Backup
    [Parameter(Position = 0)]
    [string]$ConfigFile,

    # Katalog logów, jeżeli nie podany, to używa katalogu logs w katalogu pliku konfiguracyjnego
    [Parameter(Position = 1)]
    [string]$LogPath,

    # Opcjonalny przełącznik ValidateOnly, nie wykonuje rclone sync i nie wysyła maila
    [switch]$ValidateOnly,

    # Opcjonalny przełącznik DryRun, uruchamina rclone w trybie dry-run, nie wykonuje faktycznych zmian
    [switch]$DryRun,

    # Opcjonalny przełącznik NoMail, wyłącza wysyłanie maila po wykonaniu backupu
    [switch]$NoMail,

    # Opcjonalny przełącznik FromPlan, wskazujący, że backup został uruchomiony z poziomu planu BT-Plan
    [switch]$FromPlan,

    # Opcjonalny przełącznik NoPause
    [switch]$NoPause
)

# try-catch blok do obsługi nieprzewidzianych wyjątków
try {

# Wersja skryptu
$ScriptVersion = "26.12.28.0"

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Kodowanie konsoli na UTF-8
cmd /c "chcp 65001 >nul"
$OutputEncoding = [System.Text.Encoding]::UTF8

# Sprawdzenie i zapamietanie trybu debug
$DebugMode = $PSBoundParameters.ContainsKey('Debug')

# Czy PowerShell ma pełną ścieżkę do aktualnie uruchomionego skryptu
if ([string]::IsNullOrWhiteSpace($PSCommandPath)) {
    throw "PSCommandPath is empty."
}

# Dane wywołanego skryptu 
$Script = [PSCustomObject]@{
    # Komenda skryptu
    CommandPath = $PSCommandPath
    # Ścieżka do katalogu skryptu
    HomeDir = $PSScriptRoot
    # Pobierz nazwę pliku skryptu
    Name = [System.IO.Path]::GetFileName($PSCommandPath)
    # Pobierz nazwę pliku skryptu bez rozszerzenia
    BaseName = [System.IO.Path]::GetFileNameWithoutExtension($PSCommandPath)
}

# Importuje moduł BT.Common
try {
    Import-Module "$PSScriptRoot\Modules\BT.Common\BT.Common.psd1" -Force -ErrorAction Stop
}
catch {
    throw
}

# Unblock biblioteki PSToml.dll, dla modułu PSToml
try {
    Unblock-File "$PSScriptRoot\Modules\PSToml\bin\net472\PSToml.dll" -ErrorAction Stop
} catch {
    throw
}   

# Importuje moduł PSToml
try {
    Import-Module "$PSScriptRoot\Modules\PSToml\PSToml.psd1" -Force -ErrorAction Stop
} catch {
    throw
}

# Inicjalizacja modułu BT.Common
$null = Initialize-BTCommon -NoPause:($NoPause -or $FromPlan) -DebugMode:$DebugMode

# Definicje lokalnych kodów wyjścia skryptu i odpowiadających im komunikatów błędów, numeracja wspólna z $BTExit (BT.Common)
# Zakres kodów lokalnych skryptu: 200-249
$ScriptExit = @{
    RcloneVersion = @{ Code = 201; Message = "Rclone version check failed" }
    RcloneListing = @{ Code = 202; Message = "Rclone listing failed" }
    RcloneStorage = @{ Code = 203; Message = "Rclone destination storage error, process failed" }   # Brak katalogu storage, backup_name, current lub archive w miejscu docelowym
    #
    RcloneSync = @{ Code = 211; Message = "Rclone execution failed" }
    #
    StatsArchive = @{ Code = 221; Message = "Archive statistics collection failed" }
    StatsRcloneLog = @{ Code = 222; Message = "Rclone log statistics collection failed" }
}

# Zbiór kodów wyjścia i komunikatów błędów
$ExitResults = @{}
$ExitResults_displayed = 0

# Domyślne wartości dla katalogów i prefiksów
$default_storage_archive_dir = "archive"        # katalog archiwum, w nim są tworzone podkatalogi dla sesji rclone --backup-dir
$default_storage_current_dir = "current"        # katalog bieżącej kopii zapasowej, rclone dest-path
$default_log_dir = "logs"                       # katalog log, w nim są tworzone pliki log dla sesji skryptu i rclone
$default_storage_archive_prefix = "archive"     # prefix katalogu archiwum dla sesji rclone --backup-dir
$default_rclone_log_prefix = "rclone"           # prefix pliku log rclone dla sesji
$default_script_log_prefix = "BT-Backup"        # prefix pliku log skryptu dla sesji
$default_lock_prefix = "BT-Backup"              # prefix pliku lock dla sesji
$default_config_extension = "BT-Backup"         # rozszerzenie pliku konfiguracyjnego backup
$default_filter_extension = "BT-Filter"         # rozszerzenie pliku konfiguracyjnego filter rclone
$default_script_log_extension = "log"           # rozszerzenie pliku log skryptu
$default_rclone_log_extension = "log"           # rozszerzenie pliku log rclone
$default_lock_extension = "lock"                # rozszerzenie pliku lock
    
# Pobranie aktualnej daty i czasu
$DT = Get-Date
$DTSTR = "$($DT.ToString("yyyy-MM-dd_HH-mm-ss"))"

# Script information
Write-Log -LogLine ("Script.CommandPath: >$($Script.CommandPath)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Script.HomeDir: >$($Script.HomeDir)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Script.Name: >$($Script.Name)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Script.BaseName: >$($Script.BaseName)<") -DebugLevel:$true -WriteToHost:$true

# Versions
Write-Log -LogLine ("Script Version: >$($ScriptVersion)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Module BT.Common Version: >$((Get-Module BT.Common).Version.ToString())<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Module PSToml Version: >$((Get-Module PSToml).Version.ToString())<") -DebugLevel:$true -WriteToHost:$true

# User and current directory information
Write-Log -LogLine ("Env.User: >$($env:USERNAME)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Env.CD: >$((Get-Location).Path)<") -DebugLevel:$true -WriteToHost:$true

# Arguments
Write-Log -LogLine ("Arg.ConfigFile: >$($ConfigFile)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Arg.LogPath: >$($LogPath)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Arg.ValidateOnly: >$($ValidateOnly)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Arg.DryRun: >$($DryRun)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Arg.NoMail: >$($NoMail)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Arg.FromPlan: >$($FromPlan)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Arg.NoPause: >$($NoPause)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("Arg.Debug: >$($DebugMode)<") -DebugLevel:$true -WriteToHost:$true

# Sprawdzenie parametrów, plik ConfigFile musi być podany i nie może być pusty
if ([string]::IsNullOrWhiteSpace($ConfigFile)) {
    $ExitResult_local=$BTExit.General
    Write-LogError -LogMessage ("Parameter Arg.ConfigFile is empty.") -CallStackFrame:(Get-PSCallStack)[0] `
        -ErrorRecord:$null `
        -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
        -WriteToHost:$true
    Exit-Pause -ExitCode:$($ExitResult_local.Code)
}

# Sprawdzenie istnienia pliku ConfigFile
try {
    $ConfigFilePath = Get-Item $ConfigFile -ErrorAction Stop
} catch {
    $ExitResult_local=$BTExit.General
    Write-LogError -LogMessage ("Check parameter Arg.ConfigFile >$ConfigFile<") -CallStackFrame:(Get-PSCallStack)[0] `
        -ErrorRecord:$_ `
        -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
        -WriteToHost:$true
    Exit-Pause -ExitCode:$($ExitResult_local.Code)
}
Write-Log -LogLine ("ConfigFilePath: >$ConfigFilePath<") -DebugLevel:$true -WriteToHost:$true

# Sprawdzenie czy podana ścieżka do pliku ConfigFile wskazuje na plik (a nie katalog)
if ($ConfigFilePath.PSIsContainer) {
    $ExitResult_local=$BTExit.General
    Write-LogError -LogMessage ("Parameter ConfigFilePath >$ConfigFilePath< points to a directory, not a file.") -CallStackFrame:(Get-PSCallStack)[0] `
        -ErrorRecord:$null `
        -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
        -WriteToHost:$true
    Exit-Pause -ExitCode:$($ExitResult_local.Code)
}

# Dane pliku config
$ConfigFileInfo = [PSCustomObject]@{
    # Ścieżka do katalogu w którym jest plik konfiguracyjny
    HomeDir = $ConfigFilePath.DirectoryName
    # Ścieżka do katalogu nadrzędnego w którym jest plik konfiguracyjny
    ParentDir = Split-Path -Path $ConfigFilePath.DirectoryName
    # Nazwa katalogu bazowego w którym jest plik konfiguracyjny
    BaseDir = Split-Path -Path $ConfigFilePath.DirectoryName -Leaf
    # Nazwa pliku konfiguracyjnego bez rozszerzenia
    BaseName = $ConfigFilePath.BaseName
    # Rozszerzenie pliku konfiguracyjnego
    Extension = $ConfigFilePath.Extension
}

# Flagi podsumowujące stan wykonania backup (Archived, Transferred, Deleted, Renamed)
$SummaryFlags = [PSCustomObject]@{
    # Flaga Archived X/N/A
    SummaryFlagArchived = "X"
    # Flaga Transferred X/N/T
    SummaryFlagTransferred = "X"
    # Flaga Deleted X/N/D
    SummaryFlagDeleted = "X"
    # Flaga Renamed X/N/R
    SummaryFlagRenamed = "X"
}

# Wyświetla informacje o pliku config
Write-Log -LogLine ("ConfigFileInfo.HomeDir: >$($ConfigFileInfo.HomeDir)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("ConfigFileInfo.ParentDir: >$($ConfigFileInfo.ParentDir)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("ConfigFileInfo.BaseDir: >$($ConfigFileInfo.BaseDir)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("ConfigFileInfo.BaseName: >$($ConfigFileInfo.BaseName)<") -DebugLevel:$true -WriteToHost:$true
Write-Log -LogLine ("ConfigFileInfo.Extension: >$($ConfigFileInfo.Extension)<") -DebugLevel:$true -WriteToHost:$true

# Sprawdzenie BaseName, nazwa pliku config bez rozszerzenia, nie moze być pusta
if ([string]::IsNullOrWhiteSpace($($ConfigFileInfo.BaseName))) {
    $ExitResult_local=$BTExit.General
    Write-LogError -LogMessage ("BaseName in ConfigFilePath >$ConfigFilePath< is empty.") -CallStackFrame:(Get-PSCallStack)[0] `
        -ErrorRecord:$null `
        -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
        -WriteToHost:$true
    Exit-Pause -ExitCode:$($ExitResult_local.Code)
}

# Sprawdzenie BaseName, nazwa pliku config nie może zawierać spacji ani kropek
if (($ConfigFileInfo.BaseName -match ' ') -or ($ConfigFileInfo.BaseName -match '\.')) {
    $ExitResult_local=$BTExit.General
    Write-LogError -LogMessage ("BaseName in ConfigFilePath >$ConfigFilePath< cannot contain spaces or dots.") -CallStackFrame:(Get-PSCallStack)[0] `
        -ErrorRecord:$null `
        -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
        -WriteToHost:$true
    Exit-Pause -ExitCode:$($ExitResult_local.Code)
}

# Sprawdzenie rozszerzenia, musi być równa nazwie skryptu $default_config_extension
# porównanie w wersji uppercase, aby zaakceptować różne wielkości liter
if ($($ConfigFileInfo.Extension).ToUpperInvariant() -ne (("."+$($default_config_extension)).ToUpperInvariant())) {
    $ExitResult_local=$BTExit.General
    Write-LogError -LogMessage ("Extension in ConfigFilePath >$ConfigFilePath< must be >.$($default_config_extension)<.") -CallStackFrame:(Get-PSCallStack)[0] `
        -ErrorRecord:$null `
        -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
        -WriteToHost:$true
    Exit-Pause -ExitCode:$($ExitResult_local.Code)
}

# jeżeli podano katalog logów
if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
    # Sprawdza czy istnieje katalog $LogPath
    try {
        $BTCommon.LogDir = Get-Item $LogPath -ErrorAction Stop
    } catch {
        $ExitResult_local=$BTExit.General
        Write-LogError -LogMessage ("Check parameter Arg.LogPath >$LogPath<") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$_ `
            -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
            -WriteToHost:$true
        Exit-Pause -ExitCode:$($ExitResult_local.Code)
    }
} else {
    # Sprawdza czy istnieje katalog log
    try {
        $BTCommon.LogDir = Get-Item (Join-Path -Path $($ConfigFileInfo.HomeDir) -ChildPath $default_log_dir) -ErrorAction Stop
    } catch {
        $ExitResult_local=$BTExit.General
        Write-LogError -LogMessage ("Check $default_log_dir directory") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$_ `
            -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
            -WriteToHost:$true
        Exit-Pause -ExitCode:$($ExitResult_local.Code)
    }
}

# Sprawdzenie czy podana ścieżka do katalogu log wskazuje na katalog (a nie plik)
if (-not $BTCommon.LogDir.PSIsContainer) {
    $ExitResult_local=$BTExit.General
    Write-LogError -LogMessage ("Parameter BTCommon.LogDir >$($BTCommon.LogDir)< points to a file, not a directory.") -CallStackFrame:(Get-PSCallStack)[0] `
        -ErrorRecord:$null `
        -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
        -WriteToHost:$true
    Exit-Pause -ExitCode:$($ExitResult_local.Code)
}

# Tworzy plik log skryptu
try {
    $BTCommon.LogFile = New-Item -Path (Join-Path -Path $BTCommon.LogDir -ErrorAction Stop -ChildPath ($default_script_log_prefix+"_"+$($ConfigFileInfo.BaseName)+"_$DTSTR"+"_$PID"+"."+$default_script_log_extension)) -ItemType File -ErrorAction Stop
} catch {
    $ExitResult_local=$BTExit.General
    Write-LogError -LogMessage ("Create BTCommon.LogFile") -CallStackFrame:(Get-PSCallStack)[0] `
        -ErrorRecord:$_ `
        -ExitResult:$ExitResult_local -IncludeErrorMessage:$true `
        -WriteToHost:$true
    Exit-Pause -ExitCode:$($ExitResult_local.Code)
}
Write-Log -LogLine ("BTCommon.LogFile: >$($BTCommon.LogFile)<") -DebugLevel:$true -WriteToHost:$true

# Konfiguracja mailowa sesji
$MailConfig = [PSCustomObject]@{
    SendMail = $false                # czy wysyłać mail
    MailTo = ""                      # adres wysyłki mail, obiekt zawierający adresy odbiorców
    MailCredentialsFileData = ""     # mail credentials odczytane z BT-Mail-Credentials
    Subject = ""                     # tytuł maila
    AttachLog = $false               # czy dołączać log do maila
    Attachement = ""                 # załącznik do maila, ścieżka do pliku
}

# Podstawowa konfiguracja backupu z pliku .BT-Backup (backup_name, backup_data)
$BackupCoreConfig = [PSCustomObject]@{
    backup_name = [string]$null                     # nazwa backupu, musi istnieć i być stringiem
    backup_data = [string]$null                     # katalog backup_data, musi istnieć i być stringiem
    backup_data_expanded = [string]$null            # katalog backup_data z rozwiniętymi zmiennymi środowiskowymi
    BackupDataPath = ""                             # katalog backup_data, ustawiane po walidacji
}

# Konfiguracja wspólna sesji backupu
$SessionConfig = [PSCustomObject]@{
    ConfigFileContent = $null               # zawartość pliku ConfigFile wczytana z TOML w ProcessParamOrIssue
    RcloneExecuted = $false                 # czy rclone został uruchomiony
    RcloneExecutedSuccesfully = $false      # czy rclone zakończył się pomyślnie
    RcloneProgPath = ""                     # program rclone
    RcloneConfigFile = ""                   # parametr wywołania rclone config
    RcloneConfigPassword = $false           # czy hasło rclone config jest dostępne
    RcloneConfigPlainTextPassword = ""      # hasło rclone config w postaci tekstu, odczytane z pliku credentials
    RcloneLogFile = ""                      # parametr wywołania rclone, log-file, plik log rclone dla tej sesji
    RcloneLogFilePath = $null               # ścieżka do pliku rclone log-file dla tej sesji, ustawiana podczas analizy logu, obiekt System.IO.FileInfo
    RcloneSourcePath = ""                   # parametr wywołania rclone source-path, format source_system:source_path
    RcloneFilterFile = ""                   # parametr wywołania rclone filter-from
    RcloneTrackRenames = $false             # parametr wywołania rclone track-renames
    RcloneServiceiphotos = $false           # parametr wywołania rclone iclouddrive-service photos
    RcloneStoragePath = ""                  # katalog storage, format destination_system:destination_storage, jak puste to przyjmowany lokalny BackupDataPath
    RcloneStorageLocal = $true              # czy storage jest lokalny
    RcloneStoragePOSIX = $false             # czy ścieżki w systemie docelowym są w formacie POSIX (używają /), jeżeli storage lokalny to $false
    RcloneStorageFC = $true                 # wymusza zmianę wielkości liter w nazwach na docelowym, aby pasowały do źródła, włącza parametr rclone --fix-case
    RcloneStorageCESD = $true               # tworzy na docelowym puste katalogi obecne w źródle, włącza parametr rclone --create-empty-src-dirs
    RcloneStorageDE = $true                 # usuwa z docelowego pliki wykluczone filtrami, włącza parametr rclone --delete-excluded
    RcloneStorageCurrentPath = ""           # parametr wywołania rclone dest-path, katalog w którym przechowywane są aktualne dane backup
    RcloneStorageArchivePath = ""           # katalog storage archive w którym są przechowywane dane sesji backup, format destination_system:destination_storage
    RcloneStorageArchiveSessionPath = ""    # parametr wywołania rclone backup-path, katalog storage archive dla tej sesji
}

# Wczytuje i waliduje konfigurację backupu, inicjalizuje raportowanie mailowe
function ProcessParamOrIssue {

    Write-Log -LogLine ("Start backup $($ConfigFileInfo.BaseName)"+": $DTSTR"+"_$PID") -WriteToMail:$true -MailSegment:"Header" -WriteToHost:$true

    # Versions
    Write-Log -LogLine ("Script $($Script.BaseName) Version: >$ScriptVersion<") -WriteToHost:$false
    Write-Log -LogLine ("Module BT.Common Version: >$((Get-Module BT.Common).Version.ToString())<") -WriteToHost:$false
    Write-Log -LogLine ("Module PSToml Version: >$((Get-Module PSToml).Version.ToString())<") -WriteToHost:$false

    # User and current directory information
    Write-Log -LogLine ("Env.User: >$($env:USERNAME)<") -WriteToHost:$false
    Write-Log -LogLine ("Env.CD: >$((Get-Location).Path)<") -WriteToHost:$false

    # Context
    Write-Log -LogLine ("Ctx.ConfigFilePath: >$ConfigFilePath<") -WriteToHost:$false
    Write-Log -LogLine ("Ctx.LogDir: >$($BTCommon.LogDir)<") -WriteToHost:$false
    Write-Log -LogLine ("Ctx.ValidateOnly: >$ValidateOnly<") -WriteToHost:$false
    Write-Log -LogLine ("Ctx.DryRun: >$DryRun<") -WriteToHost:$false
    Write-Log -LogLine ("Ctx.NoMail: >$NoMail<") -WriteToHost:$false
    Write-Log -LogLine ("Ctx.FromPlan: >$($FromPlan)<") -WriteToHost:$false
    Write-Log -LogLine ("Ctx.NoPause: >$($BTCommon.NoPause)<") -WriteToHost:$false
    Write-Log -LogLine ("Ctx.DebugMode: >$($BTCommon.DebugMode)<") -WriteToHost:$false

    # Wczytuje parametry konfiguracyjne z pliku ConfigFile w formacie TOML
    try {
        $SessionConfig.ConfigFileContent = ConvertFrom-Toml (Get-Content -Encoding UTF8 $ConfigFilePath -Raw)
    } catch {
        $ExitResult_local=$BTExit.ConfigFileRead
        Write-LogError -LogMessage ("Read content ConfigFilePath >$ConfigFilePath<") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$_ `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    # Wyświetla zawartość odczytanego pliku ConfigFile w formacie TOML
    $TomlCount = 0
    try {
        (ConvertTo-Toml -Depth 3 -InputObject $SessionConfig.ConfigFileContent) -split "`r?`n" | ForEach-Object {
            if (-not [string]::IsNullOrWhiteSpace($_)) {
                Write-Log -LogLine ("ConfigFileContent: $_") -WriteToHost:$false -DebugLevel:$true
                $TomlCount++
            }
        }
    }
    catch {
        $ExitResult_local=$BTExit.ConfigFileShow
        Write-LogError -LogMessage ("Show content ConfigFilePath >$ConfigFilePath<") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$_ `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }
    Write-Log -LogLine ("ConfigFileContent.count: >$TomlCount<") -WriteToHost:$false -DebugLevel:$true

    ### Waliduje ConfigFileContent, ustawia parametry BackupCoreConfig, BTCommon oraz SessionConfig

    # bt-backup.backup_name, musi istnieć, być stringiem i nie może być pusty
    $BackupName = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$BackupName) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'bt-backup' -KeyName 'backup_name' -Required)) {
        return $rc
    }
    $BackupCoreConfig.backup_name = $BackupName

    # sprawdza czy backup_name podana w pliku konfiguracyjnym jest taka sama jak bazowa nazwa pliku konfiguracyjnego
    if ($BackupCoreConfig.backup_name -ne $($ConfigFileInfo.BaseName)) {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("BackupCoreConfig.backup_name >"+$BackupCoreConfig.backup_name+"< not equal ConfigFileInfo.BaseName >"+$($ConfigFileInfo.BaseName)+"<") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    # sprawdza czy backup_name podana w pliku konfiguracyjnym jest taka sama jak nazwa katalogu w którym jest plik konfiguracyjny
    if ($BackupCoreConfig.backup_name -ne $($ConfigFileInfo.BaseDir)) {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("BackupCoreConfig.backup_name >"+$BackupCoreConfig.backup_name+"< not equal ConfigFileInfo.BaseDir >"+$($ConfigFileInfo.BaseDir)+"<") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    # bt-backup.backup_data, musi istnieć, być stringiem i nie może być pusty
    $BackupData = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$BackupData) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'bt-backup' -KeyName 'backup_data' -Required)) {
        return $rc
    }
    $BackupCoreConfig.backup_data = $BackupData

    # sprawdza czy backup_data podany w pliku konfiguracyjnym istnieje
    try {
        $BackupCoreConfig.backup_data_expanded = [System.Environment]::ExpandEnvironmentVariables($BackupCoreConfig.backup_data)
        Write-Log -LogLine ("BackupCoreConfig.backup_data_expanded: >"+($BackupCoreConfig.backup_data_expanded)+"<") -WriteToHost:$false -DebugLevel:$true
        $BackupCoreConfig.BackupDataPath = Get-Item $BackupCoreConfig.backup_data_expanded -ErrorAction Stop
    } catch {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("Check BackupCoreConfig.backup_data_expanded >"+$BackupCoreConfig.backup_data_expanded+"<") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$_ `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }
    Write-Log -LogLine ("BackupCoreConfig.BackupDataPath: >"+($BackupCoreConfig.BackupDataPath)+"<") -WriteToHost:$false

    # sprawdza czy backup_data podany w pliku konfiguracyjnym jest katalogiem
    if (-not $BackupCoreConfig.BackupDataPath.PSIsContainer) {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("BackupCoreConfig.backup_data_expanded >"+$BackupCoreConfig.backup_data_expanded+"< is not a directory.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    # sprawdza czy backup_data podany w pliku konfiguracyjnym jest taki sam jak ścieżka do katalogu nadrzędnego w którym jest plik konfiguracyjny
    if ($BackupCoreConfig.BackupDataPath.FullName.ToLowerInvariant() -ne $ConfigFileInfo.ParentDir.ToLowerInvariant()) {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("BackupCoreConfig.backup_data_expanded >"+$BackupCoreConfig.backup_data_expanded+"< not equal ConfigFileInfo.ParentDir >"+$($ConfigFileInfo.ParentDir)+"<") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    # katalog tymczasowy temp_path oraz wartość parametru wywołania rclone temp-dir, cache-dir
    $BTCommon.TempDir = ""
    $TempPath = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$TempPath) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'runtime' -KeyName 'temp_path' -DefaultValue $env:TEMP)) {
        return $rc
    }

    # czy istnieje temp_path ($BTCommon.TempDir)
    try {
        $TempPathExpanded = [System.Environment]::ExpandEnvironmentVariables($TempPath)
        Write-Log -LogLine ("TempPathExpanded: >$TempPathExpanded<") -WriteToHost:$false -DebugLevel:$true
        $BTCommon.TempDir = Get-Item $TempPathExpanded -ErrorAction Stop
    } catch {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("Check TempPathExpanded >$TempPathExpanded<") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$_ `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    # sprawdza czy temp_path jest katalogiem ($BTCommon.TempDir)
    if (-not $BTCommon.TempDir.PSIsContainer) {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("TempPathExpanded >$TempPathExpanded< is not a directory.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }
    Write-Log -LogLine ("BTCommon.TempDir: >"+($BTCommon.TempDir)+"<") -WriteToHost:$false

    # ścieżka do katalogu lock_path
    $BTCommon.LockDir = ""
    $LockPath = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$LockPath) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'runtime' -KeyName 'lock_path' -DefaultValue $ConfigFileInfo.HomeDir)) {
        return $rc
    }

    # czy istnieje lock_path ($BTCommon.LockDir)
    try {
        $LockPathExpanded = [System.Environment]::ExpandEnvironmentVariables($LockPath)
        Write-Log -LogLine ("LockPathExpanded: >$LockPathExpanded<") -WriteToHost:$false -DebugLevel:$true
        $BTCommon.LockDir = Get-Item $LockPathExpanded -ErrorAction Stop
    } catch {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("Check LockPathExpanded >$LockPathExpanded<") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$_ `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    # sprawdza czy lock_path jest katalogiem ($BTCommon.LockDir)
    if (-not $BTCommon.LockDir.PSIsContainer) {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("LockPathExpanded >$LockPathExpanded< is not a directory.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }
    Write-Log -LogLine ("BTCommon.LockDir: >"+($BTCommon.LockDir)+"<") -WriteToHost:$false

    # tworzy pełną ścieżkę do pliku lock, sam lock będzie wykonywany później
    try {
        $BTCommon.SessionLockFile = Join-Path -Path $($BTCommon.LockDir) -ChildPath ("$default_lock_prefix"+"."+$($ConfigFileInfo.BaseName)+"."+$default_lock_extension)
    } catch {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("Unable to create session lock file name") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$_ `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }
    Write-Log -LogLine ("BTCommon.SessionLockFile: >"+($BTCommon.SessionLockFile)+"<") -WriteToHost:$false

    # Walidacja mail.mail_to, jeżeli istnieje, musi być stringiem
    $MailTo = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$MailTo) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'mail' -KeyName 'mail_to' -DefaultValue '' -AllowEmptyValue)) {
        return $rc
    }
    $MailToEnabled=$false
    # sprawdza mail_to
    if (-not ([string]::IsNullOrWhiteSpace($MailTo))) {
        # Adresy oddzielone ;
        $MailConfig.MailTo = $MailTo -split ';'
        # Usuwa puste wpisy i zbędne spacje
        $MailConfig.MailTo = $MailConfig.MailTo | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
        # Wyświeta adresy
        $AddressCount=0
        foreach ($Address in $MailConfig.MailTo) {
            $AddressCount += 1
            Write-Log -LogLine ("MailConfig.MailTo: >$Address<") -WriteToHost:$false -DebugLevel:$true
        }
        # Wyświeta liczbę adresów
        Write-Log -LogLine ("MailConfig.MailTo.Count: >"+$AddressCount+"<") -WriteToHost:$false
        if ($AddressCount -eq 0) {
            $ExitResult_local=$BTExit.MailRecipients
            Write-LogError -LogMessage "Config [mail] {mail_to} must contain at least one recipient." -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        # parametry mail To zainicjowany
        $MailToEnabled=$true
    }

    # Walidacja mail.mail_credentials, jeżeli istnieje, musi być stringiem
    $MailCredentialsPath = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$MailCredentialsPath) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'mail' -KeyName 'mail_credentials' -DefaultValue '' -AllowEmptyValue)) {
        return $rc
    }
    $MailCredentialsEnabled=$false
    # sprawdza mail_credentials
    if (-not ([string]::IsNullOrWhiteSpace($MailCredentialsPath))) {
        try {
            $MailCredentialsPath = [System.Environment]::ExpandEnvironmentVariables($MailCredentialsPath)
            $MailConfig.MailCredentialsFileData = Import-Clixml -Path $MailCredentialsPath
        } catch {
            $ExitResult_local=$BTExit.Param
            Write-LogError -LogMessage ("Load mail credentials file >$MailCredentialsPath<") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        Write-Log -LogLine ("MailCredentialsFile: >$MailCredentialsPath<") -WriteToHost:$false
        Write-Log -LogLine ("MailCredentialsData.From: >$($MailConfig.MailCredentialsFileData.From)<") -WriteToHost:$false -DebugLevel:$true
        Write-Log -LogLine ("MailCredentialsData.smtpServer: >$($MailConfig.MailCredentialsFileData.smtpServer)<") -WriteToHost:$false -DebugLevel:$true
        Write-Log -LogLine ("MailCredentialsData.Port: >$($MailConfig.MailCredentialsFileData.Port)<") -WriteToHost:$false -DebugLevel:$true
        Write-Log -LogLine ("MailCredentialsData.useSSL: >$($MailConfig.MailCredentialsFileData.useSSL)<") -WriteToHost:$false -DebugLevel:$true
        # parametry mail Credentials zainicjowany
        $MailCredentialsEnabled=$true
    }

    # ustawia SendMail
    if ($MailToEnabled -and $MailCredentialsEnabled) {
        $MailConfig.SendMail=$true
    }
    Write-Log -LogLine ("MailConfig.SendMail: >"+$MailConfig.SendMail+"<") -WriteToHost:$false

    # Walidacja mail.mail_attach_log, jeżeli istnieje, musi być booleanem
    $MailAttachLog = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$MailAttachLog) -ValueType Boolean `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'mail' -KeyName 'mail_attach_log' -DefaultValue $false)) {
        return $rc
    }

    # ustawia AttachLog
    $MailConfig.AttachLog = $MailAttachLog
    Write-Log -LogLine ("MailConfig.AttachLog: >"+$MailConfig.AttachLog+"<") -WriteToHost:$false

    return $null    # wyjście z funkcji ProcessParamOrIssue, kod wyjścia $null oznacza brak błędów
}

# Waliduje konfigurację i parametry wywołania rclone
function ProcessParamRcloneOrIssue {

    # Walidacja source.source_system, jeżeli istnieje, musi być stringiem
    $SourceSystem = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$SourceSystem) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'source' -KeyName 'source_system' -DefaultValue '' -AllowEmptyValue)) {
        return $rc
    }

    # Walidacja source.source_path, jeżeli istnieje, musi być stringiem
    $SourcePath = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$SourcePath) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'source' -KeyName 'source_path' -DefaultValue '' -AllowEmptyValue)) {
        return $rc
    }

    # Walidacja source.source_filter, jeżeli istnieje, musi być booleanem
    $SourceFilter = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$SourceFilter) -ValueType Boolean `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'source' -KeyName 'source_filter' -DefaultValue $false)) {
        return $rc
    }

    # Walidacja source.source_renames, jeżeli istnieje, musi być booleanem
    $SourceRenames = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$SourceRenames) -ValueType Boolean `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'source' -KeyName 'source_renames' -DefaultValue $false)) {
        return $rc
    }

    # Walidacja source.source_iphotos, jeżeli istnieje, musi być booleanem
    $SourceIphotos = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$SourceIphotos) -ValueType Boolean `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'source' -KeyName 'source_iphotos' -DefaultValue $false)) {
        return $rc
    }

    # parametr wywołania rclone source-path, RcloneSourcePath budowany z source_system i source_path
    $SessionConfig.RcloneSourcePath = ""
    # source_system i source_path nie moga być jednocześnie puste
    if (-not ([string]::IsNullOrWhiteSpace($SourceSystem))) {
        $SessionConfig.RcloneSourcePath = $SourceSystem+":"
    }
    if (-not ([string]::IsNullOrWhiteSpace($SourcePath))) {
        $SourcePathExpanded = [System.Environment]::ExpandEnvironmentVariables($SourcePath)
        Write-Log -LogLine "SourcePathExpanded: >$SourcePathExpanded<" -WriteToHost:$false -DebugLevel:$true
        $SessionConfig.RcloneSourcePath = $SessionConfig.RcloneSourcePath+$SourcePathExpanded
    }
    if ($SessionConfig.RcloneSourcePath -eq "") {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage "Config [source] {source_system} and {source_path} are empty." -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }
    Write-Log -LogLine ("SessionConfig.RcloneSourcePath: >"+($SessionConfig.RcloneSourcePath)+"<") -WriteToHost:$false

    # parametr wywołania rclone filter-from
    $SessionConfig.RcloneFilterFile = ""
    # jeżeli source_filter jest włączone (true)
    if ($SourceFilter) {
        # Sprawdzenie istnienia pliku source_filter
        try {
            $SessionConfig.RcloneFilterFile = Get-Item (Join-Path -Path $($ConfigFileInfo.HomeDir) -ChildPath (($($ConfigFileInfo.BaseName))+"."+$default_filter_extension)) -ErrorAction Stop
        } catch {
            $ExitResult_local=$BTExit.Param
            Write-LogError -LogMessage "Config [source] {source_filter} is set to true, checking the filter file" -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        # sprawdza czy RcloneFilterFile jest plikiem (a nie katalogiem)
        if ($SessionConfig.RcloneFilterFile.PSIsContainer) {
            $ExitResult_local=$BTExit.Param
            Write-LogError -LogMessage ("SessionConfig.RcloneFilterFile >"+($SessionConfig.RcloneFilterFile)+"< points to a directory, not a file.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
    }
    Write-Log -LogLine ("SessionConfig.RcloneFilterFile: >"+($SessionConfig.RcloneFilterFile)+"<") -WriteToHost:$false

    # parametr wywołania rclone track-renames
    $SessionConfig.RcloneTrackRenames = $SourceRenames
    Write-Log -LogLine ("SessionConfig.RcloneTrackRenames: >"+($SessionConfig.RcloneTrackRenames)+"<") -WriteToHost:$false

    # parametr wywołania rclone iclouddrive-service photos
    $SessionConfig.RcloneServiceiphotos = $SourceIphotos
    Write-Log -LogLine ("SessionConfig.RcloneServiceiphotos: >"+($SessionConfig.RcloneServiceiphotos)+"<") -WriteToHost:$false

    # Walidacja destination.destination_system, jeżeli istnieje, musi być stringiem
    $DestinationSystem = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$DestinationSystem) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'destination' -KeyName 'destination_system' -DefaultValue '' -AllowEmptyValue)) {
        return $rc
    }

    # Walidacja destination.destination_storage, jeżeli istnieje, musi być stringiem
    $DestinationStorage = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$DestinationStorage) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'destination' -KeyName 'destination_storage' -DefaultValue '' -AllowEmptyValue)) {
        return $rc
    }

    # Walidacja destination.destination_posix, jeżeli istnieje, musi być booleanem
    $DestinationPosix = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$DestinationPosix) -ValueType Boolean `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'destination' -KeyName 'destination_posix' -DefaultValue $true)) {
        return $rc
    }

    # Walidacja destination.destination_fc, jeżeli istnieje, musi być booleanem
    $DestinationFC = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$DestinationFC) -ValueType Boolean `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'destination' -KeyName 'destination_fc' -DefaultValue $true)) {
        return $rc
    }

    # Walidacja destination.destination_cesd, jeżeli istnieje, musi być booleanem
    $DestinationCESD = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$DestinationCESD) -ValueType Boolean `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'destination' -KeyName 'destination_cesd' -DefaultValue $true)) {
        return $rc
    }

    # Walidacja destination.destination_de, jeżeli istnieje, musi być booleanem
    $DestinationDE = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$DestinationDE) -ValueType Boolean `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'destination' -KeyName 'destination_de' -DefaultValue $true)) {
        return $rc
    }

    # RcloneStoragePath budowany z destination_system i destination_storage
    # informacja: parametry wywołania rclone dest-path oraz backup-path są ustawiane później w ProcessRcloneStorageOrIssue
    $SessionConfig.RcloneStoragePath = ""
    $SessionConfig.RcloneStorageLocal = $true   # domyślnie przyjmujemy, że storage jest lokalny
    $SessionConfig.RcloneStoragePOSIX = $false  # lokalny storage nie używa formatu POSIX
    if (-not ([string]::IsNullOrWhiteSpace($DestinationSystem))) {
        $SessionConfig.RcloneStoragePath = $DestinationSystem+":"
        $SessionConfig.RcloneStorageLocal = $false  # jeżeli podano destination_system to storage nie jest lokalny
        $SessionConfig.RcloneStoragePOSIX = $DestinationPosix
    }
    if (-not ([string]::IsNullOrWhiteSpace($DestinationStorage))) {
        $DestinationStorageExpanded = [System.Environment]::ExpandEnvironmentVariables($DestinationStorage)
        Write-Log -LogLine "DestinationStorageExpanded: >$DestinationStorageExpanded<" -WriteToHost:$false -DebugLevel:$true
        $SessionConfig.RcloneStoragePath = $SessionConfig.RcloneStoragePath+$DestinationStorageExpanded
    }
    # jak nie podano destination_system ani destination_storage, przyjmujemy lokalny BackupDataPath
    if ($SessionConfig.RcloneStoragePath -eq "") {
        $SessionConfig.RcloneStoragePath = $BackupCoreConfig.BackupDataPath     # przyjmujemy lokalny $BackupCoreConfig.BackupDataPath
    }
    Write-Log -LogLine ("SessionConfig.RcloneStoragePath: >"+($SessionConfig.RcloneStoragePath)+"<") -WriteToHost:$false
    Write-Log -LogLine ("SessionConfig.RcloneStorageLocal: >"+($SessionConfig.RcloneStorageLocal)+"<") -WriteToHost:$false
    Write-Log -LogLine ("SessionConfig.RcloneStoragePOSIX: >"+($SessionConfig.RcloneStoragePOSIX)+"<") -WriteToHost:$false

    # parametr wywołania rclone, fix-case
    $SessionConfig.RcloneStorageFC = $DestinationFC
    Write-Log -LogLine ("SessionConfig.RcloneStorageFC: >"+($SessionConfig.RcloneStorageFC)+"<") -WriteToHost:$false

    # parametr wywołania rclone, create-empty-src-dirs
    $SessionConfig.RcloneStorageCESD = $DestinationCESD
    Write-Log -LogLine ("SessionConfig.RcloneStorageCESD: >"+($SessionConfig.RcloneStorageCESD)+"<") -WriteToHost:$false

    # parametr wywołania rclone, delete-excluded
    $SessionConfig.RcloneStorageDE = $DestinationDE
    Write-Log -LogLine ("SessionConfig.RcloneStorageDE: >"+($SessionConfig.RcloneStorageDE)+"<") -WriteToHost:$false

    # parametr wywołania rclone, log-file
    $SessionConfig.RcloneLogFile = Join-Path -Path $BTCommon.LogDir -ChildPath ($default_rclone_log_prefix+"_"+$($ConfigFileInfo.BaseName)+"_$DTSTR"+"_$PID"+"."+$default_rclone_log_extension)
    Write-Log -LogLine ("SessionConfig.RcloneLogFile: >"+($SessionConfig.RcloneLogFile)+"<") -WriteToHost:$false

    # Sprawdza czy plik log rclone nie jest taki sam jak log skryptu
    if (($SessionConfig.RcloneLogFile) -eq ($BTCommon.LogFile)) {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("SessionConfig.RcloneLogFile: >"+($SessionConfig.RcloneLogFile)+"< same as BTCommon.LogFile: >"+($($BTCommon.LogFile))+"<.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    # Walidacja rclone.rclone_prog, jeżeli istnieje, musi być stringiem
    $RcloneProg = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$RcloneProg) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'rclone' -KeyName 'rclone_prog' -DefaultValue "$PSScriptRoot\Utilities\Rclone\rclone.exe")) {
        return $rc
    }

    # Walidacja rclone.rclone_config, jeżeli istnieje, musi być stringiem
    $RcloneConfig = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$RcloneConfig) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'rclone' -KeyName 'rclone_config' -DefaultValue '' -AllowEmptyValue)) {
        return $rc
    }

    # Walidacja rclone.rclone_credentials, jeżeli istnieje, musi być stringiem
    $RcloneCredentials = $null
    if ($null -ne ($rc = Read-ConfigValue -ValueOutput ([ref]$RcloneCredentials) -ValueType String `
            -ConfigFileContent $SessionConfig.ConfigFileContent -TableName 'rclone' -KeyName 'rclone_credentials' -DefaultValue '' -AllowEmptyValue)) {
        return $rc
    }

    #  program rclone
    $SessionConfig.RcloneProgPath = ""
    # czy istnieje rclone_prog
    try {
        $RcloneProg = [System.Environment]::ExpandEnvironmentVariables($RcloneProg)
        Write-Log -LogLine "RcloneProgExpanded: >$RcloneProg<" -WriteToHost:$false -DebugLevel:$true
        $SessionConfig.RcloneProgPath = Get-Item $RcloneProg -ErrorAction Stop
    } catch {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage "Check rclone program path >$RcloneProg<" -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$_ `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    # sprawdza czy RcloneProgPath jest plikiem
    if ($SessionConfig.RcloneProgPath.PSIsContainer) {
        $ExitResult_local=$BTExit.Param
        Write-LogError -LogMessage ("SessionConfig.RcloneProgPath >"+($SessionConfig.RcloneProgPath)+"< points to a directory, not a file.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }
    Write-Log -LogLine ("SessionConfig.RcloneProgPath: >"+($SessionConfig.RcloneProgPath)+"<") -WriteToHost:$false

    #  parametr wywołania rclone config
    $SessionConfig.RcloneConfigFile = ""
    # jeżeli podane rclone_config
    if (-not ([string]::IsNullOrWhiteSpace($RcloneConfig))) {
        # czy istnieje rclone_config
        try {
            $RcloneConfig = [System.Environment]::ExpandEnvironmentVariables($RcloneConfig)
            Write-Log -LogLine "RcloneConfigExpanded: >$RcloneConfig<" -WriteToHost:$false -DebugLevel:$true
            $SessionConfig.RcloneConfigFile = Get-Item $RcloneConfig -ErrorAction Stop
        } catch {
            $ExitResult_local=$BTExit.Param
            Write-LogError -LogMessage "Check rclone config path >$RcloneConfig<" -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        # sprawdza czy RcloneConfigFile jest plikiem
        if ($SessionConfig.RcloneConfigFile.PSIsContainer) {
            $ExitResult_local=$BTExit.Param
            Write-LogError -LogMessage ("SessionConfig.RcloneConfigFile >"+($SessionConfig.RcloneConfigFile)+"< points to a directory, not a file.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
    }
    Write-Log -LogLine ("SessionConfig.RcloneConfigFile: >"+($SessionConfig.RcloneConfigFile)+"<") -WriteToHost:$false

    # credentials rclone
    $SessionConfig.RcloneConfigPassword = $false
    $SessionConfig.RcloneConfigPlainTextPassword = ""
    # jeżeli podane rclone_credentials
    if (-not ([string]::IsNullOrWhiteSpace($RcloneCredentials))) {
        try {
            $RcloneCredentials = [System.Environment]::ExpandEnvironmentVariables($RcloneCredentials)
            Write-Log -LogLine "RcloneCredentialsExpanded: >$RcloneCredentials<" -WriteToHost:$false -DebugLevel:$true
            $RcloneConfigCredentialsFileData = Import-Clixml -Path $RcloneCredentials
        } catch {
            $ExitResult_local=$BTExit.Param
            Write-LogError -LogMessage "Load rclone credentials from >$RcloneCredentials<" -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        Write-Log -LogLine ("RcloneConfigCredentialsFileData.File: >$($RcloneConfigCredentialsFileData.File)<") -WriteToHost:$false -DebugLevel:$true

        # Get rclone config file password
        try {
            # konwersja blob na SecureString
            $RcloneConfigSecurePassword = ConvertTo-SecureString $($RcloneConfigCredentialsFileData.Password) -ErrorAction Stop

            # Konwersja SecureString do PlainText
            $SessionConfig.RcloneConfigPlainTextPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto(
                [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($RcloneConfigSecurePassword)
            )
            $SessionConfig.RcloneConfigPassword = $true

        } catch {
            $ExitResult_local=$BTExit.DecodePassword
            Write-LogError -LogMessage ("Get Rclone Config Password") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
    }
    Write-Log -LogLine ("SessionConfig.RcloneConfigPassword: >"+($SessionConfig.RcloneConfigPassword)+"<") -WriteToHost:$false

    return $null    # wyjście z funkcji ProcessParamRcloneOrIssue, kod wyjścia $null oznacza brak błędów
}

# Odczytuje wersję rclone
function ProcessRcloneVersionOrIssue {

    # Buduje argumenty wywołania rclone version
    $RcloneCommandArgs = @()
    $RcloneCommandArgs += "--version"

    $RcloneCommandArgs | ForEach-Object { Write-Log -LogLine ("RcloneCommandArgs: $_") -WriteToHost:$false -DebugLevel:$true }

    Write-Log -LogLine ("Execute rclone: $RcloneCommandArgs") -WriteToHost:$false

    # execute rclone
    $RcloneOutput = @()
    try {
        & "$($SessionConfig.RcloneProgPath)" @RcloneCommandArgs 2>&1 | ForEach-Object {
            $RcloneOutput += $_
        }
    } catch {
            if ($RcloneOutput.Count -gt 0) {
                $RcloneOutput | ForEach-Object {
                    Write-Log -LogLine ("RcloneOutput "+$(if ($_ -is [System.Management.Automation.ErrorRecord]) { "stderr:" } else { "stdout:" })+" $_") -WriteToHost:$false -DebugLevel:$true
                }
            } else {
                    Write-Log -LogLine ("RcloneOutput is empty") -WriteToHost:$false -DebugLevel:$true
            }

            $ExitResult_local=$ScriptExit.RcloneVersion
            Write-LogError -LogMessage ("Execute rclone") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
    }    

    if ($RcloneOutput.Count -gt 0) {
        $RcloneOutput | ForEach-Object {
            Write-Log -LogLine ("RcloneOutput "+$(if ($_ -is [System.Management.Automation.ErrorRecord]) { "stderr:" } else { "stdout:" })+" $_") -WriteToHost:$false -DebugLevel:$true
        }
    } else {
            Write-Log -LogLine ("RcloneOutput is empty") -WriteToHost:$false -DebugLevel:$true
    }

    if ($LASTEXITCODE -ne 0) {
        $ExitResult_local=$ScriptExit.RcloneVersion
        Write-LogError -LogMessage ("Execute rclone: $LASTEXITCODE") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    if ($RcloneOutput.Count -eq 0) {
        $ExitResult_local=$ScriptExit.RcloneVersion
        Write-LogError -LogMessage ("RcloneOutput is empty.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    } else {
        $FirstLine = $RcloneOutput | Select-Object -First 1
        if (-not ($FirstLine -match '^rclone v(.*)')) {
            $ExitResult_local=$ScriptExit.RcloneVersion
            Write-LogError -LogMessage ("Rclone version not recognized: $FirstLine") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        } else {
            # wyodrębnij wszystko po wzorcu
            $RcloneVersion = $Matches[1].Trim()
            Write-Log -LogLine ("Rclone version: >$RcloneVersion<") -WriteToHost:$false
        }
    }

     return $null   # wyjście z funkcji ProcessRcloneVersionOrIssue, kod wyjścia $null oznacza brak błędów
}

# Pobiera pełną listę plików oraz katalogów przez rclone,
# zwraca listę plików i katalogów zdalnego źródła w formacie JSON,
# w przypadku gdy ścieżka nie istnieje pozostawia $JsonOutput jako $null
function ProcessRcloneListingOrIssue {
    param(
        [string]$RclonePath,
        [Nullable[int]]$MaxDepth = $null,
        [ref]$JsonOutput
    )

    # Buduje argumenty wywołania rclone listing
    $RcloneCommandArgs = @()

    $RcloneCommandArgs += "lsjson"
    if ($RclonePath.EndsWith('\')) {
        $RcloneCommandArgs += "$RclonePath"+'\'
    } else { 
        $RcloneCommandArgs += "$RclonePath"
    }
    $RcloneCommandArgs += "--ask-password=false"
    if (($SessionConfig.RcloneConfigFile) -ne "") {
        $RcloneCommandArgs += "--config"
        $RcloneCommandArgs += "$($SessionConfig.RcloneConfigFile)"
    }
    if (($BTCommon.TempDir) -ne "") {
        $RcloneCommandArgs += "--temp-dir"
        $RcloneCommandArgs += "$($BTCommon.TempDir)"
        $RcloneCommandArgs += "--cache-dir"
        $RcloneCommandArgs += "$($BTCommon.TempDir)"
    }
    $RcloneCommandArgs += "-R"
    if ($null -ne $MaxDepth) {
        $RcloneCommandArgs += "--max-depth"
        $RcloneCommandArgs += "$MaxDepth"
    }

    $RcloneCommandArgs | ForEach-Object { Write-Log -LogLine ("RcloneCommandArgs: $_") -WriteToHost:$false -DebugLevel:$true }

    Write-Log -LogLine ("Execute rclone: $RcloneCommandArgs") -WriteToHost:$false

    # ustawia hasło do rclone config
    if ($SessionConfig.RcloneConfigPassword) {
        $env:RCLONE_CONFIG_PASS = $SessionConfig.RcloneConfigPlainTextPassword
    } else {
        $env:RCLONE_CONFIG_PASS = ""
    }

    # execute rclone
    $RcloneOutput = @()
    try {
        # tymczasowo ustawia ErrorActionPreference na 'Continue' dla obsługi przypadku gdy ścieżka nie istnieje (rclone kod wyjścia 3)
        $PreviousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & "$($SessionConfig.RcloneProgPath)" @RcloneCommandArgs 2>&1 | ForEach-Object {
            $RcloneOutput += $_
        }
    } catch {
            if ($RcloneOutput.Count -gt 0) {
                $RcloneOutput | ForEach-Object {
                    Write-Log -LogLine ("RcloneOutput "+$(if ($_ -is [System.Management.Automation.ErrorRecord]) { "stderr:" } else { "stdout:" })+" $_") -WriteToHost:$false -DebugLevel:$true
                }
            } else {
                    Write-Log -LogLine ("RcloneOutput is empty") -WriteToHost:$false -DebugLevel:$true
            }

            $ExitResult_local=$ScriptExit.RcloneListing
            Write-LogError -LogMessage ("Execute rclone") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
    } finally {
        # przywraca poprzednią wartość ErrorActionPreference
        $ErrorActionPreference = $PreviousErrorActionPreference
        # czyści hasło do rclone config
        $env:RCLONE_CONFIG_PASS = ""
    }    

    # obsługuje specyficzny błąd rclone, gdy ścieżka nie istnieje (kod wyjścia 3)
    if ($LASTEXITCODE -eq 3) {
            Write-Log -LogLine ("Rclone listing exit code 3: path >$RclonePath< not found.") -WriteToHost:$false -DebugLevel:$true
            return $null
    }

    if ($RcloneOutput.Count -gt 0) {
        $RcloneOutput | ForEach-Object {
            Write-Log -LogLine ("RcloneOutput "+$(if ($_ -is [System.Management.Automation.ErrorRecord]) { "stderr:" } else { "stdout:" })+" $_") -WriteToHost:$false -DebugLevel:$true
        }
    } else {
            Write-Log -LogLine ("RcloneOutput is empty") -WriteToHost:$false -DebugLevel:$true
    }

    if ($LASTEXITCODE -ne 0) {
        $ExitResult_local=$ScriptExit.RcloneListing
        Write-LogError -LogMessage ("Execute rclone: $LASTEXITCODE") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    if ($RcloneOutput.Count -eq 0) {
        $ExitResult_local=$ScriptExit.RcloneListing
        Write-LogError -LogMessage ("RcloneOutput is empty.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    } else {
        try {
            $JsonOutputValue = ($RcloneOutput | ForEach-Object { $_.ToString() }) -join "`n"
            $JsonOutput.Value = ConvertFrom-Json -InputObject $JsonOutputValue -ErrorAction Stop
        } catch {
            # handle invalid JSON
            $ExitResult_local=$ScriptExit.RcloneListing
            Write-LogError -LogMessage ("Invalid JSON in Rclone output.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
    }

     return $null   # wyjście z funkcji ProcessRcloneListingOrIssue, kod wyjścia $null oznacza brak błędów
}

# Sprawdza storage przez rclone
# parametry wywołania rclone dest-path oraz backup-path
function ProcessRcloneStorageOrIssue {

    # Czy Storage jest lokalny
    if ($SessionConfig.RcloneStorageLocal) {

        # sprawdza czy istnieje katalog RcloneStoragePath, ustawia RcloneStoragePathOnLocal
        try {
            $RcloneStoragePathOnLocal = Get-Item ($SessionConfig.RcloneStoragePath) -ErrorAction Stop
        } catch {
            $ExitResult_local=$ScriptExit.RcloneStorage
            Write-LogError -LogMessage ("Check RcloneStoragePath directory") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        # sprawdza czy RcloneStoragePathOnLocal jest katalogiem
        if (-not $RcloneStoragePathOnLocal.PSIsContainer) {
            $ExitResult_local=$ScriptExit.RcloneStorage
            Write-LogError -LogMessage ("RcloneStoragePathOnLocal >"+($RcloneStoragePathOnLocal)+"< is not a directory.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        Write-Log -LogLine ("SessionConfig.RcloneStoragePathOnLocal: >"+($RcloneStoragePathOnLocal)+"<") -WriteToHost:$false -DebugLevel:$true

        # sprawdza czy istnieje katalog RcloneStoragePath/backup_name, ustawia RcloneStorageHomePathOnLocal
        try {
            $RcloneStorageHomePathOnLocal = Get-Item ((Join-Path -Path $RcloneStoragePathOnLocal -ChildPath $($ConfigFileInfo.BaseName))) -ErrorAction Stop
        } catch {
            $ExitResult_local=$ScriptExit.RcloneStorage
            Write-LogError -LogMessage ("Check RcloneStorageHomePath directory") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        # sprawdza czy RcloneStorageHomePathOnLocal jest katalogiem
        if (-not $RcloneStorageHomePathOnLocal.PSIsContainer) {
            $ExitResult_local=$ScriptExit.RcloneStorage
            Write-LogError -LogMessage ("RcloneStorageHomePathOnLocal >"+($RcloneStorageHomePathOnLocal)+"< is not a directory.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        Write-Log -LogLine ("SessionConfig.RcloneStorageHomePathOnLocal: >"+($RcloneStorageHomePathOnLocal)+"<") -WriteToHost:$false -DebugLevel:$true

        # parametr wywołania rclone dest-path
        $SessionConfig.RcloneStorageCurrentPath = ""
        # sprawdza czy istnieje katalog current
        try {
            $SessionConfig.RcloneStorageCurrentPath = Get-Item (Join-Path -Path $($RcloneStorageHomePathOnLocal) -ChildPath $default_storage_current_dir) -ErrorAction Stop
        } catch {
            $ExitResult_local=$ScriptExit.RcloneStorage
            Write-LogError -LogMessage ("Check $default_storage_current_dir directory") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        # sprawdza czy RcloneStorageCurrentPath jest katalogiem
        if (-not $SessionConfig.RcloneStorageCurrentPath.PSIsContainer) {
            $ExitResult_local=$ScriptExit.RcloneStorage
            Write-LogError -LogMessage ("SessionConfig.RcloneStorageCurrentPath >"+($SessionConfig.RcloneStorageCurrentPath)+"< is not a directory.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        Write-Log -LogLine ("SessionConfig.RcloneStorageCurrentPath: >"+($SessionConfig.RcloneStorageCurrentPath)+"<") -WriteToHost:$false

        # sprawdza czy istnieje katalog archive, ustawia RcloneStorageArchivePath
        try {
            $SessionConfig.RcloneStorageArchivePath = Get-Item (Join-Path -Path $($RcloneStorageHomePathOnLocal) -ChildPath $default_storage_archive_dir) -ErrorAction Stop
        } catch {
            $ExitResult_local=$ScriptExit.RcloneStorage
            Write-LogError -LogMessage ("Check $default_storage_archive_dir directory") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        # sprawdza czy RcloneStorageArchivePath jest katalogiem
        if (-not $SessionConfig.RcloneStorageArchivePath.PSIsContainer) {
            $ExitResult_local=$ScriptExit.RcloneStorage
            Write-LogError -LogMessage ("SessionConfig.RcloneStorageArchivePath >"+($SessionConfig.RcloneStorageArchivePath)+"< is not a directory.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        Write-Log -LogLine ("SessionConfig.RcloneStorageArchivePath: >"+($SessionConfig.RcloneStorageArchivePath)+"<") -WriteToHost:$false

        # parametr wywołania rclone, backup-path
        $SessionConfig.RcloneStorageArchiveSessionPath = Join-Path -Path $SessionConfig.RcloneStorageArchivePath -ChildPath ("$default_storage_archive_prefix"+"_$DTSTR"+"_$PID")
        Write-Log -LogLine ("SessionConfig.RcloneStorageArchiveSessionPath: >"+($SessionConfig.RcloneStorageArchiveSessionPath)+"<") -WriteToHost:$false

    } else {
        # Dla storage który nie jest lokalny, sprawdza za pomocą rclone czy katalogi istnieją i ustawia odpowiednie ścieżki

        # czy ścieżki w systemie docelowym są w formacie POSIX (używają /)
        if ($SessionConfig.RcloneStoragePOSIX) {
            $SessionConfig.RcloneStorageCurrentPath = $SessionConfig.RcloneStoragePath.TrimEnd('/') + "/" + $($ConfigFileInfo.BaseName) + "/" + $default_storage_current_dir
            $SessionConfig.RcloneStorageArchivePath = $SessionConfig.RcloneStoragePath.TrimEnd('/') + "/" + $($ConfigFileInfo.BaseName) + "/" + $default_storage_archive_dir
            $SessionConfig.RcloneStorageArchiveSessionPath = $SessionConfig.RcloneStorageArchivePath.TrimEnd('/') + "/" + "$default_storage_archive_prefix"+"_$DTSTR"+"_$PID"
        } else {
            $SessionConfig.RcloneStorageCurrentPath = $SessionConfig.RcloneStoragePath.TrimEnd('\') + "\" + $($ConfigFileInfo.BaseName) + "\" + $default_storage_current_dir
            $SessionConfig.RcloneStorageArchivePath = $SessionConfig.RcloneStoragePath.TrimEnd('\') + "\" + $($ConfigFileInfo.BaseName) + "\" + $default_storage_archive_dir
            $SessionConfig.RcloneStorageArchiveSessionPath = $SessionConfig.RcloneStorageArchivePath.TrimEnd('\') + "\" + "$default_storage_archive_prefix"+"_$DTSTR"+"_$PID"
        }

        Write-Log -LogLine ("SessionConfig.RcloneStorageCurrentPath: >"+($SessionConfig.RcloneStorageCurrentPath)+"<") -WriteToHost:$false
        Write-Log -LogLine ("SessionConfig.RcloneStorageArchivePath: >"+($SessionConfig.RcloneStorageArchivePath)+"<") -WriteToHost:$false
        Write-Log -LogLine ("SessionConfig.RcloneStorageArchiveSessionPath: >"+($SessionConfig.RcloneStorageArchiveSessionPath)+"<") -WriteToHost:$false

        # sprawdza czy katalog w systemie docelowym istnieje za pomocą rclone
        $JsonOutput = $null
        if ($null -ne ($rc = ProcessRcloneListingOrIssue -RclonePath $SessionConfig.RcloneStoragePath -MaxDepth 2 -JsonOutput ([ref]$JsonOutput))) {
            return $rc
        }
        if ($null -eq $JsonOutput) {
                # jak katalog nie istnieje
                $ExitResult_local=$ScriptExit.RcloneStorage
                Write-LogError -LogMessage ("Check RcloneStoragePath >$($SessionConfig.RcloneStoragePath)< directory does not exist.") -CallStackFrame:(Get-PSCallStack)[0] `
                    -ErrorRecord:$null `
                    -ExitResult:$ExitResult_local `
                    -WriteToHost:$true
                return $ExitResult_local
        } else {
            $JsonEntries = @($JsonOutput)

            if ($SessionConfig.RcloneStoragePOSIX) {
                $ExpectedStorageHomePath = $($ConfigFileInfo.BaseName)
                $ExpectedStorageCurrentPath = $($ConfigFileInfo.BaseName) + "/" + $default_storage_current_dir
                $ExpectedStorageArchivePath = $($ConfigFileInfo.BaseName) + "/" + $default_storage_archive_dir
            }
            else {
                $ExpectedStorageHomePath = $($ConfigFileInfo.BaseName)
                $ExpectedStorageCurrentPath = $($ConfigFileInfo.BaseName) + "\" + $default_storage_current_dir
                $ExpectedStorageArchivePath = $($ConfigFileInfo.BaseName) + "\" + $default_storage_archive_dir
            }

            $FountStorageHomePath = $JsonEntries | Where-Object {
                (($_.Path -eq $ExpectedStorageHomePath) -and ($_.IsDir -eq $true))
            } | Select-Object -First 1
            if ($null -eq $FountStorageHomePath) {
                $ExitResult_local=$ScriptExit.RcloneStorage
                Write-LogError -LogMessage ("Check RcloneStoragePath >$($SessionConfig.RcloneStoragePath)< directory >$ExpectedStorageHomePath< does not exist.") -CallStackFrame:(Get-PSCallStack)[0] `
                    -ErrorRecord:$null `
                    -ExitResult:$ExitResult_local `
                    -WriteToHost:$true
                return $ExitResult_local
            }

            $FountStorageCurrentPath = $JsonEntries | Where-Object {
                (($_.Path -eq $ExpectedStorageCurrentPath) -and ($_.IsDir -eq $true))
            } | Select-Object -First 1
            if ($null -eq $FountStorageCurrentPath) {
                $ExitResult_local=$ScriptExit.RcloneStorage
                Write-LogError -LogMessage ("Check RcloneStoragePath >$($SessionConfig.RcloneStoragePath)< directory >$ExpectedStorageCurrentPath< does not exist.") -CallStackFrame:(Get-PSCallStack)[0] `
                    -ErrorRecord:$null `
                    -ExitResult:$ExitResult_local `
                    -WriteToHost:$true
                return $ExitResult_local
            }

            $FountStorageArchivePath = $JsonEntries | Where-Object {
                (($_.Path -eq $ExpectedStorageArchivePath) -and ($_.IsDir -eq $true))
            } | Select-Object -First 1
            if ($null -eq $FountStorageArchivePath) {
                $ExitResult_local=$ScriptExit.RcloneStorage
                Write-LogError -LogMessage ("Check RcloneStoragePath >$($SessionConfig.RcloneStoragePath)< directory >$ExpectedStorageArchivePath< does not exist.") -CallStackFrame:(Get-PSCallStack)[0] `
                    -ErrorRecord:$null `
                    -ExitResult:$ExitResult_local `
                    -WriteToHost:$true
                return $ExitResult_local
            }

        }
    }

    return $null    # wyjście z funkcji ProcessRcloneStorageOrIssue, kod wyjścia $null oznacza brak błędów
}

# Uruchamia synchronizację przez rclone
function ProcessRcloneSyncOrIssue {

    # Buduje argumenty wywołania rclone sync
    $RcloneCommandArgs = @()
    $RcloneCommandArgs += "sync"
    if ($SessionConfig.RcloneSourcePath.EndsWith('\')) {
        $RcloneCommandArgs += "$($SessionConfig.RcloneSourcePath)"+'\'
    } else { 
        $RcloneCommandArgs += "$($SessionConfig.RcloneSourcePath)"
    }
    $RcloneCommandArgs += "$($SessionConfig.RcloneStorageCurrentPath)"
    $RcloneCommandArgs += "--backup-dir"
    $RcloneCommandArgs += "$($SessionConfig.RcloneStorageArchiveSessionPath)"
    $RcloneCommandArgs += "--log-level"
    $RcloneCommandArgs += "INFO"
    $RcloneCommandArgs += "--log-file"
    $RcloneCommandArgs += "$($SessionConfig.RcloneLogFile)"
    $RcloneCommandArgs += "--ask-password=false"
    if (($SessionConfig.RcloneConfigFile) -ne "") {
        $RcloneCommandArgs += "--config"
        $RcloneCommandArgs += "$($SessionConfig.RcloneConfigFile)"
    }
    if (($SessionConfig.RcloneFilterFile) -ne "") {
        $RcloneCommandArgs += "--filter-from"
        $RcloneCommandArgs += "$($SessionConfig.RcloneFilterFile)"
    }
    if (($BTCommon.TempDir) -ne "") {
        $RcloneCommandArgs += "--temp-dir"
        $RcloneCommandArgs += "$($BTCommon.TempDir)"
        $RcloneCommandArgs += "--cache-dir"
        $RcloneCommandArgs += "$($BTCommon.TempDir)"
    }
    if ($SessionConfig.RcloneStorageFC) {
        $RcloneCommandArgs += "--fix-case"
    }
    if ($SessionConfig.RcloneStorageCESD) {
        $RcloneCommandArgs += "--create-empty-src-dirs"
    }
    if ($SessionConfig.RcloneStorageDE) {
        $RcloneCommandArgs += "--delete-excluded"
    }
    if ($SessionConfig.RcloneTrackRenames) {
        $RcloneCommandArgs += "--track-renames"
        $RcloneCommandArgs += "--track-renames-strategy"
        $RcloneCommandArgs += "hash"
    }
    if ($SessionConfig.RcloneServiceiphotos) {
        $RcloneCommandArgs += "--iclouddrive-service"
        $RcloneCommandArgs += "photos"
    }
    if ($DryRun) {
        $RcloneCommandArgs += "--dry-run"
    }

    $RcloneCommandArgs | ForEach-Object { Write-Log -LogLine ("RcloneCommandArgs: $_") -WriteToHost:$false -DebugLevel:$true }

    Write-Log -LogLine ("Execute rclone: $RcloneCommandArgs") -WriteToHost:$false

    # ustawia hasło do rclone config
    if ($SessionConfig.RcloneConfigPassword) {
        $env:RCLONE_CONFIG_PASS = $SessionConfig.RcloneConfigPlainTextPassword
    } else {
        $env:RCLONE_CONFIG_PASS = ""
    }

    # execute rclone
    $RcloneOutput = @()
    try {
        $SessionConfig.RcloneExecuted = $true

        & "$($SessionConfig.RcloneProgPath)" @RcloneCommandArgs 2>&1 | ForEach-Object {
            $RcloneOutput += $_
        }
    } catch {
            if ($RcloneOutput.Count -gt 0) {
                $RcloneOutput | ForEach-Object {
                    Write-Log -LogLine ("RcloneOutput "+$(if ($_ -is [System.Management.Automation.ErrorRecord]) { "stderr:" } else { "stdout:" })+" $_") -WriteToHost:$false -DebugLevel:$true
                }
            } else {
                    Write-Log -LogLine ("RcloneOutput is empty") -WriteToHost:$false -DebugLevel:$true
            }

            $ExitResult_local=$ScriptExit.RcloneSync
            Write-LogError -LogMessage ("Execute rclone") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
    } finally {
        # czyści hasło do rclone config
        $env:RCLONE_CONFIG_PASS = ""
    }

    if ($RcloneOutput.Count -gt 0) {
        $RcloneOutput | ForEach-Object {
            Write-Log -LogLine ("RcloneOutput "+$(if ($_ -is [System.Management.Automation.ErrorRecord]) { "stderr:" } else { "stdout:" })+" $_") -WriteToHost:$false -DebugLevel:$true
        }
    } else {
            Write-Log -LogLine ("RcloneOutput is empty") -WriteToHost:$false -DebugLevel:$true
    }

    if ($LASTEXITCODE -ne 0) {
        $ExitResult_local=$ScriptExit.RcloneSync
        Write-LogError -LogMessage ("Execute rclone: $LASTEXITCODE") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    $SessionConfig.RcloneExecutedSuccesfully = $true
    Write-Log -LogLine ("Rclone executeed successfully") -WriteToHost:$false

    return $null    # wyjście z funkcji ProcessRcloneSyncOrIssue, kod wyjścia $null oznacza brak błędów
}

# Zbiera statystyki archiwum po wykonaniu backupu, w tym liczbę plików, katalogów i całkowity rozmiar danych.
function ProcessStatsArchiveOrIssue {

    if ($SessionConfig.RcloneExecuted) {
        # Czy Storage jest lokalny
        if ($SessionConfig.RcloneStorageLocal) {

            # czy został utworzony katalog backup przez rclone
            if ( (-not ([string]::IsNullOrWhiteSpace($SessionConfig.RcloneStorageArchiveSessionPath))) -and (Test-Path $SessionConfig.RcloneStorageArchiveSessionPath) ) {
                try {
                    # Lista katalogów (z podkatalogami)
                    $Dirs = @(Get-ChildItem -Path $SessionConfig.RcloneStorageArchiveSessionPath -Directory -Recurse -Force -ErrorAction Stop)
                    # Liczba katalogów
                    $DirsCount = $Dirs.Count
                    # Lista plikiów (z podkatalogami)
                    $Files = @(Get-ChildItem -Path $SessionConfig.RcloneStorageArchiveSessionPath -File -Recurse -Force -ErrorAction Stop)
                    # Liczba plików
                    $FilesCount = $Files.Count
                    # Suma rozmiarów w bajtach
                    $TotalBytes = ($Files | Measure-Object -Property Length -Sum -ErrorAction Stop).Sum
                    # formatowanie totalBytes
                    $TotalBytesStr = Format-ByteSizeString -Bytes $TotalBytes
                    # podsumowanie
                    Write-Log -LogLine ("Archive: "+$FilesCount+" (files), "+$DirsCount+" (dirs), "+$TotalBytesStr) -WriteToMail:$true -MailSegment:"Body" -WriteToHost:$true
                } catch {
                    $ExitResult_local=$ScriptExit.StatsArchive
                    Write-LogError -LogMessage ("Analyze SessionConfig.RcloneStorageArchiveSessionPath >$($SessionConfig.RcloneStorageArchiveSessionPath)<") -CallStackFrame:(Get-PSCallStack)[0] `
                        -ErrorRecord:$_ `
                        -ExitResult:$ExitResult_local `
                        -WriteToHost:$true
                    return $ExitResult_local
                }
                $SummaryFlags.SummaryFlagArchived = "A"
            } else {
                Write-Log -LogLine ("Archive summary: There was nothing to archive") -WriteToMail:$true -MailSegment:"Body" -WriteToHost:$true
                $SummaryFlags.SummaryFlagArchived = "N"
            }
        } else {
            # Dla storage który nie jest lokalny, sprawdza za pomocą rclone czy katalogi istnieją i ustawia odpowiednie ścieżki

            # czy został utworzony katalog backup przez rclone
            $JsonOutput = $null
            if ($null -ne ($rc = ProcessRcloneListingOrIssue -RclonePath $SessionConfig.RcloneStorageArchiveSessionPath -JsonOutput ([ref]$JsonOutput))) {
                return $rc
            }
            if ($null -ne $JsonOutput) {
                try {
                    $JsonEntries = @($JsonOutput)
                    $Files = @($JsonEntries | Where-Object { $_.IsDir -eq $false })
                    $Directories = @($JsonEntries | Where-Object { $_.IsDir -eq $true })
                    $TotalBytes = [long]0
                    for ($i = 0; $i -lt $JsonEntries.Count; $i++) {
                        if ($JsonEntries[$i].IsDir -eq $false) {
                            $TotalBytes += $JsonEntries[$i].Size
                        }
                    }
                    $TotalBytesStr = Format-ByteSizeString -Bytes $TotalBytes
                    # podsumowanie
                    Write-Log -LogLine ("Archive: "+$Files.Count+" (files), "+$Directories.Count+" (dirs), "+$TotalBytesStr) -WriteToMail:$true -MailSegment:"Body" -WriteToHost:$true
                } catch {
                    $ExitResult_local=$ScriptExit.StatsArchive
                    Write-LogError -LogMessage ("Analyze SessionConfig.RcloneStorageArchiveSessionPath >$($SessionConfig.RcloneStorageArchiveSessionPath)<") -CallStackFrame:(Get-PSCallStack)[0] `
                        -ErrorRecord:$_ `
                        -ExitResult:$ExitResult_local `
                        -WriteToHost:$true
                    return $ExitResult_local
                }
                $SummaryFlags.SummaryFlagArchived = "A"
            } else {
                Write-Log -LogLine ("Archive summary: There was nothing to archive") -WriteToMail:$true -MailSegment:"Body" -WriteToHost:$true
                $SummaryFlags.SummaryFlagArchived = "N"
            }
        }
    }

    return $null    # wyjście z funkcji ProcessStatsArchiveOrIssue, kod wyjścia $null oznacza brak błędów
}

# Analizuje log rclone i tworzy podsumowanie operacji.
function ProcessStatsRcloneLogOrIssue {

    if ($SessionConfig.RcloneExecuted) {
        # czy został utworzony plik log przez rclone
        try {
            $SessionConfig.RcloneLogFilePath = Get-Item $SessionConfig.RcloneLogFile -ErrorAction Stop
        } catch {
            $ExitResult_local=$ScriptExit.StatsRcloneLog
            Write-LogError -LogMessage ("SessionConfig.RcloneLogFile >$($SessionConfig.RcloneLogFile)< not created.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        if (-not ($SessionConfig.RcloneExecutedSuccesfully)) {
            Write-Log -LogLine ("Skip analyze SessionConfig.RcloneLogFile") -WriteToHost:$false
        } else {
            try {
                $lines = @{}
                $max_lines = 12
                $pattern_transferred = "Transferred:.*ETA.*"
                $pattern_nothing = ".*INFO.*:.*There was nothing to transfer"
                $pattern_deleted = "Deleted:*"
                $pattern_renamed = "Renamed:*"
                $pattern_elapsed_time = "Elapsed time:*"

                $found_pattern_transferred_line_no = 0
                $found_pattern_nothing_line_no = 0
                $found_pattern_deleted_line_no = 0
                $found_pattern_renamed_line_no = 0

                # wczytuje linie zawierające statystykę z log
                Get-Content $SessionConfig.RcloneLogFilePath -Tail $max_lines -Encoding UTF8 -ErrorAction Stop | ForEach-Object {
                    if ([string]::IsNullOrWhiteSpace($_)) {
                        return
                    }
                    # usuwa podwójne spacje 
                    $lines[$lines.Count+1] = $_ -replace '\s{2,}', ' '
                }

                # sprawdza czy istnieje transferred, pattern_transferred
                Write-Log -LogLine ("Search pattern pattern_transferred") -WriteToHost:$false -DebugLevel:$true
                ($lines.count)..1 | ForEach-Object {
                    if ($found_pattern_transferred_line_no -eq 0) {
                        if ($lines[$_] -match $pattern_transferred) {
                            $found_pattern_transferred_line_no = $_
                        }
                        Write-Log -LogLine ("SessionConfig.RcloneLogFile.descending_line_no $_"+": "+$($lines[$_])) -WriteToHost:$false -DebugLevel:$true
                    }
                }
                Write-Log -LogLine ("SessionConfig.RcloneLogFile.pattern_transferred_line_no: $found_pattern_transferred_line_no") -WriteToHost:$false -DebugLevel:$true

                if ($found_pattern_transferred_line_no -eq 0) {
                    $ExitResult_local=$ScriptExit.StatsRcloneLog
                    Write-LogError -LogMessage ("Analyze SessionConfig.RcloneLogFile >$($SessionConfig.RcloneLogFile)<: Pattern >$pattern_transferred< not found.") -CallStackFrame:(Get-PSCallStack)[0] `
                        -ErrorRecord:$null `
                        -ExitResult:$ExitResult_local `
                        -WriteToHost:$true
                    return $ExitResult_local
                } else {
                    # sprawdza czy istnieje nothing to transfer, pattern_nothing
                    Write-Log -LogLine ("Search pattern pattern_nothing") -WriteToHost:$false -DebugLevel:$true
                    $line_no=$found_pattern_transferred_line_no
                    $max_depth = 4
                    $i = 1
                    while ( ($i -le $max_depth) -and (($line_no-$i) -gt 0) -and ($found_pattern_nothing_line_no -eq 0) ) {
                        Write-Log -LogLine ("SessionConfig.RcloneLogFile.descending_line_no "+($line_no-$i)+": "+$($lines[$line_no-$i])) -WriteToHost:$false -DebugLevel:$true
                        if ($lines[$line_no-$i] -match $pattern_nothing) { 
                            $found_pattern_nothing_line_no=$line_no-$i
                        } else {
                            $i += 1
                        }
                    }
                    Write-Log -LogLine ("SessionConfig.RcloneLogFile.pattern_nothing_line_no: $found_pattern_nothing_line_no") -WriteToHost:$false -DebugLevel:$true
                    # wyświetla podsumowanie nothing to transfer, wyświetla gdzy znalazł wzór
                    if ($found_pattern_nothing_line_no -gt 0) {
                        Write-Log -LogLine ("Transfer summary: There was nothing to transfer") -WriteToMail:$true -MailSegment:"Body" -WriteToHost:$true
                        $SummaryFlags.SummaryFlagTransferred = "N"
                    } else {
                        $SummaryFlags.SummaryFlagTransferred = "T"
                    }

                    # sprawdza czy istnieje deleted, pattern_deleted
                    Write-Log -LogLine ("Search pattern pattern_deleted") -WriteToHost:$false -DebugLevel:$true
                    ($lines.count)..$found_pattern_transferred_line_no | ForEach-Object {
                        if ($found_pattern_deleted_line_no -eq 0) {
                            if ($lines[$_] -match $pattern_deleted) {
                                $found_pattern_deleted_line_no = $_
                            }
                            Write-Log -LogLine ("SessionConfig.RcloneLogFile.descending_line_no $_"+": "+$($lines[$_])) -WriteToHost:$false -DebugLevel:$true
                        }
                    }
                    Write-Log -LogLine ("SessionConfig.RcloneLogFile.pattern_deleted_line_no: $found_pattern_deleted_line_no") -WriteToHost:$false -DebugLevel:$true
                    # wyświetla podsumowanie nothing to delete, wyświetla gdzy nie znalazł wzoru
                    if ($found_pattern_deleted_line_no -eq 0) {
                        Write-Log -LogLine ("Delete summary: There was nothing to delete") -WriteToMail:$true -MailSegment:"Body" -WriteToHost:$true
                        $SummaryFlags.SummaryFlagDeleted = "N"
                    } else {
                        $SummaryFlags.SummaryFlagDeleted = "D"
                    }

                    # sprawdza czy istnieje renamed, pattern_renamed
                    Write-Log -LogLine ("Search pattern pattern_renamed") -WriteToHost:$false -DebugLevel:$true
                    ($lines.count)..$found_pattern_transferred_line_no | ForEach-Object {
                        if ($found_pattern_renamed_line_no -eq 0) {
                            if ($lines[$_] -match $pattern_renamed) {
                                $found_pattern_renamed_line_no = $_
                            }
                            Write-Log -LogLine ("SessionConfig.RcloneLogFile.descending_line_no $_"+": "+$($lines[$_])) -WriteToHost:$false -DebugLevel:$true
                        }
                    }
                    Write-Log -LogLine ("SessionConfig.RcloneLogFile.pattern_renamed_line_no: $found_pattern_renamed_line_no") -WriteToHost:$false -DebugLevel:$true
                    # wyświetla podsumowanie nothing to rename, wyświetla gdzy nie znalazł wzoru
                    if ($found_pattern_renamed_line_no -eq 0) {
                        Write-Log -LogLine ("Rename summary: There was nothing to rename") -WriteToMail:$true -MailSegment:"Body" -WriteToHost:$true
                        $SummaryFlags.SummaryFlagRenamed = "N"
                    } else {
                        $SummaryFlags.SummaryFlagRenamed = "R"
                    }

                    # wyświetla podsumowanie transfer, linie z rclone log
                    $found_pattern_transferred_line_no..($lines.count) | ForEach-Object {
                        if ($lines[$_] -notmatch $pattern_elapsed_time) {
                            Write-Log -LogLine ($($lines[$_])) -WriteToMail:$true -MailSegment:"Body" -WriteToHost:$true
                        }
                    }
                }
            } catch {
                $ExitResult_local=$ScriptExit.StatsRcloneLog
                Write-LogError -LogMessage ("Analyze SessionConfig.RcloneLogFile >$($SessionConfig.RcloneLogFile)<") -CallStackFrame:(Get-PSCallStack)[0] `
                    -ErrorRecord:$_ `
                    -ExitResult:$ExitResult_local `
                    -WriteToHost:$true
                return $ExitResult_local
            }
        }
    }

    return $null    # wyjście z funkcji ProcessStatsRcloneLogOrIssue, kod wyjścia $null oznacza brak błędów
}

# Wysyła raport mailowy.
function ProcessMailOrIssue {

    if ( (-not ($MailConfig.SendMail)) -or ($NoMail) ) {
        Write-Log -LogLine ("Skip Send Mail") -WriteToHost:$false
    } else {

        $Escaped = ""
        $EscapedSummary = ""
        # wyświeta treść maila i napełnia Body
        for ($j = 0; $j -lt $BTCommon.MailBody.count; $j++) {
            Write-Log -LogLine ("BTCommon.MailBody.Line: >"+$($BTCommon.MailBody[$j].Segment)+"< >"+$($BTCommon.MailBody[$j].Line)+"<") -WriteToHost:$false -DebugLevel:$true
            if ($($BTCommon.MailBody[$j].Segment) -in @("Header","Body")) {
                $Escaped += [System.Net.WebUtility]::HtmlEncode($($BTCommon.MailBody[$j].Line))+ '<br>'
            } elseif ($($BTCommon.MailBody[$j].Segment) -in @("Summary")) {
                $EscapedSummary += [System.Net.WebUtility]::HtmlEncode($($BTCommon.MailBody[$j].Line))+ '<br>'
            }
        }

$body = @"
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml">
<head>
<meta charset="UTF-8">
<title>Raport</title>
<style>
    body {
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Arial, sans-serif;
        font-size: 10pt;
        color: #000000;
        text-align: left;
    }
    p, th, td {
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Arial, sans-serif;
        font-size: 10pt;
        color: #000000;
        text-align: left;
    }
    pre {
        margin: 0;
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Arial, sans-serif;
        font-size: 10pt;
        color: #000000;
        white-space: pre-wrap;
    }
</style>
</head>
<body style="margin:0; padding:8px; font-family:-apple-system, BlinkMacSystemFont, 'Segoe UI', Arial, sans-serif; font-size:10pt; color:#000000; line-height:normal;">
<pre>$Escaped</pre>
<pre><b>$EscapedSummary</b></pre>
</body>
</html>
"@

        # przygotowanie załącznika mail
        if ( ($MailConfig.AttachLog) ) {

            # tworzy katalog tymczasowy dla sesji, jeśli nie został jeszcze utworzony
            if ($null -ne ($rc = Initialize-SessionTemporaryDirectory)) {
                return $rc
            }

            try {
                # przygotowuje listę plików do spakowania w archiwum zip
                $ItemsToZip = @()

                # jeżeli istnieje plik log skryptu, dodaje go do załącznika
                if ($null -ne ($BTCommon.LogFile)) {
                    $ItemsToZip += $($BTCommon.LogFile.FullName)
                }

                # jeżeli istnieje plik log rclone, dodaje go do załącznika
                if ($null -ne ($SessionConfig.RcloneLogFilePath)) {
                    $ItemsToZip += $SessionConfig.RcloneLogFilePath.FullName
                }

                # lista plików do spakowania w archiwum zip nie jest pusta, tworzy archiwum zip
                if ($ItemsToZip.Count -gt 0) {
                    $MailConfig.Attachement = join-Path -Path ($BTCommon.ProcessTempDir) -ChildPath ($ConfigFileInfo.BaseName+"_$DTSTR"+"_$PID"+".zip") -ErrorAction Stop
                    Compress-Archive -Path $ItemsToZip -DestinationPath $MailConfig.Attachement -ErrorAction Stop
                }
            } catch {
                $ExitResult_local=$BTExit.MailAttachement
                Write-LogError -LogMessage ("Prepare mail attachement") -CallStackFrame:(Get-PSCallStack)[0] `
                    -ErrorRecord:$_ `
                    -ExitResult:$ExitResult_local `
                    -WriteToHost:$true
                return $ExitResult_local
            }
        }
        Write-Log -LogLine ("Mail.Attachement: >"+$($MailConfig.Attachement)+"<") -WriteToHost:$false
        Write-Log -LogLine ("Mail.Subject: >"+$($MailConfig.Subject)+"<") -WriteToHost:$false

        # Mail Credentials
        try {
            # konwersja blob na SecureString
            $SecurePassword = ConvertTo-SecureString $($MailConfig.MailCredentialsFileData.Password) -ErrorAction Stop
        } catch {
            $ExitResult_local=$BTExit.MailCredentials
            Write-LogError -LogMessage ("Mail Credentials") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        # Send Mail
        try {
            # mail credentials
            $credentials = New-Object System.Management.Automation.PSCredential ($($MailConfig.MailCredentialsFileData.From), $SecurePassword) -ErrorAction Stop
            # Kodowanie jako obiekt System.Text.Encoding
            $utf8 = [System.Text.Encoding]::UTF8
            # send mail
            if (-not ([string]::IsNullOrWhiteSpace($MailConfig.Attachement))) {
                # mail z załącznikiem
                Send-MailMessage -From $($MailConfig.MailCredentialsFileData.From) -To $($MailConfig.MailTo) -Subject $($MailConfig.Subject) -Body $body -BodyAsHtml -SmtpServer $($MailConfig.MailCredentialsFileData.smtpServer) -Port $($MailConfig.MailCredentialsFileData.Port) -UseSsl:$($MailConfig.MailCredentialsFileData.useSSL) -Attachments ($MailConfig.Attachement) -Credential $credentials -Encoding $utf8 -ErrorAction Stop
            } else {
                # mail bez załącznika
                Send-MailMessage -From $($MailConfig.MailCredentialsFileData.From) -To $($MailConfig.MailTo) -Subject $($MailConfig.Subject) -Body $body -BodyAsHtml -SmtpServer $($MailConfig.MailCredentialsFileData.smtpServer) -Port $($MailConfig.MailCredentialsFileData.Port) -UseSsl:$($MailConfig.MailCredentialsFileData.useSSL) -Credential $credentials -Encoding $utf8 -ErrorAction Stop
            }
            Write-Log -LogLine ("Mail sent successfully") -WriteToHost:$false
        } catch {
            $ExitResult_local=$BTExit.MailSend
            Write-LogError -LogMessage ("Send Mail") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

    }

    return $null    # wyjście z funkcji ProcessMailOrIssue, kod wyjścia $null oznacza brak błędów
}

# Wysyła zawartość raportu mailowego na output
function ProcessMailOutputOrIssue {

    if (-not $FromPlan) {
        Write-Log -LogLine ("Skip Mail Output") -WriteToHost:$false -DebugLevel:$true
    } else {

        # dodaje do control records treść maila ze specjalnymi znacznikami
        0..($BTCommon.MailBody.count-1) | ForEach-Object {
            Write-Log -LogLine ("@BODY@"+$($BTCommon.MailBody[$_].Segment)+"@"+$($BTCommon.MailBody[$_].Line)+"@") -WriteToHost:$true -DebugLevel:$false
        }

        # jeżeli istnieje plik log skryptu, dodaje go do control records
        if ( ($null -ne ($BTCommon.LogFile)) ) {
            Write-Log -LogLine ("@ATTACHMENT@"+"BTBACKUP"+"@"+$($BTCommon.LogFile.FullName)+"@") -WriteToHost:$true -DebugLevel:$false
            $ItemsToZip += $($BTCommon.LogFile.FullName)
        }

        # jeżeli istnieje plik log rclone, dodaje go do control records
        if ( ($null -ne ($SessionConfig.RcloneLogFilePath)) ) {
            Write-Log -LogLine ("@ATTACHMENT@"+"RCLONE"+"@"+$($SessionConfig.RcloneLogFilePath.FullName)+"@") -WriteToHost:$true -DebugLevel:$false
            $ItemsToZip += $SessionConfig.RcloneLogFilePath.FullName
        }

        # dodaje do control records flagi podsumowania backupu
        Write-Log -LogLine ("@FLAGS@"+(Get-SummaryFlagsString)+"@") -WriteToHost:$true -DebugLevel:$false
    }

    return $null    # wyjście z funkcji ProcessMailOutputOrIssue, kod wyjścia $null oznacza brak błędów
}

# Zwraca string z informacją o trybie działania skryptu (tylko walidacja, dry run, normalny)
function Get-ModeString {

    if ($ValidateOnly) {
        return "[VALIDATE ONLY] "
    } elseif ($DryRun) {
        return "[DRY RUN] "
    } else {
        return ""
    }
}

# Zwraca string z informacją o flagach podsumowania backup
function Get-SummaryFlagsString {
    # sformowany string z flagami w formacie (ATDR)
    return "($($SummaryFlags.SummaryFlagArchived)$($SummaryFlags.SummaryFlagTransferred)$($SummaryFlags.SummaryFlagDeleted)$($SummaryFlags.SummaryFlagRenamed))"
}

# Podsumowuje wykonanie backupu i ustawia temat maila.
# Obsługuje brak błędów, jeden błąd lub wiele błędów w ExitResults.
# Zwraca liczbę wyświetlonych błędów (0, gdy nie ma błędów), używaną w końcowym podsumowaniu do pominięcia już wyświetlonych błędów.
function Write-BackupSummary {
    $ExitResults_displayed = 0

    if ($ExitResults.count -eq 0) {
        $MailConfig.Subject = (Get-ModeString)+"Successful "+(Get-SummaryFlagsString)+" backup """+$($ConfigFileInfo.BaseName)+""" on "+$env:COMPUTERNAME
        Write-Log -LogLine ((Get-ModeString)+"Backup completed successfully "+(Get-SummaryFlagsString)+" (Duration: $(Get-ElapsedDurationString -StartTime $DT))") -WriteToMail:$true -MailSegment:"Summary" -WriteToHost:$true
    } elseif ($ExitResults.count -eq 1) {
        $MailConfig.Subject = (Get-ModeString)+"Failed "+(Get-SummaryFlagsString)+" backup """+$($ConfigFileInfo.BaseName)+""" on "+$env:COMPUTERNAME
        $ExitResults_displayed = 1
        Write-Log -LogLine ((Get-ModeString)+"Backup failed with Error: "+$($ExitResults[1]).Code+" "+$($ExitResults[1]).Message+" "+(Get-SummaryFlagsString)+" (Duration: $(Get-ElapsedDurationString -StartTime $DT))") -WriteToMail:$true -MailSegment:"Summary" -WriteToHost:$true
    } else {
        $MailConfig.Subject = (Get-ModeString)+"Failed "+(Get-SummaryFlagsString)+" backup """+$($ConfigFileInfo.BaseName)+""" on "+$env:COMPUTERNAME
        1..($ExitResults.count) | ForEach-Object {
            $ExitResults_displayed = $_
            Write-Log -LogLine ("Error: "+$($ExitResults[$ExitResults_displayed]).Code+" "+$($ExitResults[$ExitResults_displayed]).Message) -WriteToMail:$true -MailSegment:"Summary" -WriteToHost:$true
        }
        $ExitResult_local=$BTExit.Multiple
        Write-Log -LogLine ((Get-ModeString)+"Backup failed with Error: "+$($ExitResult_local.Code)+" "+$ExitResult_local.Message+" ("+$ExitResults.count+")"+" "+(Get-SummaryFlagsString)+" (Duration: $(Get-ElapsedDurationString -StartTime $DT))") -WriteToMail:$true -MailSegment:"Summary" -WriteToHost:$true
    }

    return $ExitResults_displayed
}

# Wyświetla ostateczne podsumowanie backupu po wysłaniu raportu mailowego i usunięciu plików tymczasowych oraz blokady.
# Obsługuje brak błędów, jeden błąd lub wiele błędów w ExitResults i wyświetla pozostałe błędy.
# Zwraca tablicę haszującą z polami Code i Message: Success przy braku błędów, jedyny błąd zapisany w ExitResults lub Multiple przy wielu błędach.
function Write-BackupFinalSummary {
    param (
        [int]$DisplayedErrorCount
    )

    if ($ExitResults.count -eq 0) {
        Write-Log -LogLine ("Finish backup $($ConfigFileInfo.BaseName)"+": Completed successfully") -WriteToMail:$false -WriteToHost:$true
        $ExitResult_final=$BTExit.Success
    } elseif ($ExitResults.count -eq 1) {
        Write-Log -LogLine ("Finish backup $($ConfigFileInfo.BaseName)"+": Completed with Error: "+$($ExitResults[1]).Code+" "+$($ExitResults[1]).Message) -WriteToMail:$false -WriteToHost:$true
        $ExitResult_final=$ExitResults[1]
    } else {
        if (($DisplayedErrorCount+1) -le ($ExitResults.count)) {
            ($DisplayedErrorCount+1)..($ExitResults.count) | ForEach-Object {
                Write-Log -LogLine ("Error: "+$($ExitResults[$_]).Code+" "+$($ExitResults[$_]).Message) -WriteToMail:$false -WriteToHost:$true
            }
        }
        $ExitResult_final=$BTExit.Multiple
        Write-Log -LogLine ("Finish backup $($ConfigFileInfo.BaseName)"+": Completed with Error: "+$($ExitResult_final.Code)+" "+$ExitResult_final.Message+" ("+$ExitResults.count+")") -WriteToMail:$false -WriteToHost:$true
    }

    return $ExitResult_final
}

### Main script execution starts here

# Wczytuje i waliduje konfigurację backupu, inicjalizuje raportowanie mailowe
if ($null -ne ($rc = ProcessParamOrIssue)) {
    $ExitResults[$ExitResults.Count+1] = $rc
}

# Waliduje konfigurację i parametry wywołania rclone
# wykonuje się tylko wtedy, gdy nie było wcześniejszych błędów
if ($ExitResults.count -eq 0) {
    if ($null -ne ($rc = ProcessParamRcloneOrIssue)) {
        $ExitResults[$ExitResults.Count+1] = $rc
    }
}

# Tworzy plik lock koordynatora,
# wykonuje się tylko wtedy, gdy nie było wcześniejszych błędów
if ($ExitResults.count -eq 0) {
    if ($null -ne ($rc = Open-CoordinatorLockFile -Command $Script.CommandPath)) {
        $ExitResults[$ExitResults.Count+1] = $rc
    }
}

# Sprawdza, czy trwa zamykanie systemu lub zostało ono zaplanowane,
# wykonuje się tylko wtedy, gdy nie było wcześniejszych błędów
if ($ExitResults.count -eq 0) {
    if ($null -ne ($rc = Test-ShutdownPending)) {
        $ExitResults[$ExitResults.Count+1] = $rc
    }
}

# Tworzy plik lock dla tej sesji,
# wykonuje się tylko wtedy, gdy nie było wcześniejszych błędów
if ($ExitResults.count -eq 0) {
    if ($null -ne ($rc = Open-SessionLockFile -Command $Script.CommandPath)) {
        $ExitResults[$ExitResults.Count+1] = $rc
    }
}

# Usuwa plik lock koordynatora dla tej sesji
if ($null -ne ($rc = Close-CoordinatorLockFile)) {
    $ExitResults[$ExitResults.Count+1] = $rc
}

# Odczytuje wersję rclone,
# wykonuje się tylko wtedy, gdy nie było wcześniejszych błędów
if ($ExitResults.count -eq 0) {
    if ($null -ne ($rc = ProcessRcloneVersionOrIssue)) {
        $ExitResults[$ExitResults.Count+1] = $rc
    }
}

# Sprawdza storage przez rclone,
# wykonuje się tylko wtedy, gdy nie było wcześniejszych błędów i nie jest to tryb walidacji
if ( ($ExitResults.count -eq 0) -and (-not $ValidateOnly) ) {
    if ($null -ne ($rc = ProcessRcloneStorageOrIssue)) {
        $ExitResults[$ExitResults.Count+1] = $rc
    }
}

# Uruchamia synchronizację przez rclone,
# wykonuje się tylko wtedy, gdy nie było wcześniejszych błędów i nie jest to tryb walidacji
if ( ($ExitResults.count -eq 0) -and (-not $ValidateOnly) ) {
    if ($null -ne ($rc = ProcessRcloneSyncOrIssue)) {
        $ExitResults[$ExitResults.Count+1] = $rc
    }
}

# Zbiera statystyki archiwum po wykonaniu backupu
if ($null -ne ($rc = ProcessStatsArchiveOrIssue)) {
    $ExitResults[$ExitResults.Count+1] = $rc
}

# Analizuje log rclone i tworzy podsumowanie operacji
if ($null -ne ($rc = ProcessStatsRcloneLogOrIssue)) {
    $ExitResults[$ExitResults.Count+1] = $rc
}

# Podsumowanie wykonania backupu oraz ustawia temat maila,
# obsługa przypadków, brak błędów, jeden błąd lub wiele błędów w tablicy ExitResults
$ExitResults_displayed = Write-BackupSummary

# Wysyła raport mailowy,
# wykonuje się tylko wtedy, gdy nie jest to tryb walidacji
if (-not $ValidateOnly) {
    if ($null -ne ($rc = ProcessMailOrIssue)) {
        $ExitResults[$ExitResults.Count+1] = $rc
    }
}

# Czyści katalog i pliki tymczasowe dla tej sesji
if ($null -ne ($rc = Remove-SessionTemporaryDirectory)) {
    $ExitResults[$ExitResults.Count+1] = $rc
}

# Usuwa plik lock dla tej sesji
if ($null -ne ($rc = Close-SessionLockFile)) {
    $ExitResults[$ExitResults.Count+1] = $rc
}

# Wysyła raport mailowy na output
if ($null -ne ($rc = ProcessMailOutputOrIssue)) {
    $ExitResults[$ExitResults.Count+1] = $rc
}

# Ostateczne podsumowanie wykonania backupu po wysłaniu raportu mailowego i czyszczeniu plików tymczasowych,
# obsługa przypadków, brak błędów, jeden błąd lub wiele błędów w tablicy ExitResults. 
$ExitResult_final = Write-BackupFinalSummary -DisplayedErrorCount $ExitResults_displayed

Exit-Pause -ExitCode:$($ExitResult_final.Code)

} catch {
    # Wyświetla nieobsłużony wyjątek, jeśli wystąpił w bloku try-catch
    write-error "Error: (1)[$(Split-Path -Leaf $($_.InvocationInfo.ScriptName)):$($_.InvocationInfo.ScriptLineNumber)/$(Split-Path -Leaf $((Get-PSCallStack)[0].ScriptName)):$((Get-PSCallStack)[0].ScriptLineNumber)] Unhandled exception: $($_.Exception.Message)"
}
