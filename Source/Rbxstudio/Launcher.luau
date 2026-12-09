--[[

Launcher

Supervises an opener without treating its successful exit as proof that Studio started.
The I/O boundary is injectable so startup and failure behavior can be tested directly.

--]]

const t = require("@packages/t")
const POLL_SECONDS = 0.25
const START_TIMEOUT_SECONDS = 20

export type Dependencies = {
    Clock: () -> number,
    Processes: () -> { [string]: true },
    Start: () -> { Ok: boolean, Error: string, Existing: { [string]: true }? },
    Wait: (number) -> ()
}

const Launcher = {}

-- Returns the new Studio process ID, or nil when verification is skipped.
function Launcher.run(io: Dependencies, skipVerification: boolean?): string?
    assert(t.interface({ Clock = t.callback, Processes = t.callback, Start = t.callback, Wait = t.callback })(io))
    assert(t.optional(t.boolean)(skipVerification))
    const existing = if skipVerification then {} else io.Processes()
    const opened = io.Start()
    if skipVerification then
        assert(opened.Ok, `Could not launch Roblox Studio.\n{opened.Error}`)
        return nil
    end
    const baseline = opened.Existing or existing
    const deadline = io.Clock() + START_TIMEOUT_SECONDS
    repeat
        for id in io.Processes() do
            if not baseline[id] then
                return id
            end
        end
        io.Wait(POLL_SECONDS)
    until io.Clock() >= deadline
    error(`Roblox Studio did not start within {START_TIMEOUT_SECONDS} seconds.\n{opened.Error}`, 0)
end

return Launcher
