param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('service', 'meeting', 'visitor', 'time', 'training', 'gate_pass', 'five_s', 'survey', 'expense', 'project', 'intranet', 'vote', 'pos', 'sales', 'evaluation', 'patrol', 'digital_checklist', 'rental', 'booking', 'pet', 'site', 'purchasing', 'paperless')]
    [string]$Module,

    [ValidateSet('unassigned', 'core', 'business', 'center-service', 'meeting', 'visitor', 'time', 'training', 'gate_pass', 'five_s', 'survey', 'expense', 'project', 'intranet', 'vote', 'pos', 'sales', 'evaluation', 'rental', 'booking', 'pet', 'purchasing', 'paperless')]
    [string]$Role
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

function Invoke-Checked {
    param([string]$Label, [scriptblock]$Command)
    Write-Host "[$Label]"
    $global:LASTEXITCODE = $null
    & $Command
    if (-not $? -or ($null -ne $LASTEXITCODE -and $LASTEXITCODE -ne 0)) {
        $exitCode = if ($null -eq $LASTEXITCODE) { 'unknown' } else { $LASTEXITCODE }
        throw "$Label failed with exit code $exitCode"
    }
}

Push-Location $repoRoot
try {
    Write-Host '[Machine ownership boundary]'
    $boundaryArguments = @{ Module = $Module }
    if (-not [string]::IsNullOrWhiteSpace($Role)) {
        $boundaryArguments.Role = $Role
    }
    & (Join-Path $PSScriptRoot 'check-machine-boundaries.ps1') @boundaryArguments
    Invoke-Checked 'Center host port configuration' {
        $machineConfigPath = Join-Path $repoRoot 'local.machine.json'
        if (-not (Test-Path $machineConfigPath)) {
            if ([string]::Equals($env:CI, 'true', [System.StringComparison]::OrdinalIgnoreCase)) {
                Write-Warning 'local.machine.json not found in CI; Center host port check skipped.'
                return
            }
            throw 'local.machine.json not found. Create it using docs/architecture/MULTI_MACHINE_RUNBOOK.md before verification.'
        }

        $machineConfig = Get-Content $machineConfigPath -Raw | ConvertFrom-Json
        if ([int]$machineConfig.webPort -ne 8080 -or [int]$machineConfig.apiPort -ne 5080) {
            throw 'Center host must use webPort 8080 and apiPort 5080.'
        }
    }
    Invoke-Checked 'Git diff check' { git diff --check }
    Invoke-Checked 'Center-only host guard' {
        $legacyHosts = @(
            'projects\service\laoo_service_api',
            'projects\meeting\laoo_meeting_api',
            'projects\visitor\laoo_visitor_api',
            'projects\time\laoo_time_api',
            'projects\training\laoo_training_api',
            'projects\service\lib\main.dart',
            'projects\meeting\lib\main.dart',
            'projects\visitor\lib\main.dart',
            'projects\time\lib\main.dart',
            'projects\training\lib\main.dart',
            'projects\intranet\lib\main.dart',
            'projects\vote\lib\main.dart'
        ) | Where-Object { Test-Path (Join-Path $repoRoot $_) }
        if ($legacyHosts.Count -gt 0) {
            throw "Standalone hosts are not allowed: $($legacyHosts -join ', ')"
        }
    }
    Invoke-Checked 'Center Flutter analyze' { flutter analyze --no-fatal-warnings --no-fatal-infos }
    Invoke-Checked 'Center Flutter test' { flutter test }
    Invoke-Checked 'Center API Release build' { dotnet build .\laoo_api\laoo_api.csproj -c Release }

    $moduleRoot = Join-Path $repoRoot "projects\$Module"
    if (Test-Path (Join-Path $moduleRoot 'pubspec.yaml')) {
        Push-Location $moduleRoot
        try {
            Invoke-Checked "$Module Flutter analyze" { flutter analyze --no-fatal-warnings --no-fatal-infos }
            Invoke-Checked "$Module Flutter test" { flutter test }
        }
        finally { Pop-Location }
    }
    else {
        Write-Host "[$Module Flutter checks skipped: no projects/$Module/pubspec.yaml yet]"
    }

    $apiModule = switch ($Module) {
        'service' { 'projects\service\packages\dotnet\Laoo.Service.Module\Laoo.Service.Module.csproj' }
        'meeting' { 'projects\meeting\packages\dotnet\Laoo.Meeting.Module\Laoo.Meeting.Module.csproj' }
        'visitor' { 'projects\visitor\packages\dotnet\Laoo.Visitor.Module\Laoo.Visitor.Module.csproj' }
        'time' { 'projects\time\packages\dotnet\Laoo.Time.Module\Laoo.Time.Module.csproj' }
        'training' { 'projects\training\packages\dotnet\Laoo.Training.Module\Laoo.Training.Module.csproj' }
        'gate_pass' { 'projects\gate_pass\packages\dotnet\Laoo.GatePass.Module\Laoo.GatePass.Module.csproj' }
        'five_s' { 'projects\five_s\packages\dotnet\Laoo.FiveS.Module\Laoo.FiveS.Module.csproj' }
        'survey' { 'projects\survey\packages\dotnet\Laoo.Survey.Module\Laoo.Survey.Module.csproj' }
        'expense' { 'projects\expense\packages\dotnet\Laoo.Expense.Module\Laoo.Expense.Module.csproj' }
        'project' { 'projects\project\packages\dotnet\Laoo.Project.Module\Laoo.Project.Module.csproj' }
        'intranet' { 'projects\intranet\packages\dotnet\Laoo.Intranet.Module\Laoo.Intranet.Module.csproj' }
        'vote' { 'projects\vote\packages\dotnet\Laoo.Vote.Module\Laoo.Vote.Module.csproj' }
        'pos' { 'projects\pos\packages\dotnet\Laoo.Pos.Module\Laoo.Pos.Module.csproj' }
        'sales' { 'projects\sales\packages\dotnet\Laoo.Sales.Module\Laoo.Sales.Module.csproj' }
        'evaluation' { 'projects\evaluation\packages\dotnet\Laoo.Evaluation.Module\Laoo.Evaluation.Module.csproj' }
        'patrol' { 'projects\patrol\packages\dotnet\Laoo.Patrol.Module\Laoo.Patrol.Module.csproj' }
        'digital_checklist' { 'projects\digital_checklist\packages\dotnet\Laoo.DigitalChecklist.Module\Laoo.DigitalChecklist.Module.csproj' }
        'booking' { 'projects\booking\packages\dotnet\Laoo.Booking.Module\Laoo.Booking.Module.csproj' }
        'rental' { 'projects\rental\packages\dotnet\Laoo.Rental.Module\Laoo.Rental.Module.csproj' }
        'pet' { 'projects\pet\packages\dotnet\Laoo.Pet.Module\Laoo.Pet.Module.csproj' }
        'site' { 'projects\site\packages\dotnet\Laoo.Site.Module\Laoo.Site.Module.csproj' }
        'paperless' { 'projects\paperless\packages\dotnet\Laoo.Paperless.Module\Laoo.Paperless.Module.csproj' }
        'purchasing' { 'projects\purchasing\packages\dotnet\Laoo.Purchasing.Module\Laoo.Purchasing.Module.csproj' }
    }
    Invoke-Checked "$Module API module Release build" { dotnet build $apiModule -c Release }
}
finally { Pop-Location }

Write-Host "CENTER VERIFY PASSED: $Module"
