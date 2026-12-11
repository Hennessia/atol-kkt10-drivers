# install_atol.ps1 — автоматическая установка драйвера АТОЛ ККТ 10 и смена СНО по умолчанию на ОСН
# Запуск: PowerShell от имени администратора
#   powershell -ExecutionPolicy Bypass -File install_atol.ps1
# Параметры:
#   -SnoValue 1   (какую СНО ставить; 1=ОСН, 2=УСН доход, 4=УСН д-р, 16=ЕСН, 32=ПСН; 0 = пропустить смену СНО)
#   -SkipInstall  (не устанавливать/обновлять драйвер, только СНО)
# Python не требуется: смена СНО выполняется через COM-объект драйвера (AddIn.Fptr10).
param(
    [int]$SnoValue = 1,
    [switch]$SkipInstall
)

$ErrorActionPreference = 'Stop'
$Installer = "$env:TEMP\kkt10-setup.exe"
$Url = 'https://github.com/Hennessia/atol-kkt10-drivers/releases/download/v10.10.9.23/kkt10-setup.exe'
$RegKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Драйвер ККТ v.10'

# Числовые константы драйвера (fptr10.h)
$P_MODEL_NAME = 65603; $P_SERIAL = 65559; $P_FN_PRESENT = 65707
$P_SETTING_ID = 65650; $P_SETTING_VALUE = 65651

$TaxNames = @{0='Не выбрана'; 1='Общая (ОСН)'; 2='УСН доход'; 4='УСН доход-расход'; 16='ЕСН'; 32='ПСН'}

function Fail($msg) { Write-Host "FAIL: $msg" -ForegroundColor Red; exit 1 }

function Read-Sno($f) {
    $f.setParam($P_SETTING_ID, 50)
    $f.readDeviceSetting()
    return $f.getParamInt($P_SETTING_VALUE)
}

# --- Проверка прав администратора (High Integrity Level S-1-16-12288) ---
$isAdmin = (& "$env:SystemRoot\System32\whoami.exe" /groups | Select-String 'S-1-16-12288').Count -gt 0
if (-not $isAdmin) { Fail 'запустите сценарий от имени администратора' }

# --- 1. Установка драйвера ---
if (-not $SkipInstall) {
    $installed = $null
    try { $installed = (Get-ItemProperty $RegKey -ErrorAction Stop).DisplayVersion } catch {}
    Write-Host "Установленная версия: $(if ($installed) { $installed } else { 'нет' })"

    if ($installed -eq '10.10.9.23') {
        Write-Host 'Драйвер 10.10.9.23 уже установлен — скачивание и установка пропускаются'
    } else {
        Write-Host "Скачивание $Url ..."
        & curl.exe -L --ssl-no-revoke -o $Installer $Url
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Installer)) { Fail "скачивание не удалось (код $LASTEXITCODE)" }

        Write-Host 'Тихая установка (/S /AcceptLicense)...'
        $p = Start-Process $Installer -ArgumentList '/S', '/AcceptLicense' -Wait -PassThru
        Remove-Item $Installer -Force -ErrorAction SilentlyContinue
        if ($p.ExitCode -ne 0) { Fail "установка завершилась с кодом $($p.ExitCode) (10=лицензия, 740=нужен админ, 741=32-битная ОС)" }

        $installed = (Get-ItemProperty $RegKey -ErrorAction SilentlyContinue).DisplayVersion
        Write-Host "Установлена версия: $installed"
    }
} else {
    Write-Host 'Установка драйвера пропущена (-SkipInstall)'
}

if (-not (Test-Path "$env:ProgramFiles\ATOL\Drivers10\KKT\bin\fptr10.dll")) {
    Fail 'драйвер не найден после установки'
}

# --- 2. Смена СНО по умолчанию (COM-объект драйвера, Python не нужен) ---
if ($SnoValue -gt 0) {
    Write-Host "Установка СНО по умолчанию = $SnoValue ..."
    try {
        $f = New-Object -ComObject AddIn.Fptr10
    } catch {
        Fail 'COM-объект AddIn.Fptr10 не создан — драйвер установлен и зарегистрирован?'
    }
    try {
        $f.set_single_setting('Model', '0')
        $f.set_single_setting('Port', '0')
        $f.open()
        if (-not $f.isOpened()) { Fail 'ККТ не подключена (auto-поиск не нашёл кассу)' }

        Write-Host ('ККТ: ' + $f.get_param_string($P_MODEL_NAME) + ' сер.№ ' + $f.get_param_string($P_SERIAL))

        if (-not $f.get_param_bool($P_FN_PRESENT)) {
            Write-Host 'SNO-SKIP: в ККТ нет фискального накопителя, смена СНО не требуется'
        } else {
            $old = Read-Sno $f
            Write-Host ("СНО: было {0} ({1})" -f $old, $TaxNames[[int]$old])
            if ([int]$old -ne $SnoValue) {
                $f.setParam($P_SETTING_ID, 50)
                $f.setParam($P_SETTING_VALUE, $SnoValue)
                if ($f.writeDeviceSetting() -ne 0) { Fail ('запись настройки: код ' + $f.errorCode() + ' ' + $f.errorDescription()) }
                $f.commitSettings()
                $f.close(); $f.open()   # перечитать из ККТ после переподключения
                $new = Read-Sno $f
                Write-Host ("СНО: стало {0} ({1})" -f $new, $TaxNames[[int]$new])
                if ([int]$new -ne $SnoValue) { Fail 'СНО не сохранилось после записи' }
            } else {
                Write-Host 'СНО уже установлено, изменение не требуется'
            }
        }
    } finally {
        $f.close()
    }
} else {
    Write-Host 'Смена СНО пропущена (-SnoValue 0)'
}

Write-Host 'ГОТОВО: драйвер установлен, СНО по умолчанию задано.' -ForegroundColor Green
