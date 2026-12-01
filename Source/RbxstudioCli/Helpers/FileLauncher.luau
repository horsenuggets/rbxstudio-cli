--[[

FileLauncher

Shared logic for launching Roblox Studio with a local place file or Rojo
project. Used by both FileCommand and OpenCommand.

--]]

const Commandline = require("@packages/Commandline")
const Rbxstudio = require("../../Rbxstudio")
const StudioHelpers = require("@rbxstudiocli/Helpers/StudioHelpers")
const t = require("@packages/t")

export type Options = {
    Path: string,
    NoPlugins: boolean?
}

type Terminal = typeof(Commandline.Terminal.default())

const FileLauncher = {}

-- Names the file being opened. Only the file name is shown, whichever slash style the
-- path uses, and it always takes the Roblox path style.
function FileLauncher.openingMessage(terminal: Terminal, filePath: string): string
    assert(t.table(terminal))
    assert(t.string(filePath))

    return `Opening {terminal:RobloxPath(Commandline.Path.fileName(filePath))}...`
end

function FileLauncher.launch(options: Options)
    assert(type(options) == "table")
    assert(type(options.Path) == "string")

    const filePath = options.Path

    const terminal = Commandline.Terminal.default()
    terminal:Print(FileLauncher.openingMessage(terminal, filePath))

    Rbxstudio.openFile(filePath, { NoPlugins = options.NoPlugins })
    StudioHelpers.reportLaunch()
end

return FileLauncher
