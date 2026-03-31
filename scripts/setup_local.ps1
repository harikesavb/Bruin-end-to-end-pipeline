Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

python -m pip install --upgrade pip
python -m pip install -r requirements.txt

if (-not (Test-Path ".bruin.yml")) {
  Copy-Item ".bruin.yml.example" ".bruin.yml"
}

python scripts/generate_seeds.py

