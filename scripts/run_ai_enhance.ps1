param(
  [string]$TargetPath = "assets"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

bruin ai enhance --codex $TargetPath
