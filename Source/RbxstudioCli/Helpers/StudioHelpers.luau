--[[

StudioHelpers

Utilities for locating and launching Roblox Studio. Handles resolving the
Studio binary path per platform and spawning Studio as a detached process.
Throttles launches to prevent auth race conditions when multiple instances
start simultaneously.

--]]

const Chalk = require("@packages/Chalk")
const Commandline = require("@packages/Commandline")
const WindowsStudio = require("./WindowsStudio")
const fs = require("@lune/fs")
const process = require("@lune/process")
const t = require("@packages/t")

const STUDIO_PATHS = {
    macos = "/Applications/RobloxStudio.app",
    linux = "/usr/bin/roblox-studio"
}

const LAUNCH_COOLDOWN = 5
const HOME_VARIABLE = if process.os == "windows" then "USERPROFILE" else "HOME"
const HOME = assert(process.env[HOME_VARIABLE], `"{HOME_VARIABLE}" must identify your home directory.`)
const LOCKFILE_DIR = `{HOME}/.rbxstudio-cli`
const LOCKFILE_PATH = `{LOCKFILE_DIR}/last-launch`

const StudioHelpers = {}

const function notFound(path: string, directory: boolean)
    const terminal = Commandline.Terminal.default()
    terminal:Print(terminal:Error(`Roblox Studio not found in {terminal:Path(path, { Directory = directory })}.`))
    process.exit(1)
end

-- Finds the Studio binary path for the current platform
function StudioHelpers.getStudioPath(): string
    if process.os == "macos" then
        const appPath = STUDIO_PATHS.macos
        const binaryPath = `{appPath}/Contents/MacOS/RobloxStudio`
        if not fs.isFile(binaryPath) then
            notFound(binaryPath, false)
        end
        return binaryPath
    elseif process.os == "windows" then
        const studioPath = WindowsStudio.findPath(process.env, {
            IsDir = fs.isDir,
            IsFile = fs.isFile,
            ModifiedAt = function(path)
                return fs.metadata(path).modifiedAt.unixTimestampMillis
            end,
            ReadDir = fs.readDir
        })
        if studioPath then
            return studioPath
        end
        const terminal = Commandline.Terminal.default()
        terminal:Print(terminal:Error("Roblox Studio was not found in the per-user or Program Files installations."))
        process.exit(1)
        return "" -- unreachable, satisfies type checker
    else
        const binaryPath = STUDIO_PATHS.linux
        if not fs.isFile(binaryPath) then
            notFound(binaryPath, false)
        end
        return binaryPath
    end
end

-- Waits until the launch cooldown has elapsed since the last launch.
-- Uses flock to serialize concurrent CLI invocations so only one
-- Studio process starts at a time, preventing auth race conditions.
const function waitForCooldown()
    if not fs.isDir(LOCKFILE_DIR) then
        fs.writeDir(LOCKFILE_DIR)
    end

    -- Serialize launches using an atomic mkdir lock in a shell
    -- script. mkdir fails if the directory already exists, so only
    -- one process acquires the lock at a time. Others spin until
    -- they can acquire it.
    const lockDir = LOCKFILE_PATH .. ".lock"
    const cooldown = tostring(LAUNCH_COOLDOWN)

    -- Build the shell script with concatenation to avoid backtick
    -- interpolation issues with $ characters
    const lines = {
        "while ! mkdir " .. '"' .. lockDir .. '"' .. " 2>/dev/null; do",
        "  sleep 0.1",
        "done",
        'if [ -f "' .. LOCKFILE_PATH .. '" ]; then',
        '  last=$(cat "' .. LOCKFILE_PATH .. '" 2>/dev/null)',
        "  now=$(date +%s)",
        "  elapsed=$((now - last))",
        "  if [ $elapsed -lt " .. cooldown .. " ]; then",
        "    remaining=$((" .. cooldown .. " - elapsed))",
        '    echo "WAIT:$remaining"',
        "    sleep $remaining",
        "  fi",
        "fi",
        'date +%s > "' .. LOCKFILE_PATH .. '"',
        'rmdir "' .. lockDir .. '"'
    }
    const script = table.concat(lines, "\n")

    const result = process.exec("sh", { "-c", script })
    if result.ok and result.stdout:find("WAIT:") then
        const remaining = result.stdout:match("WAIT:(%d+)")
        if remaining then
            Commandline.Terminal.default():Print(
                `Waited {remaining} {if remaining == "1" then "second" else "seconds"} for the previous Studio launch.`
            )
        end
    end
end

-- Launches Studio as a detached process so the CLI exits immediately.
-- Set skipAuth to true for commands that don't need login (like API
-- dump).
function StudioHelpers.launch(args: { string }?, skipAuth: boolean?)
    assert(t.optional(t.array(t.string))(args))

    const studioArgs = args or {}

    if process.os ~= "windows" then
        waitForCooldown()
    end

    if process.os == "macos" then
        -- Launch the binary directly via sh so each invocation gets its
        -- own process with the correct arguments. "open -a" ignores args
        -- when Studio is already running.
        const studioPath = StudioHelpers.getStudioPath()
        const quoted = { `"{studioPath}"` }
        for _, arg in studioArgs do
            table.insert(quoted, `"{arg}"`)
        end
        process.exec("sh", {
            "-c",
            `{table.concat(quoted, " ")} &>/dev/null &`
        }, { stdio = "none" })
    elseif process.os == "windows" then
        const studioPath = StudioHelpers.getStudioPath()
        fs.writeDir(LOCKFILE_DIR)
        const command = WindowsStudio.launchCommand(studioPath, studioArgs, LOCKFILE_PATH, LAUNCH_COOLDOWN)
        const result = process.exec("powershell", { "-NoProfile", "-NonInteractive", "-Command", command })
        if not result.ok then
            error(`Could not launch Roblox Studio.\n{result.stderr}`, 0)
        end
        const remaining = string.match(result.stdout, "WAIT (%d+)")
        if remaining then
            Commandline.Terminal.default():Print(
                `Waited {remaining} {if remaining == "1" then "second" else "seconds"} for the previous Studio launch.`
            )
        end
    else
        -- On Linux, background the process via sh
        const studioPath = StudioHelpers.getStudioPath()
        const shellArgs = { "-c", `"{studioPath}" {table.concat(studioArgs, " ")} &` }
        process.exec("sh", shellArgs, { stdio = "none" })
    end

    if not skipAuth then
        const terminal = Commandline.Terminal.default()
        terminal:Print(terminal:Success("Roblox Studio launched."))

        -- Poll Studio logs to verify authentication
        if process.os == "macos" then
            StudioHelpers._waitForAuth()
        end
    end
end

const AUTH_TIMEOUT = 120
const AUTH_POLL_INTERVAL = 0.5
const LOG_DIR = if process.env.HOME then process.env.HOME .. "/Library/Logs/Roblox" else ""

-- Finds the most recent Studio log file created after the given
-- timestamp (unix seconds)
function StudioHelpers._findLatestLog(afterTime: number): string?
    if not fs.isDir(LOG_DIR) then
        return nil
    end

    local latest: string? = nil
    local latestTime = 0

    for _, entry in fs.readDir(LOG_DIR) do
        if entry:match("Studio.*_last%.log$") then
            const path = LOG_DIR .. "/" .. entry
            const meta = fs.metadata(path)
            if meta and meta.createdAt then
                const created = meta.createdAt.unixTimestampMillis / 1000
                if created > afterTime and created > latestTime then
                    latest = path
                    latestTime = created
                end
            end
        end
    end

    return latest
end

-- Polls the Studio log file for authentication status. Waits for
-- "Authenticated : YES" to confirm successful login. If the cookie
-- fails, prompts the user to log in manually.
function StudioHelpers._waitForAuth()
    const launchTime = os.time() - 2
    local prompted = false
    const startTime = os.time()

    while os.time() - startTime < AUTH_TIMEOUT do
        const logPath = StudioHelpers._findLatestLog(launchTime)
        if logPath then
            const content = fs.readFile(logPath)

            if content:find("Authenticated : YES") then
                if prompted then
                    print(Chalk.greenBright("Logged in successfully."))
                end
                return
            end

            -- Check if login page is showing (cookie failed)
            if
                not prompted
                and content:find("Authenticated : NO")
                and not content:find("FetchUserInfo.*status.*true")
                and content:find("LoginController")
                and os.time() - startTime > 5
            then
                print(Chalk.yellow("Waiting for login... Please log in through Roblox Studio."))
                prompted = true
            end
        end

        task.wait(AUTH_POLL_INTERVAL)
    end

    print(Chalk.red(`Login timed out after {AUTH_TIMEOUT} {if AUTH_TIMEOUT == 1 then "second" else "seconds"}.`))
    process.exit(1)
end

return StudioHelpers
