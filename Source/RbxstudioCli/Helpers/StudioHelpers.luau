--[[

StudioHelpers

CLI launch reporting and macOS authentication polling. Delegates Studio discovery,
cooldown handling, and native launching to the importable launcher.

--]]

const Chalk = require("@packages/Chalk")
const Commandline = require("@packages/Commandline")
const Rbxstudio = require("../../Rbxstudio")
const fs = require("@lune/fs")
const process = require("@lune/process")
const t = require("@packages/t")
const AUTH_TIMEOUT = 120
const AUTH_POLL_INTERVAL = 0.5
const LOG_DIR = if process.env.HOME then process.env.HOME .. "/Library/Logs/Roblox" else ""

const StudioHelpers = {}

-- Reports a successful launch and verifies authentication for interactive CLI commands.
function StudioHelpers.reportLaunch()
    const terminal = Commandline.Terminal.default()
    terminal:Print(terminal:Success("Roblox Studio launched."))

    if process.os == "macos" then
        StudioHelpers._waitForAuth()
    end
end

-- Launches Studio as a detached process. API dumps skip process verification and login.
function StudioHelpers.launch(args: { string }?, skipAuth: boolean?)
    assert(t.optional(t.array(t.string))(args))
    assert(t.optional(t.boolean)(skipAuth))

    Rbxstudio.launch(args or {}, skipAuth)

    if not skipAuth then
        StudioHelpers.reportLaunch()
    end
end

-- Finds the most recent Studio log file created after the given
-- timestamp (unix seconds)
function StudioHelpers._findLatestLog(afterTime: number): string?
    assert(t.number(afterTime))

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

    error(`Login timed out after {AUTH_TIMEOUT} {if AUTH_TIMEOUT == 1 then "second" else "seconds"}.`, 0)
end

return StudioHelpers
