--[[

Platform

Builds platform commands for opening Studio and supervising its startup. Keeps OS-specific
path, process-list, and launch-serialization decisions independent of I/O.

--]]

const WindowsStudio = require("./WindowsStudio")
const t = require("@packages/t")
const COOLDOWN_SECONDS = 5
const UNIX_LAUNCH = [[
    timestamp=$1
    process_name=$2
    shift 2
    last=0
    if [ -r "$timestamp" ]; then read -r last < "$timestamp"; fi
    case "$last" in ''|*[!0-9]*) last=0 ;; esac
    now=$(date +%s)
    remaining=$((5 - (now - last)))
    if [ "$remaining" -gt 5 ]; then remaining=5; fi
    if [ "$remaining" -gt 0 ]; then sleep "$remaining"; fi
    printf 'RBXSTUDIO_BEFORE '
    for pid in $(pgrep -x "$process_name"); do printf '%s,' "$pid"; done
    printf '\n'
    date +%s > "$timestamp" || exit 1
    exec "$@"
]]

export type Command = { Arguments: { string }, Program: string }
export type PlaceOptions = { Line: number?, NoPlugins: boolean?, ScriptPath: string?, Version: string? }

const Platform = {}

function Platform.fileArguments(path: string, project: boolean, noPlugins: boolean?): { string }
    assert(t.string(path))
    assert(t.boolean(project))
    assert(t.optional(t.boolean)(noPlugins))
    const arguments = { "-task", "EditFile", if project then "-localProjectFile" else "-localPlaceFile", path }
    if noPlugins then
        table.insert(arguments, "-disableLoadUserPlugins")
    end
    return arguments
end

function Platform.placeArguments(placeId: string, universeId: string, options: PlaceOptions?): { string }
    assert(t.string(placeId))
    assert(t.string(universeId))
    assert(t.optional(t.table)(options))
    const arguments = {
        "-task",
        if options and options.Version then "EditPlaceRevision" else "EditPlace",
        "-placeId",
        placeId,
        "-universeId",
        universeId
    }
    if options then
        if options.Version then
            table.insert(arguments, "-placeVersion")
            table.insert(arguments, options.Version)
        end
        if options.ScriptPath then
            table.insert(arguments, "-openScriptPath")
            table.insert(arguments, options.ScriptPath)
        end
        if options.Line then
            table.insert(arguments, "-startLine")
            table.insert(arguments, tostring(options.Line))
            table.insert(arguments, "-endLine")
            table.insert(arguments, tostring(options.Line))
        end
        if options.NoPlugins then
            table.insert(arguments, "-disableLoadUserPlugins")
        end
    end
    return arguments
end

function Platform.filePath(os: string, path: string, cwd: string): string
    assert(t.string(os))
    assert(t.string(path))
    assert(t.string(cwd))
    const directory = string.gsub(cwd, "[/\\]+$", "")
    local absolute = path
    if os == "windows" then
        if not string.match(path, "^%a:[/\\]") and not string.match(path, "^[/\\][/\\]") then
            assert(not string.match(path, "^%a:"), "Use an absolute path instead of a drive-relative path.")
            if string.match(path, "^[/\\]") then
                const normalized = string.gsub(directory, "\\", "/")
                const root = string.match(normalized, "^%a:")
                    or string.match(normalized, "^//%?/[Uu][Nn][Cc]/[^/]+/[^/]+")
                    or string.match(normalized, "^//%?/%a:")
                    or string.match(normalized, "^//[^/]+/[^/]+")
                absolute = `{assert(root, "The working directory must name a Windows drive or share.")}{path}`
            else
                absolute = `{directory}/{path}`
            end
        end
        return (string.gsub(absolute, "/", "\\"))
    end
    return if string.sub(path, 1, 1) == "/" then path else `{directory}/{path}`
end

function Platform.openCommand(os: string, target: string): Command
    assert(t.string(os))
    assert(t.string(target))
    if os == "windows" then
        return { Arguments = { target }, Program = "explorer.exe" }
    end
    assert(os == "macos", `Opening Studio through the system is not supported on "{os}".`)
    return { Arguments = { "-n", target }, Program = "open" }
end

function Platform.placeUrl(placeId: string, universeId: string): string
    assert(t.string(placeId))
    assert(t.string(universeId))
    return `roblox-studio:1+launchmode:edit+task:EditPlace+placeId:{placeId}+universeId:{universeId}`
end

function Platform.listCommand(os: string): Command
    assert(t.string(os))
    if os == "windows" then
        return {
            Arguments = { "/FI", "IMAGENAME eq RobloxStudioBeta.exe", "/FO", "CSV", "/NH" },
            Program = "tasklist"
        }
    end
    return { Arguments = { "-x", if os == "macos" then "RobloxStudio" else "roblox-studio" }, Program = "pgrep" }
end

function Platform.processIds(os: string, output: string): { [string]: true }
    assert(t.string(os))
    assert(t.string(output))
    const pattern = if os == "windows" then '"RobloxStudioBeta%.exe","(%d+)"' else "(%d+)"
    const result: { [string]: true } = {}
    for id in string.gmatch(output, pattern) do
        result[id] = true
    end
    return result
end

function Platform.launchBaseline(output: string): { [string]: true }?
    assert(t.string(output))
    const baseline = string.match(output, "RBXSTUDIO_BEFORE ([^\r\n]*)")
    return if baseline then Platform.processIds("macos", baseline) else nil
end

function Platform.serializedCommand(os: string, command: Command, directory: string): Command
    assert(t.string(os))
    assert(t.interface({ Arguments = t.array(t.string), Program = t.string })(command))
    assert(t.string(directory))
    const timestamp = `{directory}/last-launch`
    if os == "windows" then
        return {
            Arguments = {
                "-NoProfile",
                "-NonInteractive",
                "-Command",
                WindowsStudio.launchCommand(command.Program, command.Arguments, timestamp, COOLDOWN_SECONDS)
            },
            Program = "powershell"
        }
    end
    const arguments = if os == "macos"
        then { "-k", "-t", "120", `{directory}/launch.lock` }
        else { "--close", "-w", "120", `{directory}/launch.lock` }
    table.insert(arguments, "sh")
    table.insert(arguments, "-c")
    table.insert(arguments, UNIX_LAUNCH)
    table.insert(arguments, "rbxstudio-launch")
    table.insert(arguments, timestamp)
    table.insert(arguments, if os == "macos" then "RobloxStudio" else "roblox-studio")
    table.insert(arguments, command.Program)
    table.move(command.Arguments, 1, #command.Arguments, #arguments + 1, arguments)
    return { Arguments = arguments, Program = if os == "macos" then "lockf" else "flock" }
end

return Platform
