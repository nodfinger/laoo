param(
    [Parameter(Mandatory)][uri]$Api,
    [Parameter(Mandatory)][long]$FormA,
    [Parameter(Mandatory)][long]$FormB,
    [Parameter(Mandatory)][long]$OtherCompanyForm,
    [Parameter(Mandatory)][string]$Pattern
)
$ErrorActionPreference = 'Stop'
if ($FormA -eq $FormB) { throw 'Use two distinct test forms.' }
$admin = @{Authorization = "Bearer $env:PAPERLESS_TEST_ADMIN_TOKEN"}
$viewer = @{Authorization = "Bearer $env:PAPERLESS_TEST_VIEW_TOKEN"}
if (!$env:PAPERLESS_TEST_ADMIN_TOKEN -or !$env:PAPERLESS_TEST_VIEW_TOKEN) { throw 'Test login tokens are required.' }
$root = [uri]::new($Api, '/api/company/form-settings/82002')
function Read-Setting($id,$kind) {
    Invoke-RestMethod "$root/$id/$kind" -Headers $admin
}
function Write-Setting($id,$kind,$setting,$headers) {
    Invoke-RestMethod "$root/$id/$kind" -Method Put -Headers $headers -ContentType application/json -Body ($setting | ConvertTo-Json -Depth 8)
}
function Expect-Status($code,[scriptblock]$call) {
    try { & $call } catch {
        if ([int]$_.Exception.Response.StatusCode -eq $code) { return }
        throw
    }
    throw "Expected HTTP $code"
}
$inherit = @{useMenu=$true}
$beforeA = (Read-Setting $FormA approval).setting
$beforeB = (Read-Setting $FormB approval).setting
$accessB = (Read-Setting $FormB access).setting | ConvertTo-Json -Depth 8
try {
    Write-Setting $FormA approval $inherit $admin
    Write-Setting $FormB approval @{useMenu=$false;patternCode=$Pattern} $admin
    if (!(Read-Setting $FormA approval).setting.useMenu) { throw 'B affected A' }
    if ((Read-Setting $FormB approval).setting.patternCode -ne $Pattern) { throw 'Override missing' }
    if (((Read-Setting $FormB access).setting | ConvertTo-Json -Depth 8) -ne $accessB) { throw 'Approval affected access' }
    Expect-Status 403 { Write-Setting $FormB approval $inherit $viewer }
    Expect-Status 404 { Read-Setting $OtherCompanyForm approval }
    Expect-Status 404 { Write-Setting $OtherCompanyForm approval $inherit $admin }
    Write-Setting $FormB approval $inherit $admin
    if (!(Read-Setting $FormB approval).setting.useMenu) { throw 'Reset failed' }
} finally {
    try { Write-Setting $FormB approval $beforeB $admin }
    finally { Write-Setting $FormA approval $beforeA $admin }
}
