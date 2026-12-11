param(
    [string]$BaseRef = 'origin/main',
    [string]$HeadRef = 'HEAD',
    [string]$Project = ''
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if ([string]::IsNullOrWhiteSpace($BaseRef)) { $BaseRef = 'origin/main' }
if ([string]::IsNullOrWhiteSpace($HeadRef)) { $HeadRef = 'HEAD' }
Push-Location $repoRoot
try {
    $changed = @(git diff --name-only --diff-filter=ACMRTUXB "$BaseRef...$HeadRef" | ForEach-Object { $_.Replace('\', '/') } | Where-Object { $_ })
    if ($changed.Count -eq 0) {
        Write-Host 'No changed files found for the requested range.'
        exit 0
    }

    if ([string]::IsNullOrWhiteSpace($Project)) {
        $branch = (git symbolic-ref --quiet --short HEAD)
        if ($branch -match '^(?<name>[A-Za-z0-9-]+)/(feature|fix|bugfix|chore|refactor|docs)/') {
            $Project = $Matches.name
        }
    }

    $projectPaths = @($changed | Where-Object { $_ -match '^projects/([^/]+)/' })
    $rootPaths = @($changed | Where-Object { $_ -notmatch '^projects/[^/]+/' })

    if ([string]::IsNullOrWhiteSpace($Project)) {
        if ($projectPaths.Count -gt 0) {
            $projects = @($projectPaths | ForEach-Object { ($_ -split '/')[1] } | Sort-Object -Unique)
            if ($projects.Count -ne 1) {
                throw "Project PR must target exactly one project. Found: $($projects -join ', ')."
            }
            $Project = $projects[0]
        }
    }

    if ([string]::IsNullOrWhiteSpace($Project)) {
        Write-Host 'Core/infrastructure change detected; project boundary restriction is not applied.'
        exit 0
    }

    $projectPrefix = "projects/$Project/"
    $outside = @($changed | Where-Object { -not $_.StartsWith($projectPrefix, [StringComparison]::OrdinalIgnoreCase) })
    if ($outside.Count -gt 0) {
        # The target branch records the exact Core-reviewed bootstrap commit.
        # Compare blob IDs, modes and paths, including deletions, so updating
        # the branch from main is allowed but changing the reviewed patch is not.
        $approval = "docs/architecture/bootstrap-approvals/$Project.commit"
        $record = git ls-tree --name-only $BaseRef -- $approval
        if ($LASTEXITCODE -ne 0) { throw "Cannot inspect bootstrap approval registry." }
        if ($record -ceq $approval) {
            $approved = git show "${BaseRef}:$approval"
            if ($LASTEXITCODE -ne 0 -or $approved -cnotmatch '^[a-f0-9]{40}$') { throw "Invalid bootstrap approval." }
            $existingProject = git ls-tree $BaseRef -- "projects/$Project"
            if ($LASTEXITCODE -ne 0) { throw "Cannot inspect base tree." }
            if (-not $existingProject) {
                $expected = @(git diff --no-renames --raw --no-abbrev "${approved}^" $approved)
                if ($LASTEXITCODE -ne 0 -or !$expected.Count) { throw "Invalid bootstrap approval." }
                $actual = @(git diff --no-renames --raw --no-abbrev "$BaseRef...$HeadRef")
                if ($LASTEXITCODE -ne 0) { throw "Cannot inspect bootstrap changes." }
                if (($expected -join "`n") -ceq ($actual -join "`n")) {
                    Write-Host "Core-approved initial bootstrap: $Project ($approved)."
                    exit 0
                }
            }
        }
        throw "Project PR '$Project' changes files outside '$projectPrefix':`n - $($outside -join "`n - ")`nSplit Core/Shared/Root changes into a separate compatible Core PR."
    }

    $migrationFiles = @($changed | Where-Object { $_ -match "^projects/$([regex]::Escape($Project))/.*database/migrations/.*\.sql$" })
    foreach ($file in $migrationFiles) {
        $name = [IO.Path]::GetFileName($file)
        if ($name -notmatch '^\d{14}_[A-Z0-9]+_.+\.sql$') {
            throw "Migration '$file' must use yyyyMMddHHmmss_PROJECTCODE_description.sql."
        }
    }

    Write-Host "PROJECT BOUNDARY PASSED: $Project ($($changed.Count) files)."
    exit 0
}
finally {
    Pop-Location
}
