--[[

Rbxstudio

Opens local and published places through an importable, side-effect-free API. Launches
share a persisted cooldown and native lock, fail if no new Studio process appears, and
return that process ID so callers can tell when it exits. Only explicit operations read the environment, access the network, or start processes.

--]]

const Launcher = require("@self/Launcher")
const Platform = require("@self/Platform")
const PowerShell = require("@self/PowerShell")
const WindowsStudio = require("@self/WindowsStudio")
const fs = require("@lune/fs")
const net = require("@lune/net")
const process = require("@lune/process")
const serde = require("@lune/serde")
const t = require("@packages/t")
const PLACE_OPTIONS = t.interface({
    Line = t.optional(t.integer),
    NoPlugins = t.optional(t.boolean),
    ScriptPath = t.optional(t.string),
    Version = t.optional(t.string)
})

export type FileOptions = { NoPlugins: boolean? }
export type PlaceOptions = Platform.PlaceOptions

const Rbxstudio = {}

const function run(command: Platform.Command): process.ExecResult
    return process.exec(command.Program, command.Arguments)
end

const function studioPath(): string
    if process.os == "windows" then
        const path = WindowsStudio.findPath(process.env, {
            IsDir = fs.isDir,
            IsFile = fs.isFile,
            ModifiedAt = function(path)
                return fs.metadata(path).modifiedAt.unixTimestampMillis
            end,
            ReadDir = fs.readDir
        })
        return assert(path, "Roblox Studio was not found in the per-user or Program Files installations.")
    end
    const path = if process.os == "macos"
        then "/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio"
        else "/usr/bin/roblox-studio"
    assert(fs.isFile(path), `Roblox Studio was not found at "{path}".`)
    return path
end

const function processes(): { [string]: true }
    const result = run(Platform.listCommand(process.os))
    assert(
        result.ok or (process.os ~= "windows" and result.code == 1),
        `Cannot list Studio processes.\n{result.stderr}`
    )
    return Platform.processIds(process.os, result.stdout)
end

const function launch(command: Platform.Command, skipVerification: boolean?): string?
    const key = if process.os == "windows" then "USERPROFILE" else "HOME"
    const home = assert(process.env[key], `"{key}" must identify your home directory.`)
    const directory = `{home}/.rbxstudio-cli`
    if not fs.isDir(directory) then
        const created, problem = pcall(fs.writeDir, directory)
        assert(created or fs.isDir(directory), tostring(problem))
    end
    return Launcher.run({
        Clock = os.clock,
        Processes = processes,
        Start = function()
            const result = run(Platform.serializedCommand(process.os, command, directory))
            const baseline = Platform.launchBaseline(result.stdout)
            assert(baseline, `Could not dispatch the Studio launcher.\n{result.stderr}`)
            return { Error = result.stderr, Existing = baseline, Ok = result.ok }
        end,
        Wait = task.wait
    }, skipVerification)
end

-- Returns the new Studio process ID, or nil when verification is skipped.
function Rbxstudio.launch(arguments: { string }, skipVerification: boolean?): string?
    assert(t.array(t.string)(arguments))
    assert(t.optional(t.boolean)(skipVerification))
    const path = studioPath()
    if process.os == "macos" then
        const args = { "-n", "-a", "/Applications/RobloxStudio.app", "--args" }
        table.move(arguments, 1, #arguments, #args + 1, args)
        return launch({ Arguments = args, Program = "open" }, skipVerification)
    elseif process.os == "windows" then
        return launch({ Arguments = arguments, Program = path }, skipVerification)
    else
        const args = { "-c", '"$@" >/dev/null 2>&1 &', "rbxstudio", path }
        table.move(arguments, 1, #arguments, #args + 1, args)
        return launch({ Arguments = args, Program = "sh" }, skipVerification)
    end
end

-- Returns the ID of the Studio process that opened the file.
function Rbxstudio.openFile(path: string, options: FileOptions?): string
    assert(t.string(path))
    assert(t.optional(t.interface({ NoPlugins = t.optional(t.boolean) }))(options))
    assert(fs.isFile(path), `File not found "{path}".`)
    const project = string.match(path, "%.project%.json$") ~= nil
    assert(project or string.match(path, "%.rbxlx?$"), "File must be a .rbxl, .rbxlx, or .project.json file.")
    const absolute = Platform.filePath(process.os, path, process.cwd)
    if project or (options and options.NoPlugins) or process.os == "linux" then
        return assert(
            Rbxstudio.launch(Platform.fileArguments(absolute, project, if options then options.NoPlugins else nil))
        )
    end
    return assert(launch(Platform.openCommand(process.os, absolute)))
end

function Rbxstudio.openFileCommand(path: string): string
    assert(t.string(path))
    const absolute = Platform.filePath(process.os, path, process.cwd)
    const command = Platform.openCommand(process.os, absolute)
    const quoted = if process.os == "windows"
        then PowerShell.quote(absolute)
        else `'{string.gsub(absolute, "'", "'\\''")}'`
    return `{command.Program} {if process.os == "macos" then "-n " else ""}{quoted}`
end

-- Returns the ID of the Studio process that opened the place.
function Rbxstudio.openPlace(placeId: string, options: PlaceOptions?): string
    assert(t.string(placeId))
    assert(t.optional(PLACE_OPTIONS)(options))
    assert(string.match(placeId, "^[1-9]%d*$"), "The place ID must be a positive integer.")
    const response = net.request(`https://apis.roblox.com/universes/v1/places/{placeId}/universe`)
    assert(response.ok, `Could not find the universe of place {placeId}. Roblox answered HTTP {response.statusCode}.`)
    const universe = serde.decode("json", response.body).universeId
    assert(type(universe) == "number", `Roblox did not name a universe for place {placeId}.`)
    const universeId = string.format("%d", universe)
    if options and (options.Version or options.ScriptPath or options.Line or options.NoPlugins) then
        return assert(Rbxstudio.launch(Platform.placeArguments(placeId, universeId, options)))
    elseif process.os == "linux" then
        return assert(Rbxstudio.launch(Platform.placeArguments(placeId, universeId)))
    end
    return assert(launch(Platform.openCommand(process.os, Platform.placeUrl(placeId, universeId))))
end

function Rbxstudio.isRunning(processId: string): boolean
    assert(t.string(processId))
    return processes()[processId] == true
end

return Rbxstudio
