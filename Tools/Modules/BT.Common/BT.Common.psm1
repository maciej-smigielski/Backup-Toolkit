
Set-StrictMode -Version Latest

# Definicje kodów wyjścia i odpowiadających im komunikatów błędów modułu BT.Common
$BTExit = @{
    # 0-199: kody wspólne dla skryptów Toolkitu, definiowane w BT.Common
    Success = @{ Code = 0; Message = "Completed successfully" }                         # Zakończono pomyślnie
    Unhandled = @{ Code = 1; Message = "Unhandled exception" }                          # Nieobsłużony wyjątek, proces zatrzymany, w write-error w bloku catch skryptu wartość Code i Message wpisane jawnie
    #
    General = @{ Code = 101; Message = "General error, process stopped" }               # Ogólny błąd, proces zatrzymany
    Param = @{ Code = 102; Message = "Configuration parameter error, process failed" }
    #
    Multiple = @{ Code = 111; Message = "Multiple execution errors" }
    #
    ConfigFileRead = @{ Code = 121; Message = "Unable to read config file, process failed" }
    ConfigFileShow = @{ Code = 122; Message = "Unable to show content of config file, process failed" }
    #
    CredentialsFileRead = @{ Code = 131; Message = "Credentials file read error" }      # Błąd odczytu pliku poświadczeń (XML)
    CredentialsFileWrite = @{ Code = 132; Message = "Credentials file write error" }    # Błąd zapisu pliku poświadczeń (XML)
    DecodePassword = @{ Code = 133; Message = "Failed to decode password" }             # Błąd dekodowania hasła
    EmptyPassword = @{ Code = 134; Message = "Password is empty" }                      # Hasło jest puste
    #
    MailAttachement = @{ Code = 141; Message = "Mail attachement preparation failed" }
    MailCredentials = @{ Code = 142; Message = "Mail credentials failed" }
    MailRecipients = @{ Code = 143; Message = "No valid mail recipients" }              # Brak poprawnych adresatów
    MailSend = @{ Code = 144; Message = "Send mail failed" }
    # 200-249: zarezerwowane dla BT-Backup, kody definiowane lokalnie w skrypcie
    # 400-449: zarezerwowane dla BT-Plan, kody definiowane lokalnie w skrypcie
    # 600-649: zarezerwowane dla skryptów pomocniczych, kody definiowane lokalnie w skrypcie
    #   600-609: BT-Rclone-Config
    # 800-899: kody wewnętrzne modułu BT.Common
    CoordinatorLock = @{ Code = 801; Message = "Coordinator lock process failed" }
    CoordinatorUnlock = @{ Code = 802; Message = "Coordinator unlock process failed" }
    SessionLock = @{ Code = 803; Message = "Session lock process failed" }
    SessionUnlock = @{ Code = 804; Message = "Session unlock process failed" }
    SessionTempDirCreate = @{ Code = 805; Message = "Temporary directory creation failed" }
    SessionTempDirRemove = @{ Code = 806; Message = "Temporary directory cleanup failed" }
    #
    ShutdownStarted = @{ Code = 811; Message = "Operating system is shutting down" }
    ShutdownPending = @{ Code = 812; Message = "Operating system shutdown is pending" }
    #
    ConfigArgumentConflict = @{ Code = 820; Message = "Invalid parameter combination for reading configuration" }
    ConfigTableType = @{ Code = 821; Message = "Configuration table has invalid type" }
    ConfigElementType = @{ Code = 822; Message = "Configuration element has invalid type" }
    ConfigElementMissing = @{ Code = 823; Message = "Configuration element is required but missing" }
    ConfigElementEmpty = @{ Code = 824; Message = "Configuration element is an empty or whitespace-only string" }
}

# Zmienne wewnętrzne modułu BT.Common
$BTCommon = [PSCustomObject]@{
    NoPause = $null                     # Flaga określająca, czy pomijać pauzę przy Exit-Pause, null i true pomija pause, ustawiane przez Initialize-BTCommon
    DebugMode = $false                  # Flaga określająca, czy tryb debug jest włączony, ustawiana przez Initialize-BTCommon
    DebugToConsole = $false             # Flaga określająca, czy debug ma być wyświetlany w konsoli, ustawiana przez Initialize-BTCommon
    ApplicationTitle = ""               # Tytuł aplikacji używany w oknach dialogowych, ustawiany przez Initialize-BTCommon
    #
    LogDir = $null                      # Ścieżka do katalogu log, ustawiane manualnie, obiekt System.IO.DirectoryInfo
    LogFile = $null                     # Ścieżka do pliku log, ustawiane manualnie, obiekt System.IO.FileInfo
    #
    MailBody = @{}                      # Zawiera treść maila do wysłania, ustawiane przez Write-Log
    #
    LockDir = $null                     # Ścieżka do katalogu lock, ustawiane manualnie, obiekt System.IO.DirectoryInfo
    SessionLockFile = $null             # Ścieżka do pliku lock sesji, ustawiane manualnie, obiekt System.String
    SessionLockFileHandle = $null       # Uchwyt do pliku lock sesji, ustawiane przez Open-SessionLockFile, obiekt System.IO.FileStream
    CoordinatorLockFile = $null         # Ścieżka do pliku lock koordynatora, ustawiane przez Open-CoordinatorLockFile, obiekt System.String
    CoordinatorLockFileHandle = $null   # Uchwyt do pliku lock koordynatora, ustawiane przez Open-CoordinatorLockFile, obiekt System.IO.FileStream
    #
    TempDir = $null                     # Katalog tymczasowy, ustawiane manualnie, obiekt System.String
    ProcessTempDir = $null              # Katalog tymczasowy dla tej sesji, ustawiane przez Initialize-SessionTemporaryDirectory, obiekt System.String
    ProcessTempDirCreated = $false      # Flaga określająca, czy katalog tymczasowy dla sesji został utworzony, ustawiana przez Initialize-SessionTemporaryDirectory
}

# Inicjalizuje moduł BT.Common
function Initialize-BTCommon {
    param(
        [bool]$NoPause = $false,
        [bool]$DebugMode = $false,
        [bool]$DebugToConsole = $false,
        [string]$ApplicationTitle = ""
    )

    if ($PSBoundParameters.ContainsKey('NoPause')) {
        $BTCommon.NoPause = $NoPause
    }
    if ($PSBoundParameters.ContainsKey('DebugMode')) {
        $BTCommon.DebugMode = $DebugMode
    }
    if ($PSBoundParameters.ContainsKey('DebugToConsole')) {
        $BTCommon.DebugToConsole = $DebugToConsole
    }
    if ($PSBoundParameters.ContainsKey('ApplicationTitle')) {
        $BTCommon.ApplicationTitle = $ApplicationTitle
    }
}

# Zatrzymuje skrypt i czeka na naciśnięcie klawisza, następnie kończy skrypt z podanym kodem wyjścia
function Exit-Pause {
    param (
        [int]$ExitCode = 0
    )

    # Jeżeli NoPause jest puste/nieokreślone, pomija pauzę
    if ($null -ne $BTCommon.NoPause) {
        if ($BTCommon.NoPause -eq $false) {
            try {
                Read-Host "Press Enter to continue . . ."
            } catch {
                # Jeżeli tryb NonInteractive, pomija/ignowuje pauzę
                if (-not ($_.Exception.Message -like "*NonInteractive mode*")) {
                    throw
                }
            }
        }
    }

    exit $ExitCode
}

# Zapisuje komunikat do logu, na ekran oraz do maila
function Write-Log {
    param (
        [string]$LogLine = "",
        [bool]$WriteToHost = $false,    # czy pisać na ekran
        [bool]$WriteToLog  = $true,     # czy pisać do log, wymaga aby log był aktywny, ustawiona zmienna LogFile
        [bool]$WriteToMail = $false,    # czy pisać do mail, zapisuje w MailBody
        [string]$MailSegment = "",      # Segment wiadomości e-mail, do którego zostanie dodany komunikat
        [bool]$ShowDialogBox = $false,  # czy pokazywać okno dialogowe z komunikatem
        [ValidateSet('Error', 'Warning', 'Success', 'Note', 'Standard')]
        [string]$Color = 'Standard',    # dla Write-Host: Error=Red, Warning=Yellow, Success=Green, Note=Cyan; Standard bez zmiany koloru
        [bool]$DebugLevel = $false      # czy komunikat tylko w trybie debug
    )

    # Jeżeli komunikat jest w trybie debug, a nie jest ustawiony parametr Debug, to nie zapisuje komunikatu
    if ( ($DebugLevel) -and (-not ($BTCommon.DebugMode)) ) {
            return
    }

    $outputLogLine = $LogLine
    if ($DebugLevel) {
        $outputLogLine = "[Debug] $LogLine"
    }

    if ($WriteToHost -or ($DebugLevel -and $BTCommon.DebugToConsole)) {
        $foregroundColor = switch ($Color) {
            'Error'   { 'Red' }
            'Warning' { 'Yellow' }
            'Success' { 'Green' }
            'Note'    { 'Cyan' }
            default   { $null }
        }

        if ($null -eq $foregroundColor) {
            Write-Host $outputLogLine
        } else {
            Write-Host $outputLogLine -ForegroundColor $foregroundColor
        }
    }

    if ($WriteToMail) {
        $BTCommon.MailBody[$BTCommon.MailBody.Count] = [PSCustomObject]@{
            Segment = $MailSegment
            Line    = $LogLine
        }
    }

    if ( ($WriteToLog) -and (-not [string]::IsNullOrWhiteSpace($BTCommon.LogFile)) ){
        Add-Content -Path $BTCommon.LogFile -Value ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+": $outputLogLine")
    }

    if ($ShowDialogBox) {
        Show-MessageDialog -Title:$BTCommon.ApplicationTitle -Message:$outputLogLine
    }
}

# Formatuje i zapisuje błąd lub ostrzeżenie z informacją o miejscu wywołania
function Write-LogError {
    param (
        [string]$LogMessagePrefix = "",             # Opcjonalny prefiks dla komunikatu błędu, jest dołączany na początku komunikatu
        [string]$LogMessage = "",                   # Komunikat który ma być zapisany do log, jest obudowany dodatkowymi informacjami o błędzie
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.CallStackFrame]$CallStackFrame,       # Ramka stosu wywołań, zawiera informacje o miejscu wywołania funkcji, przy wywołaniu pobierajy jako (Get-PSCallStack)[0]
        [System.Management.Automation.ErrorRecord]$ErrorRecord = $null,     # Dla błędów po catch, zawiera informacje błędzie i miejscu jego powstania, przy wywołaniu pobierane jako $_
        [PSCustomObject]$ExitResult = $null,        # Obiekt zawierający informacje o błędzie, w tym kod błędu, jak pusty to wyświetlany jest Warning zamiast Error i brak numeru błędu
        [bool]$IncludeErrorMessage = $false,        # czy do komunikatu dołączyć wiadomość błędu z ExitResult, wymagane aby ExitResult był podany
        [bool]$WriteToHost = $false,                # czy pisać na ekran
        [bool]$WriteToLog  = $true,                 # czy pisać do log, wymaga aby log był aktywny, ustawiona zmienna LogFile
        [bool]$WriteToMail = $false,                # czy pisać do mail, zapisuje w MailBody
        [string]$MailSegment = "",                  # Segment wiadomości e-mail, do którego zostanie dodany komunikat
        [bool]$ShowDialogBox = $false,              # czy pokazywać okno dialogowe z komunikatem
        [ValidateSet('Error', 'Warning', 'Success', 'Note', 'Standard')]
        [string]$Color = 'Standard',    # dla Write-Host: Error=Red, Warning=Yellow, Success=Green, Note=Cyan; Standard bez zmiany koloru
        [bool]$DebugLevel = $false                  # czy komunikat tylko w trybie debug
    )

    $CallStackFrameString = "$(Split-Path -Leaf $CallStackFrame.ScriptName):$($CallStackFrame.ScriptLineNumber)"

    if ($null -ne $ErrorRecord) {
        $InvocationInfoString = "$(Split-Path -Leaf $ErrorRecord.InvocationInfo.ScriptName):$($ErrorRecord.InvocationInfo.ScriptLineNumber)/"
        $ExceptionString = ": $($ErrorRecord.Exception.Message)"
    } else {
        $InvocationInfoString = ""
        $ExceptionString = ""
    }

    $ErrorWarningString = "Warning:"
    $ExitResultCodeString = ""
    $ExitResultMessageString = ""
    if ($null -ne $ExitResult) {
        $ErrorWarningString = "Error:"
        $ExitResultCodeString = "($($ExitResult.Code))"
        if ($IncludeErrorMessage) {
            $ExitResultMessageString = " $($ExitResult.Message);"
        }
    }

    Write-Log -LogLine ("$($LogMessagePrefix)$($ErrorWarningString) $($ExitResultCodeString)[$($InvocationInfoString)$($CallStackFrameString)]$($ExitResultMessageString) $($LogMessage)$($ExceptionString)") `
        -WriteToHost:$WriteToHost `
        -WriteToLog:$WriteToLog `
        -WriteToMail:$WriteToMail `
        -MailSegment:$MailSegment `
        -ShowDialogBox:$ShowDialogBox `
        -DebugLevel:$DebugLevel `
        -Color:$Color
}

# Zbiera zdarzenia systemowe związane z zamknięciem od czasu uruchomienia systemu
function Get-ShutdownEventsSinceBoot {
    $bootTime = (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime

    # Bez -ErrorAction SilentlyContinue Get-WinEvent rzuca wyjątek, gdy brak zdarzeń
    $events = Get-WinEvent -FilterHashtable @{
        LogName   = 'System'
        Id        = 1074, 1075, 13
        StartTime = $bootTime
    } -ErrorAction SilentlyContinue | Where-Object {
        ($_.Id -in 1074, 1075 -and $_.ProviderName -eq 'User32') -or
        ($_.Id -eq 13 -and $_.ProviderName -eq 'Microsoft-Windows-Kernel-General')
    }

    $descriptions = @{
        1074 = 'Shutdown/restart requested'
        1075 = 'Shutdown/restart aborted'
        13   = 'Operating system is shutting down'
    }

    if (@($events).Count -eq 0) {
        Write-Log -LogLine 'Get-ShutdownEventsSinceBoot: Event count: 0' -WriteToHost:$false -DebugLevel:$true
    } else {
        @($events) | Sort-Object TimeCreated | ForEach-Object {
            $line = 'Get-ShutdownEventsSinceBoot: Event: {0:yyyy-MM-dd HH:mm:ss}; RecordId: {1}; ID: {2}; {3}' -f $_.TimeCreated, $_.RecordId, $_.Id, $descriptions[$_.Id]
            Write-Log -LogLine $line -WriteToHost:$false -DebugLevel:$true
        }
    }

    @($events) | Sort-Object TimeCreated | ForEach-Object {
        [PSCustomObject]@{
            RecordId    = $_.RecordId
            TimeCreated = $_.TimeCreated
            Id          = $_.Id
            Description = $descriptions[$_.Id]
            Message     = $_.Message
        }
    }
}

# Sprawdza, czy system oczekuje na zamknięcie lub jest już w trakcie zamykania, zwraca null gdy zamknięcie nie oczekuje, w przeciwnym razie kod błędu
function Test-ShutdownPending {
    $events = @(Get-ShutdownEventsSinceBoot | Sort-Object RecordId)

    $shutdownStarted = $events |
        Where-Object { $_.Id -eq 13 } |
        Select-Object -First 1

    if ($null -ne $shutdownStarted) {
        $ExitResult_local=$BTExit.ShutdownStarted
        Write-LogError -LogMessage ('Test-ShutdownPending: Found event 13; TimeCreated: {0:yyyy-MM-dd HH:mm:ss}; RecordId: {1}; Operating system is shutting down' -f $shutdownStarted.TimeCreated, $shutdownStarted.RecordId) -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    $lastShutdownRequest = $events |
        Where-Object { $_.Id -eq 1074 } |
        Select-Object -Last 1

    if ($null -eq $lastShutdownRequest) {
        Write-Log -LogLine 'Test-ShutdownPending: No event 1074 or 13 found; Shutdown is not pending' -WriteToHost:$false
        return $null
    }

    $cancellationAfterRequest = $events |
        Where-Object { $_.Id -eq 1075 -and $_.RecordId -gt $lastShutdownRequest.RecordId } |
        Select-Object -First 1

    if ($null -ne $cancellationAfterRequest) {
        Write-Log -LogLine ('Test-ShutdownPending: Found event 1075 after event 1074; TimeCreated: {0:yyyy-MM-dd HH:mm:ss}; RecordId: {1}; Shutdown is not pending' -f $cancellationAfterRequest.TimeCreated, $cancellationAfterRequest.RecordId) -WriteToHost:$false
        return $null
    }

    $ExitResult_local=$BTExit.ShutdownPending
    Write-LogError -LogMessage ('Test-ShutdownPending: Found event 1074 and not event 1075 after it; TimeCreated: {0:yyyy-MM-dd HH:mm:ss}; RecordId: {1}; Shutdown pending' -f $lastShutdownRequest.TimeCreated, $lastShutdownRequest.RecordId) -CallStackFrame:(Get-PSCallStack)[0] `
        -ErrorRecord:$null `
        -ExitResult:$ExitResult_local `
        -WriteToHost:$true
    return $ExitResult_local
}

# Tworzy plik lock koordynatora na podstawie katalogu LockDir
function Open-CoordinatorLockFile {
    param(
        [string]$Command    # Pełna ścieżka do skryptu powiązanego z plikiem lock koordynatora
    )

    if ([string]::IsNullOrWhiteSpace($($BTCommon.LockDir))) {
        $ExitResult_local=$BTExit.CoordinatorLock
        Write-LogError -LogMessage ("Open-CoordinatorLockFile: BTCommon.LockDir is empty.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    } elseif ($BTCommon.CoordinatorLockFileHandle) {
        $ExitResult_local=$BTExit.CoordinatorLock
        Write-LogError -LogMessage ("Open-CoordinatorLockFile: Coordinator lock file already created by this session.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    } else {
        try {
            $LockDirFullPath = [System.IO.Path]::GetFullPath($BTCommon.LockDir)
            $LockDirParent = [System.IO.Directory]::GetParent($LockDirFullPath)            
            if ([string]::IsNullOrWhiteSpace($LockDirParent)) {
                $ExitResult_local=$BTExit.CoordinatorLock
                Write-LogError -LogMessage ("Open-CoordinatorLockFile: Lock directory parent is empty.") -CallStackFrame:(Get-PSCallStack)[0] `
                    -ErrorRecord:$null `
                    -ExitResult:$ExitResult_local `
                    -WriteToHost:$true
                return $ExitResult_local
            }
            $LockDirName = Split-Path -Path $LockDirFullPath -Leaf -ErrorAction Stop
            $BTCommon.CoordinatorLockFile = Join-Path -Path $BTCommon.LockDir -ChildPath ('.' + $LockDirName) -ErrorAction Stop
        } catch {
            $ExitResult_local=$BTExit.CoordinatorLock
            Write-LogError -LogMessage ("Open-CoordinatorLockFile: Unable to determine coordinator lock file path.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
    }

    $CoordinatorLockMaxAttempts = 30
    $CoordinatorLockRetryDelaySeconds = 1
    $Opened = $false
    $LastErrorRecord = $null
    for ($Attempt = 1; $Attempt -le $CoordinatorLockMaxAttempts; $Attempt++) {
        $CoordinatorLockFileHandle = $null

        try {
            $CoordinatorLockFileHandle = [System.IO.File]::Open(
                $BTCommon.CoordinatorLockFile,
                [System.IO.FileMode]::Create,
                [System.IO.FileAccess]::ReadWrite,
                [System.IO.FileShare]::Read
            )

            $CoordinatorLockFileContent = @(
                "PID=$PID",
                "COMMAND=$Command",
                "LOG=$($BTCommon.LogFile)"
            ) -join "`r`n"
            $CoordinatorLockFileHandle.Write(
                [Text.Encoding]::UTF8.GetBytes($CoordinatorLockFileContent),
                0,
                [Text.Encoding]::UTF8.GetByteCount($CoordinatorLockFileContent)
            )
            $CoordinatorLockFileHandle.Flush()

            $BTCommon.CoordinatorLockFileHandle = $CoordinatorLockFileHandle
            $Opened = $true
        } catch {
            $LastErrorRecord = $_
            Write-Log -LogLine ("Open-CoordinatorLockFile: Lock attempt $Attempt/$CoordinatorLockMaxAttempts failed: $($_.Exception.Message)") -WriteToHost:$false
        } finally {
            if ((-not $Opened) -and ($null -ne $CoordinatorLockFileHandle)) {
                $CoordinatorLockFileHandle.Dispose()
            }
        }

        if ($Opened) {
            break
        }

        if ($Attempt -lt $CoordinatorLockMaxAttempts) {
            Start-Sleep -Seconds $CoordinatorLockRetryDelaySeconds
        }
    }

    if (-not $Opened) {
        $ExitResult_local=$BTExit.CoordinatorLock
        Write-LogError -LogMessage ("Open-CoordinatorLockFile: Unable to create coordinator lock file >$($BTCommon.CoordinatorLockFile)< after $CoordinatorLockMaxAttempts attempts.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$LastErrorRecord `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    Write-Log -LogLine ("Open-CoordinatorLockFile: Created coordinator lock file >$($BTCommon.CoordinatorLockFile)< at $Attempt attempt.") -WriteToHost:$false

    return $null    # Brak błędów podczas tworzenia pliku lock koordynatora
}

# Usuwa plik lock koordynatora
function Close-CoordinatorLockFile {

    if ($BTCommon.CoordinatorLockFileHandle) {
        try {
            $BTCommon.CoordinatorLockFileHandle.Close()
            $BTCommon.CoordinatorLockFileHandle.Dispose()
            $BTCommon.CoordinatorLockFileHandle = $null
            Remove-Item -Path $BTCommon.CoordinatorLockFile -Force -ErrorAction Stop
        } catch {
            $ExitResult_local=$BTExit.CoordinatorUnlock
            Write-LogError -LogMessage ("Close-CoordinatorLockFile: Unable to remove coordinator lock file >$($BTCommon.CoordinatorLockFile)<") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        Write-Log -LogLine ("Close-CoordinatorLockFile: Removed coordinator lock file.") -WriteToHost:$false
    }

    return $null    # Brak błędów podczas usuwania pliku lock koordynatora
}

# Tworzy plik lock dla tej sesji
function Open-SessionLockFile {
    param(
        [string]$Command    # Full path to the script associated with this session lock file
    )

    if ([string]::IsNullOrWhiteSpace($($BTCommon.SessionLockFile))) {
        $ExitResult_local=$BTExit.SessionLock
        Write-LogError -LogMessage ("Open-SessionLockFile: BTCommon.SessionLockFile is empty.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    } elseif ($BTCommon.SessionLockFileHandle) {
        $ExitResult_local=$BTExit.SessionLock
        Write-LogError -LogMessage ("Open-SessionLockFile: Lock file already created by this session.") -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    } else {
        try {
            $BTCommon.SessionLockFileHandle = [System.IO.File]::Open(
                $BTCommon.SessionLockFile,
                [System.IO.FileMode]::Create,
                [System.IO.FileAccess]::ReadWrite,
                [System.IO.FileShare]::Read
            )

            $LockFileContent = @(
                "PID=$PID",
                "COMMAND=$Command",
                "LOG=$($BTCommon.LogFile)"
            ) -join "`r`n"
            $BTCommon.SessionLockFileHandle.Write(
                [Text.Encoding]::UTF8.GetBytes($LockFileContent),
                0,
                [Text.Encoding]::UTF8.GetByteCount($LockFileContent)
            )

            $BTCommon.SessionLockFileHandle.Flush()
        } catch {
            $ExitResult_local=$BTExit.SessionLock
            Write-LogError -LogMessage ("Open-SessionLockFile: Unable to create lock file >$($BTCommon.SessionLockFile)<") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
    }
    Write-Log -LogLine ("Open-SessionLockFile: Created session lock file >"+($BTCommon.SessionLockFile)+"<") -WriteToHost:$false

    return $null    # wyjście z funkcji Open-SessionLockFile, kod wyjścia $null oznacza brak błędów
}

# Usuwa plik lock dla tej sesji
function Close-SessionLockFile {

    if ($BTCommon.SessionLockFileHandle) {
        try {
            $BTCommon.SessionLockFileHandle.Close()
            $BTCommon.SessionLockFileHandle.Dispose()
            $BTCommon.SessionLockFileHandle = $null
            Remove-Item -Path $BTCommon.SessionLockFile -Force -ErrorAction Stop
        } catch {
            $ExitResult_local=$BTExit.SessionUnlock
            Write-LogError -LogMessage ("Close-SessionLockFile: Unable to remove lock file >$($BTCommon.SessionLockFile)<") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        Write-Log -LogLine ("Close-SessionLockFile: Removed session lock file.") -WriteToHost:$false
    }

    return $null    # wyjście z funkcji Close-SessionLockFile, kod wyjścia $null oznacza brak błędów
}

# Tworzy katalog tymczasowy dla sesji, jeśli nie został jeszcze utworzony
function Initialize-SessionTemporaryDirectory {

    if (-not $BTCommon.ProcessTempDirCreated) {
        # Pobranie unikalnego identyfikatora sesji w formacie {xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx}
        $SessionId = ([guid]::NewGuid()).ToString("B").ToUpper()

        try {
            $BTCommon.ProcessTempDir = Join-Path -Path ($BTCommon.TempDir) -ChildPath ("$SessionId") -ErrorAction Stop
            New-Item -ItemType Directory -Path $BTCommon.ProcessTempDir -ErrorAction Stop | Out-Null
            $BTCommon.ProcessTempDirCreated = $true
        } catch {
            $ExitResult_local=$BTExit.SessionTempDirCreate
            Write-LogError -LogMessage ("Initialize-SessionTemporaryDirectory: Create ProcessTempDir >$($BTCommon.ProcessTempDir)<") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$_ `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
       Write-Log -LogLine ("Initialize-SessionTemporaryDirectory: Created process temporary directory >"+($BTCommon.ProcessTempDir)+"<") -WriteToHost:$false -DebugLevel:$true
    } else {
       Write-Log -LogLine ("Initialize-SessionTemporaryDirectory: Process temporary directory already created >"+($BTCommon.ProcessTempDir)+"<") -WriteToHost:$false -DebugLevel:$true
    }

    return $null    # wyjście z funkcji Initialize-SessionTemporaryDirectory, kod wyjścia $null oznacza brak błędów
}

# Czyści katalog i pliki tymczasowe dla tej sesji
function Remove-SessionTemporaryDirectory {

    if ( $BTCommon.ProcessTempDirCreated ) {
    
        $TempDirCleanupMaxAttempts = 20
        $TempDirCleanupRetryDelaySeconds = 2
        $Deleted = $false
        for ($Attempt = 1; $Attempt -le $TempDirCleanupMaxAttempts; $Attempt++) {

            try {
                Remove-Item -Path $BTCommon.ProcessTempDir -Recurse -Force -ErrorAction Stop
                Write-Log -LogLine ("Remove-SessionTemporaryDirectory: Cleanup executed successfully at $Attempt attempt.") -WriteToHost:$false

                $Deleted = $true
                break
            }
            catch {
                Write-Log -LogLine ("Remove-SessionTemporaryDirectory: Cleanup attempt $Attempt/$TempDirCleanupMaxAttempts failed: $($_.Exception.Message)") -WriteToHost:$false

                if ($Attempt -lt $TempDirCleanupMaxAttempts) {
                    Start-Sleep -Seconds $TempDirCleanupRetryDelaySeconds
                }
            }
        }

        if (-not $Deleted) {
            $ExitResult_local=$BTExit.SessionTempDirRemove
            Write-LogError -LogMessage ("Remove-SessionTemporaryDirectory: Cleanup after $TempDirCleanupMaxAttempts attempts.") -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
    }

    return $null    # wyjście z funkcji Remove-SessionTemporaryDirectory, kod wyjścia $null oznacza brak błędów
}

# Zwraca aktualny czas w standardowym formacie znaczników czasu
function Get-Timestamp {
    return (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
}

# Zwraca sformatowany czas wykonania w formacie d:h:m:s bez zbędnych zer wiodących
function Get-ElapsedDurationString {
    param(
        [Parameter(Mandatory=$true, ValueFromPipeline=$true)]
        [datetime]$StartTime
    )

    $elapsed = (Get-Date) - $StartTime
    $segments = @($elapsed.Days, $elapsed.Hours, $elapsed.Minutes, $elapsed.Seconds)
    $labels = @('d', 'h', 'm', 's')

    while ($segments.Count -gt 1 -and $segments[0] -eq 0) {
        $segments = $segments[1..($segments.Count - 1)]
        $labels = $labels[1..($labels.Count - 1)]
    }

    $result = @()
    for ($i = 0; $i -lt $segments.Count; $i++) {
        $result += "$($segments[$i])$($labels[$i])"
    }

    return ($result -join ' ')
}

# Formatuje rozmiar w bajtach na czytelny format (B, KiB, MiB, GiB, TiB)
function Format-ByteSizeString {
    param(
        [Parameter(Mandatory=$true, ValueFromPipeline=$true)]
        [double] $Bytes,
        [int] $Decimals = 3
    )

    process {
        if ($Bytes -lt 1024) {
            return ("{0:N0} B" -f $Bytes)
        } elseif ($Bytes -lt 1MB) {
            return ("{0:N$Decimals} KiB" -f ($Bytes / 1KB))
        } elseif ($Bytes -lt 1GB) {
            return ("{0:N$Decimals} MiB" -f ($Bytes / 1MB))
        } elseif ($Bytes -lt 1TB) {
            return ("{0:N$Decimals} GiB" -f ($Bytes / 1GB))
        } else {
            return ("{0:N$Decimals} TiB" -f ($Bytes / 1TB))
        }
    }
}

# Displays a message dialog.
function Show-MessageDialog {
    param (
        [string]$Title,
        [string]$Message
    )

    Add-Type -AssemblyName System.Windows.Forms

    $form = New-Object System.Windows.Forms.Form
    $form.Text = $Title
    $form.StartPosition = "CenterScreen"
    $form.Add_Shown({ $form.Activate() })

    $label = New-Object System.Windows.Forms.Label
    $label.Text = $Message
    $label.AutoSize = $true
    $label.TextAlign = 'TopLeft'
    $label.Location = New-Object System.Drawing.Point(20, 20)
    $form.Controls.Add($label)

    $form.Size = [System.Drawing.Size]::new(
        [Math]::Max($label.PreferredSize.Width + 60, 200),
        $label.PreferredSize.Height + 120
    )

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Close"
    $btnClose.Location = New-Object System.Drawing.Point(
        [Math]::Round(($form.ClientSize.Width - $btnClose.Width) / 2),
        ($form.ClientSize.Height - 50)
    )
    $btnClose.Add_Click({ $form.Tag = "Close"; $form.Close() })
    $form.Controls.Add($btnClose)
    $form.CancelButton = $btnClose

    $form.ShowDialog() | Out-Null
}

# Displays a confirmation dialog and returns whether it was confirmed.
function Show-ConfirmationDialog {
    param (
        [string]$Title,
        [string]$Message
    )

    Add-Type -AssemblyName System.Windows.Forms

    $form = New-Object System.Windows.Forms.Form
    $form.Text = $Title
    $form.StartPosition = "CenterScreen"
    $form.Tag = $false
    $form.Add_Shown({ $form.Activate() })

    $label = New-Object System.Windows.Forms.Label
    $label.Text = $Message
    $label.AutoSize = $true
    $label.TextAlign = 'TopLeft'
    $label.Location = New-Object System.Drawing.Point(20, 20)
    $form.Controls.Add($label)

    $form.Size = [System.Drawing.Size]::new(
        [Math]::Max($label.PreferredSize.Width + 60, 260),
        $label.PreferredSize.Height + 120
    )

    $btnConfirm = New-Object System.Windows.Forms.Button
    $btnConfirm.Text = "Confirm"
    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Close"
    $buttonSpacing = 10
    $buttonGroupWidth = $btnConfirm.Width + $btnClose.Width + $buttonSpacing
    $buttonLeft = [Math]::Round(($form.ClientSize.Width - $buttonGroupWidth) / 2)
    $buttonTop = $form.ClientSize.Height - 50

    $btnConfirm.Location = New-Object System.Drawing.Point($buttonLeft, $buttonTop)
    $btnConfirm.Add_Click({ $form.Tag = $true; $form.Close() })
    $form.Controls.Add($btnConfirm)
    $form.AcceptButton = $btnConfirm

    $btnClose.Location = New-Object System.Drawing.Point(
        ($buttonLeft + $btnConfirm.Width + $buttonSpacing),
        $buttonTop
    )
    $btnClose.Add_Click({ $form.Close() })
    $form.Controls.Add($btnClose)
    $form.CancelButton = $btnClose

    $form.ShowDialog() | Out-Null
    return [bool]$form.Tag
}

# Displays a save-file dialog and returns the selected path.
function Show-SaveFileDialog {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [Parameter(Mandatory = $true)]
        [string]$Filter,
        [Parameter(Mandatory = $true)]
        [string]$DefaultFileName
    )

    Add-Type -AssemblyName System.Windows.Forms

    $saveDialog = New-Object System.Windows.Forms.SaveFileDialog
    $saveDialog.Title = $Title
    $saveDialog.Filter = $Filter
    $saveDialog.FileName = $DefaultFileName
    if ($saveDialog.ShowDialog() -eq "OK") {
        return $saveDialog.FileName
    }

    return $null
}

# Displays an open-file dialog and returns the selected path.
function Show-OpenFileDialog {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [Parameter(Mandatory = $true)]
        [string]$Filter
    )

    Add-Type -AssemblyName System.Windows.Forms

    $openDialog = New-Object System.Windows.Forms.OpenFileDialog
    $openDialog.Title = $Title
    $openDialog.Filter = $Filter
    if ($openDialog.ShowDialog() -eq "OK") {
        return $openDialog.FileName
    }

    return $null
}

# Displays a dialog for choosing whether to create or open a credentials file.
function Select-NewOrOpenFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [Parameter(Mandatory = $true)]
        [string]$Prompt
    )

    Add-Type -AssemblyName System.Windows.Forms

    $form = New-Object System.Windows.Forms.Form
    $form.Text = $Title
    $form.Size = New-Object System.Drawing.Size(300,150)
    $form.StartPosition = "CenterScreen"

    $form.Add_Shown({ $form.Activate() })

    $label = New-Object System.Windows.Forms.Label
    $label.Text = $Prompt
    $label.AutoSize = $true
    $label.TextAlign = 'TopLeft'
    $label.Location = New-Object System.Drawing.Point(20, 20)
    $form.Controls.Add($label)

    $btnNew = New-Object System.Windows.Forms.Button
    $btnNew.Text = "New"
    $btnNew.Location = New-Object System.Drawing.Point(20,60)
    $btnNew.Add_Click({ $form.Tag = "New"; $form.Close() })
    $form.Controls.Add($btnNew)

    $btnOpen = New-Object System.Windows.Forms.Button
    $btnOpen.Text = "Open"
    $btnOpen.Location = New-Object System.Drawing.Point(100,60)
    $btnOpen.Add_Click({ $form.Tag = "Open"; $form.Close() })
    $form.Controls.Add($btnOpen)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Close"
    $btnClose.Location = New-Object System.Drawing.Point(180,60)
    $btnClose.Add_Click({ $form.Tag = "Close"; $form.Close() })
    $form.Controls.Add($btnClose)

    $form.ShowDialog() | Out-Null

    return $form.Tag
}

# Odczytuje wartość typu ValueType z klucza KeyName tabeli TableName w obiekcie wczytanym wcześniej z pliku TOML (np. przez ConvertFrom-Toml)
# i zapisuje ją w zmiennej wskazanej przez [ref]; przy braku tabeli lub klucza używa wartości domyślnej,
# a z -Required (zamiast -DefaultValue) brak tabeli lub klucza jest błędem.
# W trybie String bez -AllowEmptyValue wartość klucza (lub domyślna, jeśli brak klucza)
# nie może być pusta ani składać się wyłącznie z białych znaków.
# W trybie Integer wartość klucza musi być typu Int64, a wartość domyślna typu Int32 jest przekształcana na Int64.
# W trybie Float wartość klucza (lub domyślna, jeśli brak klucza) musi być skończoną liczbą typu Double.
# Zwraca null gdy odczyt się powiódł, w przeciwnym razie kod błędu.
function Read-ConfigValue {
    [CmdletBinding(DefaultParameterSetName = 'Default')]
    param(
        [Parameter(Mandatory)][ref]$ValueOutput,   # musi wskazywać zmienną, nie właściwość obiektu
        [Parameter(Mandatory)][ValidateSet('String', 'Boolean', 'Integer', 'Float')][string]$ValueType,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ConfigFileContent,
        [Parameter(Mandatory)][string]$TableName,
        [Parameter(Mandatory)][string]$KeyName,
        [Parameter(Mandatory, ParameterSetName = 'Default')]
        [AllowNull()][AllowEmptyString()][object]$DefaultValue,
        [Parameter(Mandatory, ParameterSetName = 'Required')][switch]$Required,
        [switch]$AllowEmptyValue = $false
    )

    # W trybie innym niż String odrzuca -AllowEmptyValue, nawet gdy podano go jako $false.
    $IsString = $ValueType -eq 'String'
    if (-not $IsString -and $PSBoundParameters.ContainsKey('AllowEmptyValue')) {
        $ExitResult_local=$BTExit.ConfigArgumentConflict
        Write-LogError -LogMessage "-AllowEmptyValue cannot be used with -ValueType $ValueType." -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    $KeyMissing = $true
    $LogSuffix = ''

    # brak tabeli lub klucza oznacza użycie wartości domyślnej albo błąd przy -Required
    if ($ConfigFileContent.Contains($TableName)) {
        $TableContent = $ConfigFileContent[$TableName]
        if ( ($TableContent -is [System.Collections.Specialized.OrderedDictionary]) -eq $false ) {
            $ActualType = if ($null -eq $TableContent) { 'null' } else { $TableContent.GetType().Name }
            $ExitResult_local=$BTExit.ConfigTableType
            Write-LogError -LogMessage "Config [$TableName] must be a table; actual type: $ActualType." -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        if ($TableContent.Contains($KeyName)) {
            $Value = $TableContent[$KeyName]
            $KeyMissing = $false
        }
    }

    if ($KeyMissing) {
        # o trybie decyduje zestaw parametrów, a nie wartość przełącznika (-Required:$false nie może go wyłączyć)
        if ($PSCmdlet.ParameterSetName -eq 'Required') {
            $ExitResult_local=$BTExit.ConfigElementMissing
            Write-LogError -LogMessage "Config [$TableName] {$KeyName} is required but missing." -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }
        $Value = $DefaultValue
        if ($IsString) {
            $Value = [string]$Value
        } elseif ($ValueType -eq 'Integer' -and $Value -is [int]) {
            $Value = [long]$Value
        }
    }

    $ExpectedType = $ValueType.ToLowerInvariant()
    $TypeValid = switch ($ValueType) {
        'String'  { $Value -is [string] }
        'Boolean' { $Value -is [bool] }
        'Integer' { $Value -is [long] }
        'Float'   {
            $ExpectedType = 'finite float'
            ($Value -is [double]) -and -not ([double]::IsNaN($Value) -or [double]::IsInfinity($Value))
        }
    }
    if (-not $TypeValid) {
        $ActualType = if ($null -eq $Value) { 'null' } else { $Value.GetType().Name }
        if ($ValueType -eq 'Float' -and $Value -is [double]) {
            $ActualType = "$ActualType ($Value)"
        }
        $ValueSource = if ($KeyMissing) { 'Default for config' } else { 'Config' }
        $ExitResult_local=$BTExit.ConfigElementType
        Write-LogError -LogMessage "$ValueSource [$TableName] {$KeyName} must be a $ExpectedType; actual type: $ActualType." -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    if ($IsString -and -not $AllowEmptyValue -and [string]::IsNullOrWhiteSpace($Value)) {
        if ($KeyMissing) { $LogSuffix = ' (Default is also empty)' }
        $ExitResult_local=$BTExit.ConfigElementEmpty
        Write-LogError -LogMessage "Config [$TableName] {$KeyName} must not be empty: >$Value<$LogSuffix" -CallStackFrame:(Get-PSCallStack)[0] `
            -ErrorRecord:$null `
            -ExitResult:$ExitResult_local `
            -WriteToHost:$true
        return $ExitResult_local
    }

    $ValueOutput.Value = $Value
    if ($KeyMissing) { $LogSuffix = ' (Default)' }
    Write-Log -LogLine "Config [$TableName] {$KeyName}: >$Value<$LogSuffix" -WriteToHost:$false

    return $null
}

# Zlicza rekordy sekcji TableName w obiekcie wczytanym wcześniej z pliku TOML (np. przez ConvertFrom-Toml)
# i zapisuje wynik przez [ref] w CountOutput.
# Jeśli sekcja istnieje, musi być tablicą, a każdy jej rekord musi być typu OrderedDictionary.
# Brak sekcji i pusta tablica dają 0 bez błędu. Przy błędzie ustawia licznik na 0.
# Zwraca $null przy sukcesie lub definicję błędu.
function Read-ConfigTableCount {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ref]$CountOutput,
        [Parameter(Mandatory)][System.Collections.IDictionary]$ConfigFileContent,
        [Parameter(Mandatory)][string]$TableName
    )

    $CountOutput.Value = 0
    $Count = 0
    $LogSuffix = ''
    if ($ConfigFileContent.Contains($TableName)) {
        $TableContent = $ConfigFileContent[$TableName]
        if ($TableContent -isnot [array]) {
            $ActualType = if ($null -eq $TableContent) { 'null' } else { $TableContent.GetType().Name }
            $ExitResult_local=$BTExit.ConfigTableType
            Write-LogError -LogMessage "Config [[$TableName]] must be an array of OrderedDictionary records; actual type: $ActualType." -CallStackFrame:(Get-PSCallStack)[0] `
                -ErrorRecord:$null `
                -ExitResult:$ExitResult_local `
                -WriteToHost:$true
            return $ExitResult_local
        }

        $Count = $TableContent.Count
        for ($i = 0; $i -lt $Count; $i++) {
            $Record = $TableContent[$i]
            if ($Record -isnot [System.Collections.Specialized.OrderedDictionary]) {
                $ActualType = if ($null -eq $Record) { 'null' } else { $Record.GetType().Name }
                $ExitResult_local=$BTExit.ConfigTableType
                Write-LogError -LogMessage "Config [[$TableName]] record $($i + 1) must be an OrderedDictionary; actual type: $ActualType." -CallStackFrame:(Get-PSCallStack)[0] `
                    -ErrorRecord:$null `
                    -ExitResult:$ExitResult_local `
                    -WriteToHost:$true
                return $ExitResult_local
            }
        }
    } else {
        $LogSuffix = ' (Not defined)'
    }

    $CountOutput.Value = $Count
    Write-Log -LogLine "Config [[$TableName]] record count: >$Count<$LogSuffix" -WriteToHost:$false

    return $null
}

# Bez jawnego Export-ModuleMember, zmienna BTCommon nie zostaje wyeksportowana do sesji wywołującej, mimo wpisu w VariablesToExport manifestu
Export-ModuleMember `
    -Function @(
        'Initialize-BTCommon', 
        'Exit-Pause', 
        'Write-Log',
        'Write-LogError',
        'Get-ShutdownEventsSinceBoot',
        'Test-ShutdownPending',
        'Open-CoordinatorLockFile',
        'Close-CoordinatorLockFile',
        'Open-SessionLockFile',
        'Close-SessionLockFile',
        'Initialize-SessionTemporaryDirectory',
        'Remove-SessionTemporaryDirectory',
        'Get-ElapsedDurationString', 
        'Format-ByteSizeString',
        'Get-Timestamp',
        'Show-MessageDialog',
        'Show-ConfirmationDialog',
        'Show-SaveFileDialog',
        'Show-OpenFileDialog',
        'Select-NewOrOpenFile',
        'Read-ConfigValue',
        'Read-ConfigTableCount'
    ) `
    -Variable @(
        'BTExit',
        'BTCommon'
    )
