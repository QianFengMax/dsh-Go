# Replaces the x64 prebuilts that sherpa_onnx_windows 1.13.4 ships with the
# ARM64 build of the same version, in the resolved pub-cache copy.
# Runs after `flutter pub get`, before the CMake configure that bundles them.
param([string]$App = (Join-Path $PSScriptRoot '../app'))
$ErrorActionPreference = 'Stop'

$cfgPath = Join-Path $App '.dart_tool/package_config.json'
if (-not (Test-Path -LiteralPath $cfgPath)) { throw "no $cfgPath; run flutter pub get first" }
$cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
$entry = @($cfg.packages) | Where-Object { $_.name -eq 'sherpa_onnx_windows' } | Select-Object -First 1
if (-not $entry) { throw 'sherpa_onnx_windows is not among the resolved packages' }
if ($entry.rootUri -notmatch '^file:') { throw "unexpected rootUri: $($entry.rootUri)" }

$pkgRoot = [System.Uri]::UnescapeDataString(($entry.rootUri -replace '^file:(//)?', ''))
if ($pkgRoot -match '^/[A-Za-z]:') { $pkgRoot = $pkgRoot.Substring(1) }
$windowsDir = Join-Path ($pkgRoot -replace '/', '\') 'windows'
if (-not (Test-Path -LiteralPath $windowsDir)) { throw "no windows/ directory at $windowsDir" }
"sherpa_onnx_windows windows dir: $windowsDir"

function Get-Machine([string]$path) {
  $fs = [System.IO.File]::OpenRead($path)
  try {
    $br = [System.IO.BinaryReader]::new($fs)
    $fs.Position = 0x3C
    $pe = $br.ReadInt32()
    if ($pe -le 0) { return 'not-pe' }
    $fs.Position = $pe + 4
    [Convert]::ToString($br.ReadUInt16(), 16)
  } finally { $fs.Dispose() }
}

$names = @('sherpa-onnx-c-api.dll', 'sherpa-onnx-cxx-api.dll', 'onnxruntime.dll', 'onnxruntime_providers_shared.dll')
$needSwap = @()
foreach ($n in $names) {
  $f = Join-Path $windowsDir $n
  if (-not (Test-Path -LiteralPath $f)) { $needSwap += "$n missing" }
  elseif ((Get-Machine $f) -ne 'aa64') { $needSwap += "$n is 0x$(Get-Machine $f)" }
}
if ($needSwap.Count -eq 0) {
  'sherpa-onnx prebuilts are already ARM64'
  return
}
"swapping: " + ($needSwap -join '; ')

$url = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.13.4/sherpa-onnx-v1.13.4-win-arm64-shared-MD-Release-lib.tar.bz2'
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) 'dsh-go-sherpa-arm64'
if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$tbz = Join-Path $tmp 'lib.tar.bz2'
curl.exe -fL --retry 5 --retry-delay 10 --retry-all-errors -o $tbz $url
if ($LASTEXITCODE -ne 0) { throw 'sherpa-onnx arm64 download failed' }
tar.exe -xjf $tbz -C $tmp
if ($LASTEXITCODE -ne 0) { throw 'sherpa-onnx arm64 extract failed' }
$lib = @(Get-ChildItem -LiteralPath $tmp -Recurse -Directory -Filter 'lib') | Select-Object -First 1
if (-not $lib) { throw 'no lib/ directory in the sherpa-onnx arm64 archive' }

foreach ($n in $names) {
  $from = Join-Path $lib.FullName $n
  if (-not (Test-Path -LiteralPath $from)) { throw "the arm64 archive is missing $n" }
  $m = Get-Machine $from
  if ($m -ne 'aa64') { throw "$n in the arm64 archive is 0x$m" }
  Copy-Item -LiteralPath $from -Destination (Join-Path $windowsDir $n) -Force
  "replaced $n"
}
Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
'sherpa-onnx arm64 prebuilts in place'