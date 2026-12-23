# Builds the Windows download: an installer (.msi) for Voice Lab.
#
#   powershell -ExecutionPolicy Bypass -File windows\installer\build_msi.ps1
#
# Needs what "flutter build windows" needs, plus the .NET SDK 8 or newer
# (https://dotnet.microsoft.com/download). It fetches WiX, the tool that makes
# the installer, by itself.
$ErrorActionPreference = 'Stop'
# 5.0.2 is the last WiX release without a maintenance fee agreement.
$wixVersion = '5.0.2'

$here = $PSScriptRoot
$root = (Resolve-Path "$here\..\..").Path
$out = "$root\build\installer\windows"
$stage = "$out\app"

function Invoke-Checked([string]$what, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit code $LASTEXITCODE)" }
}

$match = Select-String -Path "$root\pubspec.yaml" -Pattern '^version:\s*(\d+\.\d+\.\d+)\+'
if (-not $match) { throw 'No version found in pubspec.yaml' }
$version = $match.Matches[0].Groups[1].Value
$msi = "$out\VoiceLab-${version}_Windows-x64.msi"

Set-Location $root
Invoke-Checked 'flutter build windows' { flutter build windows --release }

# Start from an empty folder, so nothing from an earlier build gets in.
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item $stage -ItemType Directory -Force | Out-Null
Copy-Item "$root\build\windows\x64\runner\Release\*" $stage -Recurse

# The app needs Microsoft's C++ runtime, which not every PC has. Shipping it next
# to the app saves people from installing it themselves.
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -property installationPath
$runtime = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory |
  Sort-Object { [version]$_.Parent.Parent.Name } | Select-Object -Last 1
if (-not $runtime) { throw 'The C++ runtime was not found in Visual Studio' }
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item (Join-Path $runtime.FullName $dll) $stage
}

# The wizard shows the license, which it only reads as RTF.
$text = [IO.File]::ReadAllText("$root\LICENSE", [Text.Encoding]::UTF8) -replace "`r", ''
$body = [Text.StringBuilder]::new()
foreach ($char in $text.ToCharArray()) {
  $code = [int]$char
  if ($char -eq "`n") { [void]$body.Append("\par`r`n") }
  elseif ('\{}'.Contains($char)) { [void]$body.Append("\$char") }
  elseif ($code -gt 127) { [void]$body.Append("\u$code`?") }
  else { [void]$body.Append($char) }
}
$rtf = "$out\license.rtf"
"{\rtf1\ansi\deff0{\fonttbl{\f0 Segoe UI;}}\fs18 $body}" | Set-Content $rtf -Encoding ascii

Push-Location $out
try {
  $wix = "$out\tools\wix.exe"
  if (-not (Test-Path $wix)) {
    Invoke-Checked 'Installing WiX' {
      dotnet tool install wix --version $wixVersion --tool-path "$out\tools"
    }
  }
  Invoke-Checked 'Adding the WiX wizard pages' {
    & $wix extension add "WixToolset.UI.wixext/$wixVersion"
  }
  Invoke-Checked 'Building the installer' {
    & $wix build "$here\voice_lab.wxs" -arch x64 -ext WixToolset.UI.wixext -pdbtype none `
      -d "Version=$version" -d "AppDir=$stage" -d "InstallerDir=$here" -d "LicenseRtf=$rtf" `
      -d "IconFile=$root\windows\runner\resources\app_icon.ico" -o $msi
  }
}
finally { Pop-Location }

$size = [math]::Round((Get-Item $msi).Length / 1MB)
Write-Host "Built $msi ($size MB)"
