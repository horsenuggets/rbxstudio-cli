--[[

EditLauncher

Shared logic for launching Roblox Studio to edit a published place by place
ID. Used by both EditCommand and OpenCommand.

--]]

const Colors = require("@rbxstudiocli/Helpers/Colors")
const PlaceHelpers = require("@rbxstudiocli/Helpers/PlaceHelpers")
const Rbxstudio = require("../../Rbxstudio")
const StudioHelpers = require("@rbxstudiocli/Helpers/StudioHelpers")

export type Options = {
    PlaceId: string,
    Version: string?,
    ScriptPath: string?,
    Line: number?,
    NoPlugins: boolean?
}

const EditLauncher = {}

function EditLauncher.launch(options: Options)
    assert(type(options) == "table")
    assert(type(options.PlaceId) == "string")

    const placeId = options.PlaceId
    const version = options.Version
    const scriptPath = options.ScriptPath
    const line = options.Line

    const placeName = PlaceHelpers.getPlaceName(placeId)
    local placeDisplay = `place {Colors.numericId(placeId)}`
    if placeName then
        placeDisplay ..= ` ({Colors.projectName(placeName)})`
    end

    const details = { placeDisplay }
    if version then
        table.insert(details, `version {Colors.dim(tostring(version))}`)
    end
    if scriptPath then
        local scriptDetail = `script {Colors.dim(scriptPath)}`
        if line then
            scriptDetail ..= ` line {Colors.dim(tostring(line))}`
        end
        table.insert(details, scriptDetail)
    end

    print(`Opening {table.concat(details, ", ")}...`)

    Rbxstudio.openPlace(placeId, {
        Line = line,
        NoPlugins = options.NoPlugins,
        ScriptPath = scriptPath,
        Version = version
    })
    StudioHelpers.reportLaunch()
end

return EditLauncher
