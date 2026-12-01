--[[

WindowsStudio

Finds per-user and machine-wide Studio installations and builds a native PowerShell
launch command. A named mutex serializes launches without leaving a stale lock after a
crash, while a persisted timestamp keeps the cooldown across CLI invocations.

--]]

const PowerShell = require("./PowerShell")
const t = require("@packages/t")

export type FileSystem = {
    IsDir: (string) -> boolean,
    IsFile: (string) -> boolean,
    ModifiedAt: (string) -> number,
    ReadDir: (string) -> { string }
}

const ENVIRONMENT_KEYS = { "LOCALAPPDATA", "ProgramFiles", "ProgramFiles(x86)", "ProgramW6432" }
const FILE_SYSTEM_CHECK = t.interface({
    IsDir = t.callback,
    IsFile = t.callback,
    ModifiedAt = t.callback,
    ReadDir = t.callback
})
const WindowsStudio = {}

function WindowsStudio.findPath(environment: { [string]: string? }, files: FileSystem): string?
    assert(t.map(t.string, t.optional(t.string))(environment))
    assert(FILE_SYSTEM_CHECK(files))

    local newest: string? = nil
    local newestTime = -math.huge
    const visited = {}
    for _, key in ENVIRONMENT_KEYS do
        const root = environment[key]
        if root == nil or root == "" then
            continue
        end
        const directory = `{string.gsub(root, "\\", "/")}/Roblox/Versions`
        const normalized = string.lower(directory)
        if visited[normalized] or not files.IsDir(directory) then
            continue
        end
        visited[normalized] = true
        const entries = files.ReadDir(directory)
        table.sort(entries)
        for _, entry in entries do
            const candidate = `{directory}/{entry}/RobloxStudioBeta.exe`
            if files.IsFile(candidate) then
                const modified = files.ModifiedAt(candidate)
                if modified > newestTime then
                    newest = candidate
                    newestTime = modified
                end
            end
        end
    end
    return newest
end

function WindowsStudio.quoteArgument(value: string): string
    assert(t.string(value))

    const escaped = string.gsub(value, '(\\*)"', function(slashes)
        return `{slashes}{slashes}\\"`
    end)
    const trailingEscaped = string.gsub(escaped, "(\\+)$", "%1%1")
    return `"{trailingEscaped}"`
end

function WindowsStudio.launchCommand(
    studioPath: string,
    arguments: { string },
    timestampPath: string,
    cooldown: number
): string
    assert(t.string(studioPath))
    assert(t.array(t.string)(arguments))
    assert(t.string(timestampPath))
    assert(t.numberPositive(cooldown))

    const quoted = {}
    for _, argument in arguments do
        table.insert(quoted, WindowsStudio.quoteArgument(argument))
    end
    const argumentOption = if #quoted > 0 then ` -ArgumentList {PowerShell.quote(table.concat(quoted, " "))}` else ""
    return table.concat({
        "$ErrorActionPreference = 'Stop'",
        `$timestamp = {PowerShell.quote(timestampPath)}`,
        "$mutex = [Threading.Mutex]::new($false, 'Local\\RbxstudioCliLaunch')",
        "$acquired = $false",
        "try {",
        "    try { $acquired = $mutex.WaitOne(120000) } catch [System.Threading.AbandonedMutexException] { $acquired = $true }",
        "    if (-not $acquired) { throw 'Timed out waiting for another Studio launch.' }",
        "    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()",
        "    $last = 0L",
        "    if ((Test-Path -LiteralPath $timestamp) -and [long]::TryParse([IO.File]::ReadAllText($timestamp).Trim(), [ref]$last)) {",
        `        $remaining = [Math]::Min({cooldown}, {cooldown} - ($now - $last))`,
        "        if ($remaining -gt 0) {",
        "            Write-Output ('WAIT ' + $remaining)",
        "            Start-Sleep -Seconds $remaining",
        "        }",
        "    }",
        "    $before = @(Get-Process -Name RobloxStudioBeta -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })",
        "    Write-Output ('RBXSTUDIO_BEFORE ' + ($before -join ','))",
        `    Start-Process -FilePath {PowerShell.quote(studioPath)}{argumentOption} -ErrorAction Stop`,
        "    [IO.File]::WriteAllText($timestamp, [DateTimeOffset]::UtcNow.ToUnixTimeSeconds().ToString())",
        "} finally {",
        "    if ($acquired) { $mutex.ReleaseMutex() }",
        "    $mutex.Dispose()",
        "}"
    }, "\n")
end

return WindowsStudio
