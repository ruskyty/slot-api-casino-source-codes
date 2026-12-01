$ErrorActionPreference = 'Stop'
$t = ([IO.File]::ReadAllText((Join-Path $HOME '.gh_token'), [Text.Encoding]::UTF8)).Trim()
$h = @{
    Authorization = "Bearer $t"
    Accept        = 'application/vnd.github+json'
    'X-GitHub-Api-Version' = '2022-11-28'
    'User-Agent'  = 'bcscripts'
}
try {
    $u = Invoke-RestMethod 'https://api.github.com/user' -Headers $h -Method Get
    "OK login=$($u.login) name=$($u.name) public_repos=$($u.public_repos) plan=$($u.plan.name)"
} catch {
    $code = $_.Exception.Response.StatusCode.value__
    "FAIL http=$code"
    if ($_.ErrorDetails.Message) { $_.ErrorDetails.Message }
}
