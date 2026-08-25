# =============================================================================
# UCCX Callback Middleware - Windows Server 2022 Setup Script
# =============================================================================
# Run this script as Administrator in PowerShell
# =============================================================================

param(
    [string]$InstallPath = "C:\uccxcallbackapi",
    [string]$NodePath = "C:\Program Files\nodejs\node.exe",
    [int]$Port = 3000,
    [string]$TaskName = "UCCXCallbackAPI"
)

$ErrorActionPreference = "Stop"

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "UCCX Callback Middleware Setup" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

# =============================================================================
# Step 1: Verify Node.js is installed
# =============================================================================
Write-Host "[1/6] Checking Node.js installation..." -ForegroundColor Yellow

if (-not (Test-Path $NodePath)) {
    Write-Error "Node.js not found at $NodePath. Please install Node.js LTS from https://nodejs.org/"
    exit 1
}

$nodeVersion = & $NodePath --version
Write-Host "  Node.js found: $nodeVersion" -ForegroundColor Green

# =============================================================================
# Step 2: Create installation directory
# =============================================================================
Write-Host "[2/6] Creating installation directory..." -ForegroundColor Yellow

if (-not (Test-Path $InstallPath)) {
    New-Item -ItemType Directory -Path $InstallPath -Force | Out-Null
    Write-Host "  Created: $InstallPath" -ForegroundColor Green
} else {
    Write-Host "  Directory already exists: $InstallPath" -ForegroundColor Green
}

# =============================================================================
# Step 3: Copy application files
# =============================================================================
Write-Host "[3/6] Copying application files..." -ForegroundColor Yellow

# Note: This script assumes server.js and package.json are in the same directory
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

if (Test-Path "$scriptDir\server.js") {
    Copy-Item "$scriptDir\server.js" "$InstallPath\server.js" -Force
    Write-Host "  Copied: server.js" -ForegroundColor Green
} else {
    Write-Warning "  server.js not found in script directory. Please copy manually to $InstallPath"
}

if (Test-Path "$scriptDir\package.json") {
    Copy-Item "$scriptDir\package.json" "$InstallPath\package.json" -Force
    Write-Host "  Copied: package.json" -ForegroundColor Green
} else {
    Write-Warning "  package.json not found in script directory. Please copy manually to $InstallPath"
}

# =============================================================================
# Step 4: Install npm dependencies
# =============================================================================
Write-Host "[4/6] Installing Node.js dependencies..." -ForegroundColor Yellow

Set-Location $InstallPath

if (Test-Path "$InstallPath\package.json") {
    & npm install
    if ($LASTEXITCODE -ne 0) {
        Write-Error "npm install failed. Check Node.js installation and network connectivity."
        exit 1
    }
    Write-Host "  Dependencies installed successfully" -ForegroundColor Green
} else {
    Write-Warning "  package.json not found. Skipping npm install."
}

# =============================================================================
# Step 5: Configure Windows Firewall
# =============================================================================
Write-Host "[5/6] Configuring Windows Firewall..." -ForegroundColor Yellow

$firewallRule = Get-NetFirewallRule -DisplayName "UCCX Callback API" -ErrorAction SilentlyContinue
if (-not $firewallRule) {
    New-NetFirewallRule -DisplayName "UCCX Callback API" -Direction Inbound -LocalPort $Port -Protocol TCP -Action Allow | Out-Null
    Write-Host "  Firewall rule created for port $Port" -ForegroundColor Green
} else {
    Write-Host "  Firewall rule already exists" -ForegroundColor Green
}

# =============================================================================
# Step 6: Create Scheduled Task
# =============================================================================
Write-Host "[6/6] Creating Scheduled Task..." -ForegroundColor Yellow

$existingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($existingTask) {
    Write-Host "  Task already exists. Stopping and updating..." -ForegroundColor Yellow
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}

$action = New-ScheduledTaskAction -Execute $NodePath -Argument "$InstallPath\server.js" -WorkingDirectory $InstallPath
$trigger = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -RestartCount 99 `
    -RestartInterval (New-TimeSpan -Minutes 1) `
    -RunOnlyIfNetworkAvailable

$principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null

# Start the task immediately
Start-ScheduledTask -TaskName $TaskName
Start-Sleep -Seconds 3

# Verify
$task = Get-ScheduledTask -TaskName $TaskName
$process = Get-Process -Name "node" -ErrorAction SilentlyContinue

if ($task -and $process) {
    Write-Host "  Task created and running successfully" -ForegroundColor Green
} else {
    Write-Warning "  Task created but process may not be running. Check Event Viewer for errors."
}

# =============================================================================
# Verification
# =============================================================================
Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "Setup Complete!" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Installation Path:  $InstallPath"
Write-Host "Database:           $InstallPath\callbacks.db"
Write-Host "Port:               $Port"
Write-Host "Task Name:          $TaskName"
Write-Host ""
Write-Host "Test commands:"
Write-Host "  Health:  Invoke-RestMethod -Uri 'http://localhost:$Port/health' -Method GET"
Write-Host "  API:     Invoke-RestMethod -Uri 'http://localhost:$Port/api/callbacks' -Method GET -Headers @{Authorization='Basic dWNjeDpDYWxsYmFjazIwMjYh'}"
Write-Host ""
Write-Host "To check status:"
Write-Host "  Get-ScheduledTask -TaskName $TaskName"
Write-Host "  Get-Process -Name node"
Write-Host ""
Write-Host "To restart:"
Write-Host "  Stop-ScheduledTask -TaskName $TaskName"
Write-Host "  Start-ScheduledTask -TaskName $TaskName"
Write-Host ""
Write-Host "To view logs:"
Write-Host "  Get-Content $InstallPath\err.log -Tail 20 -ErrorAction SilentlyContinue"
Write-Host ""
