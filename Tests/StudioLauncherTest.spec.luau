--[[

StudioLauncherTest.spec

Tests startup supervision with a fake clock and process snapshots. No opener, real wait,
process listing, or Studio installation is used.

--]]

const Launcher = require("../Source/Rbxstudio/Launcher")
const Testable = require("@devpackages/Testable")
const expect, it = Testable.expect, Testable.it

const function dependencies(
    snapshots: { { [string]: true } },
    start: () -> { Error: string, Existing: { [string]: true }?, Ok: boolean }
)
    assert(type(snapshots) == "table")
    assert(type(start) == "function")
    const state = { Events = {}, Probes = 0, Time = 0, Waits = 0 }
    const io: Launcher.Dependencies = {
        Clock = function()
            return state.Time
        end,
        Processes = function()
            table.insert(state.Events, "processes")
            state.Probes += 1
            return snapshots[math.min(state.Probes, #snapshots)]
        end,
        Start = function()
            table.insert(state.Events, "start")
            return start()
        end,
        Wait = function(seconds)
            assert(seconds > 0, "Polling must advance the clock.")
            state.Waits += 1
            assert(state.Waits <= 100, "Startup polling must terminate.")
            state.Time += seconds
        end
    }
    return io, state
end

const function successfulStart()
    return { Error = "", Ok = true }
end

return function()
    it("captures existing processes before starting and returns a later new PID", function()
        const io, state =
            dependencies({ { ["10"] = true }, { ["10"] = true }, { ["10"] = true, ["20"] = true } }, successfulStart)
        expect(Launcher.run(io)).to.equal("20")
        expect(state.Events).to.deepEqual({ "processes", "start", "processes", "processes" })
        expect(state.Waits).to.equal(1)
        expect(state.Time > 0).to.equal(true)
    end)

    it("accepts an immediately visible new process without waiting", function()
        const io, state = dependencies({ {}, { ["20"] = true } }, successfulStart)
        Launcher.run(io)
        expect(state.Waits).to.equal(0)
        expect(state.Probes).to.equal(2)
    end)

    it("does not mistake a successful opener or an existing PID for a new Studio", function()
        const io, state = dependencies({ { ["10"] = true } }, successfulStart)
        const ok, problem = pcall(Launcher.run, io)
        expect(ok).to.equal(false)
        expect(string.find(tostring(problem), "did not start", 1, true)).to.be.ok()
        expect(state.Time >= 20).to.equal(true)
        expect(state.Waits > 0).to.equal(true)
    end)

    it("does not count a Studio started by another caller during the cooldown", function()
        const io, state = dependencies({ {}, { ["20"] = true } }, function()
            return { Error = "", Existing = { ["20"] = true }, Ok = true }
        end)
        const ok = pcall(Launcher.run, io)
        expect(ok).to.equal(false)
        expect(state.Time >= 20).to.equal(true)
    end)

    it("times out when there are no Studio processes after a successful opener", function()
        const io, state = dependencies({ {} }, successfulStart)
        expect(function()
            Launcher.run(io)
        end).to.throw()
        expect(state.Time >= 20).to.equal(true)
    end)

    it("accepts a new PID even when the opener reports a nonzero exit", function()
        const io, state = dependencies({ { ["10"] = true }, { ["10"] = true }, { ["20"] = true } }, function()
            return { Error = "The opener exited with status 1.", Ok = false }
        end)
        Launcher.run(io)
        expect(state.Waits).to.equal(1)
    end)

    it("retains the opener error when no new process appears", function()
        const io = dependencies({ {} }, function()
            return { Error = "Native executable could not be started.", Ok = false }
        end)
        const ok, problem = pcall(Launcher.run, io)
        expect(ok).to.equal(false)
        expect(string.find(tostring(problem), "Native executable could not be started.", 1, true)).to.be.ok()
    end)

    it("propagates startup exceptions without polling or waiting", function()
        const io, state = dependencies({ {} }, function()
            error("Spawn permission denied.")
        end)
        const ok, problem = pcall(Launcher.run, io)
        expect(ok).to.equal(false)
        expect(string.find(tostring(problem), "Spawn permission denied.", 1, true)).to.be.ok()
        expect(state.Events).to.deepEqual({ "processes", "start" })
        expect(state.Waits).to.equal(0)
    end)

    it("does not start an opener if the initial process listing fails", function()
        const io, state = dependencies({ {} }, successfulStart)
        io.Processes = function()
            error("Cannot enumerate processes.")
        end
        expect(function()
            Launcher.run(io)
        end).to.throw()
        expect(state.Events).to.deepEqual({})
    end)

    it("skips all process verification and timing for a successful headless start", function()
        const io, state = dependencies({}, successfulStart)
        io.Clock = function()
            error("Headless startup must not read the clock.")
        end
        io.Processes = function()
            error("Headless startup must not enumerate processes.")
        end
        expect(Launcher.run(io, true)).to.equal(nil)
        expect(state.Events).to.deepEqual({ "start" })
        expect(state.Waits).to.equal(0)
    end)

    it("still rejects an unsuccessful headless opener", function()
        const io, state = dependencies({}, function()
            return { Error = "Headless opener failed.", Ok = false }
        end)
        const ok, problem = pcall(Launcher.run, io, true)
        expect(ok).to.equal(false)
        expect(string.find(tostring(problem), "Headless opener failed.", 1, true)).to.be.ok()
        expect(state.Events).to.deepEqual({ "start" })
        expect(state.Waits).to.equal(0)
    end)
end
