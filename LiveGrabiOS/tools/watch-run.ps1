param(
    [string]$Repo = "shuralesshin/livegrab-ios",
    [int]$TimeoutMinutes = 25
)
$gh = "C:\Program Files\GitHub CLI\gh.exe"
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
$lastStatus = ""

while ((Get-Date) -lt $deadline) {
    $json = & $gh run list --repo $Repo --limit 1 --json databaseId,status,conclusion,displayTitle 2>$null
    if ($json) {
        $run = ($json | ConvertFrom-Json)[0]
        $line = "$($run.status) / $($run.conclusion)"
        if ($line -ne $lastStatus) {
            Write-Host "$(Get-Date -Format HH:mm:ss)  运行 $($run.databaseId)  $line  $($run.displayTitle)"
            $lastStatus = $line
        }
        if ($run.status -eq "completed") {
            Write-Host "`n完成：$($run.conclusion)" -ForegroundColor $(if ($run.conclusion -eq "success") { "Green" } else { "Red" })
            return
        }
    }
    Start-Sleep -Seconds 30
}
Write-Host "超时（$TimeoutMinutes 分钟）" -ForegroundColor Yellow
