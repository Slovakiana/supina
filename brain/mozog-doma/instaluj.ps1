# Inštalácia Mozgu Šupiny na Windows (grafická karta NVIDIA, napr. RTX 3060 Ti).
# Spustenie: pravý klik na tento súbor → „Run with PowerShell“
# alebo v PowerShell:  powershell -ExecutionPolicy Bypass -File instaluj.ps1
$ErrorActionPreference = "Stop"
$brain = Split-Path -Parent $PSScriptRoot
Set-Location $brain
Write-Host "== Mozog Šupiny: inštalácia do $brain" -ForegroundColor Cyan

# 1) Python 3.12
$py = $null
try { & py -3.12 --version *> $null; if ($LASTEXITCODE -eq 0) { $py = "py -3.12" } } catch {}
if (-not $py) {
  Write-Host "Python 3.12 chýba. Inštalujem cez winget…" -ForegroundColor Yellow
  winget install -e --id Python.Python.3.12 --accept-source-agreements --accept-package-agreements
  $py = "py -3.12"
}

# 2) Vlastné virtuálne prostredie (nič nemení v systéme)
if (-not (Test-Path ".venv-mozog")) { Invoke-Expression "$py -m venv .venv-mozog" }
$vpy = Join-Path $brain ".venv-mozog\Scripts\python.exe"
& $vpy -m pip install --upgrade pip

# 3) PyTorch s podporou grafickej karty (CUDA 12.4)
& $vpy -m pip install torch torchvision --index-url https://download.pytorch.org/whl/cu124
& $vpy -m pip install -r requirements-home.txt

# 4) Modely na vyrezanie ryby (OWLv2, SAM 2; licencia Apache 2.0) – stiahnu sa raz
& $vpy -c "from huggingface_hub import snapshot_download as s; [s(m, allow_patterns=['*.json','*.safetensors','*.txt']) for m in ['google/owlv2-base-patch16-ensemble','facebook/sam2.1-hiera-small']]"

# 5) Druhé oči: váhy ALIKED a LightGlue (overené odtlačkom SHA-256) – stiahnu sa raz
& $vpy -c "from supina_home.deep import ensure_weights; ensure_weights()"

# 6) Kontrola grafickej karty
& $vpy -c "import torch; print('Grafická karta:', torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'NENAŠLA SA – pobeží to na procesore (pomalšie)')"

Write-Host ""
Write-Host "Hotovo. Ďalší krok: dvojklik na 1-zaklad.bat (naučí základ, raz, ~15 min)." -ForegroundColor Green
