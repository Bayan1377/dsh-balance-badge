<#
.SYNOPSIS
    Устанавливает бейдж баланса (dsh-balance-badge) в профиль DSH.

.DESCRIPTION
    Делает три вещи:
      1) кладёт код пакета в %USERPROFILE%\.dsh\profiles\node_modules\@bayan1377\dsh-balance-badge
         (через git, а если git нет — скачивает ZIP с GitHub);
      2) подключает пакет к профилю: зависимость + имя в dsh.profile.bundles,
         package.json профиля предварительно копируется в .bak-файл;
      3) подсказывает перезапустить DSH — новый пакет попадает в граф загрузчика
         только при старте.

    Скрипт можно запускать повторно: он обновляет код и не плодит дубли в списке.

.PARAMETER DshHome
    Каталог DSH. По умолчанию %USERPROFILE%\.dsh. Нужен для проверок на копии профиля.

.PARAMETER Profile
    Имя профиля. По умолчанию desktop.

.PARAMETER FromLocal
    Не скачивать с GitHub, а взять файлы из папки, где лежит этот install.ps1.
    Нужен, когда ZIP распаковали руками (антивирус или прокси не дают git/сеть).

.EXAMPLE
    irm https://raw.githubusercontent.com/Bayan1377/dsh-balance-badge/main/install.ps1 | iex

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1
#>
param(
    [string]$DshHome = (Join-Path $env:USERPROFILE '.dsh'),
    [string]$Profile = 'desktop',
    [switch]$FromLocal
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$PkgName  = '@bayan1377/dsh-balance-badge'
$PkgLeaf  = 'dsh-balance-badge'
$PkgScope = '@bayan1377'
$RepoUrl  = 'https://github.com/Bayan1377/dsh-balance-badge.git'
$ZipUrl   = 'https://codeload.github.com/Bayan1377/dsh-balance-badge/zip/refs/heads/main'

$profiles = Join-Path $DshHome 'profiles'
$profDir  = Join-Path $profiles $Profile
$profPkg  = Join-Path $profDir 'package.json'
$pkgDir   = Join-Path $profiles "node_modules\$PkgScope\$PkgLeaf"
$linkDir  = Join-Path $profDir "node_modules\$PkgScope\$PkgLeaf"

if (-not (Test-Path -LiteralPath $profPkg)) {
    throw "Не найден профиль DSH: $profPkg. Установлен ли DeepSeek Harness и запускался ли он хотя бы раз?"
}

# git пишет прогресс в stderr: при ErrorActionPreference=Stop это выглядит как
# авария скрипта. На время вызова нативный вывод глушим и смотрим код возврата.
function Invoke-Git {
    param([string[]]$ArgList)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $output = & git @ArgList 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    return [pscustomobject]@{ Code = $code; Output = ($output -join "`n") }
}

Write-Host "1/3  Код пакета → $pkgDir" -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $pkgDir) | Out-Null

if ($FromLocal) {
    # ZIP, распакованный руками: берём файлы из папки, где лежит этот скрипт.
    $src = $PSScriptRoot
    if (-not $src) { throw '-FromLocal работает только при запуске файла install.ps1 с диска.' }
    if (-not (Test-Path -LiteralPath (Join-Path $src 'package.json'))) { throw "В папке $src нет package.json — это не папка пакета." }
    New-Item -ItemType Directory -Force -Path $pkgDir | Out-Null
    $samePlace = ($src.TrimEnd('\') -ieq $pkgDir.TrimEnd('\'))
    if (-not $samePlace) {
        Get-ChildItem -LiteralPath $src -Force |
            Where-Object { $_.Name -notin @('.git', 'node_modules', '.gitignore') } |
            ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $pkgDir -Recurse -Force }
    }
    Write-Host '     файлы взяты из локальной папки' -ForegroundColor DarkGray
} elseif (Test-Path -LiteralPath (Join-Path $pkgDir '.git')) {
    $fetch = Invoke-Git @('-C', $pkgDir, 'fetch', '--depth', '1', 'origin', 'main')
    $reset = Invoke-Git @('-C', $pkgDir, 'reset', '--hard', 'origin/main')
    if ($fetch.Code -ne 0 -or $reset.Code -ne 0) {
        throw ("git: обновление не удалось (коды {0}/{1}).`n{2}" -f $fetch.Code, $reset.Code, $reset.Output)
    }
    Write-Host '     код обновлён' -ForegroundColor DarkGray
} elseif (Get-Command git -ErrorAction SilentlyContinue) {
    if (Test-Path -LiteralPath $pkgDir) { Remove-Item -LiteralPath $pkgDir -Recurse -Force }
    $clone = Invoke-Git @('clone', '--depth', '1', $RepoUrl, $pkgDir)
    if ($clone.Code -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $pkgDir 'package.json'))) {
        throw ("git clone не удался (код {0}) — проверьте сеть и доступ к GitHub.`n{1}" -f $clone.Code, $clone.Output)
    }
    Write-Host '     скачано через git' -ForegroundColor DarkGray
} else {
    # Запасной путь: git не установлен — берём ZIP.
    Write-Host '     git не найден, качаю ZIP с GitHub' -ForegroundColor DarkGray
    $tmp = Join-Path $env:TEMP ('dsh-balance-badge-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    $zip = Join-Path $tmp 'pkg.zip'
    Invoke-WebRequest -UseBasicParsing -Uri $ZipUrl -OutFile $zip -TimeoutSec 60
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
    $inner = Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1
    if (-not $inner) { throw 'В архиве с GitHub нет папки пакета.' }
    if (Test-Path -LiteralPath $pkgDir) { Remove-Item -LiteralPath $pkgDir -Recurse -Force }
    Move-Item -LiteralPath $inner.FullName -Destination $pkgDir
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host '     скачано ZIP-архивом' -ForegroundColor DarkGray
}

Write-Host "2/3  Подключение к профилю «$Profile»" -ForegroundColor Cyan
$backup = "$profPkg.bak-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
Copy-Item -LiteralPath $profPkg -Destination $backup -Force
Write-Host "     копия профиля: $backup" -ForegroundColor DarkGray

$raw = [System.IO.File]::ReadAllText($profPkg)
try { $json = $raw | ConvertFrom-Json } catch { throw "package.json профиля не читается как JSON: $($_.Exception.Message)" }

if (-not $json.dependencies) {
    $json | Add-Member -NotePropertyName dependencies -NotePropertyValue ([pscustomobject]@{}) -Force
}
$linkSpec = "link:../node_modules/$PkgScope/$PkgLeaf"
if ($json.dependencies.PSObject.Properties.Name -contains $PkgName) {
    $json.dependencies.$PkgName = $linkSpec
} else {
    $json.dependencies | Add-Member -NotePropertyName $PkgName -NotePropertyValue $linkSpec -Force
}

if (-not $json.dsh) { $json | Add-Member -NotePropertyName dsh -NotePropertyValue ([pscustomobject]@{}) -Force }
if (-not $json.dsh.profile) { $json.dsh | Add-Member -NotePropertyName profile -NotePropertyValue ([pscustomobject]@{}) -Force }
$bundles = @($json.dsh.profile.bundles | Where-Object { $_ })
if ($bundles -notcontains $PkgName) { $bundles += $PkgName }
$json.dsh.profile | Add-Member -NotePropertyName bundles -NotePropertyValue $bundles -Force

# Без BOM: JSON с меткой BOM не читается загрузчиком Node.
$text = ($json | ConvertTo-Json -Depth 20) + "`n"
[System.IO.File]::WriteAllText($profPkg, $text, (New-Object System.Text.UTF8Encoding($false)))

# Точка входа пакета в node_modules профиля — ссылка-переходник, как у остальных локальных плагинов.
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $linkDir) | Out-Null
if (-not (Test-Path -LiteralPath $linkDir)) {
    New-Item -ItemType Junction -Path $linkDir -Target $pkgDir | Out-Null
    Write-Host '     ссылка профиля создана' -ForegroundColor DarkGray
}

Write-Host "3/3  Готово" -ForegroundColor Green
Write-Host '     Перезапустите DeepSeek Harness полностью (не только окно), затем посмотрите' -ForegroundColor Yellow
Write-Host '     подвал левой панели: рядом с шестерёнкой появится сумма баланса.' -ForegroundColor Yellow
Write-Host "     Откат: верните $backup на место package.json (и уберите $PkgName из bundles)." -ForegroundColor DarkGray
