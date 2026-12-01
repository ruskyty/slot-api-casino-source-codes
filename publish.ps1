#requires -Version 5.1
<#
    publish.ps1 — create the GitHub repo, set description + 20 topics, push.

    Usage:
        $env:GH_TOKEN = "ghp_xxx"          # or fine-grained token with repo scope
        .\publish.ps1                      # default name from repo.json
        .\publish.ps1 -Name other-name     # override

    Token needs: classic `repo` + `user` scope, or fine-grained
    "Administration: write" + "Contents: write" + "Metadata: read".
#>
[CmdletBinding()]
param(
    [string]$Name,
    [string]$Owner,          # default: the token's own user
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$root    = $PSScriptRoot
# Read as UTF-8 explicitly: PowerShell 5.1 defaults to the ANSI codepage for
# Get-Content -Raw and would mangle the em dash in the description.
$meta    = [IO.File]::ReadAllText((Join-Path $root 'repo.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
if ($Name) { $meta.name = $Name }

if ($meta.topics.Count -lt 20) {
    throw "repo.json must carry at least 20 topics (has $($meta.topics.Count))."
}
foreach ($t in $meta.topics) {
    if ($t -cnotmatch '^[a-z0-9][a-z0-9-]{0,33}[a-z0-9]$') {
        throw "topic '$t' is not a valid GitHub topic (lowercase, alnum + hyphen, <= 35 chars)."
    }
}

$token = $env:GH_TOKEN
if (-not $token) { $token = $env:GITHUB_TOKEN }
if (-not $token) {
    # Out-of-band file, so the token never lands in shell history or an env dump.
    # Store it at %USERPROFILE%\.gh_token (one line, no quotes, no trailing junk).
    $tokenFile = Join-Path $HOME '.gh_token'
    if (Test-Path $tokenFile) { $token = ([IO.File]::ReadAllText($tokenFile, [Text.Encoding]::UTF8)).Trim() }
}
if ($DryRun) {
    Write-Host "[dry-run] name        : $($meta.name)"
    Write-Host "[dry-run] description : $($meta.description)"
    Write-Host "[dry-run] homepage    : $($meta.homepage)"
    Write-Host "[dry-run] topics ($($meta.topics.Count)) : $($meta.topics -join ', ')"
    return
}
if (-not $token) {
    throw "No token. Set `$env:GH_TOKEN, or put one line in $HOME\.gh_token (see the header for required scopes)."
}

$headers = @{
    Authorization        = "Bearer $token"
    Accept               = 'application/vnd.github+json'
    'X-GitHub-Api-Version' = '2022-11-28'
    'User-Agent'         = 'slot-api-publisher'
}
$api = 'https://api.github.com'

# --- who are we -------------------------------------------------------------
$me = Invoke-RestMethod -Uri "$api/user" -Headers $headers -Method Get
if (-not $Owner) { $Owner = $me.login }
Write-Host "publishing as $Owner"

# --- create the repo (idempotent: reuse it if it already exists) ------------
$body = @{
    name        = $meta.name
    description = $meta.description
    homepage    = $meta.homepage
    private     = [bool]$meta.private
    has_issues  = [bool]$meta.has_issues
    has_wiki    = [bool]$meta.has_wiki
    has_projects = [bool]$meta.has_projects
} | ConvertTo-Json -Depth 5

try {
    $repo = Invoke-RestMethod -Uri "$api/user/repos" -Headers $headers -Method Post `
                -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json; charset=utf-8'
    Write-Host "created $($repo.full_name) -> $($repo.html_url)"
} catch {
    $code = $_.Exception.Response.StatusCode.value__
    if ($code -ne 422) { throw }
    Write-Host "repo already exists, reusing it"
    $repo = Invoke-RestMethod -Uri "$api/repos/$Owner/$($meta.name)" -Headers $headers -Method Get
}

# --- topics must be set through their own endpoint (max 20 per call) -------
$topicBody = ConvertTo-Json -InputObject @{ names = @($meta.topics) } -Depth 4
$res = Invoke-RestMethod -Uri "$api/repos/$Owner/$($meta.name)/topics" -Headers $headers `
            -Method Put -Body ([Text.Encoding]::UTF8.GetBytes($topicBody)) `
            -ContentType 'application/json; charset=utf-8'
Write-Host "topics set: $($res.names.Count) -> $($res.names -join ', ')"

# --- git: init, stage, commit, push ----------------------------------------
Push-Location $root
try {
    if (-not (Test-Path (Join-Path $root '.git'))) {
        git init -b main | Out-Null
    }
    git add -A
    $pending = git status --porcelain
    if ($pending) {
        git -c user.name="$Owner" -c user.email="$($me.id)+$Owner@users.noreply.github.com" `
            commit -m "Slot API rental and casino source codes - BuyCasinoScripts.com" | Out-Null
    }
    $remoteUrl = "https://x-access-token:$token@github.com/$Owner/$($meta.name).git"
    $existing = git remote 2>$null
    if ($existing -contains 'origin') { git remote set-url origin $remoteUrl }
    else { git remote add origin $remoteUrl }
    git push -u origin main
    git remote set-url origin "https://github.com/$Owner/$($meta.name).git"
} finally { Pop-Location }

Write-Host ""
Write-Host "done -> $($repo.html_url)" -ForegroundColor Green
Write-Host "topics: $($repo.html_url)/topics"
