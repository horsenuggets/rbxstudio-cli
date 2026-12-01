--[[

LinuxLaunchLockTest.spec

Checks that a detached child cannot retain the launch lock after its opener returns. Uses
an isolated native lock and a disposable background process, without starting Studio.

--]]

const Platform = require("../Source/Rbxstudio/Platform")
const Testable = require("@devpackages/Testable")
const fs = require("@lune/fs")
const process = require("@lune/process")
const expect, it = Testable.expect, Testable.it

return function()
    if process.os ~= "linux" then
        return
    end
    it("releases the native launch lock while the detached process is still alive", function()
        if not fs.isDir("Build") then
            fs.writeDir("Build")
        end
        const directory = fs.createTempDir("Build", "LaunchLock.")
        local child: string? = nil
        const completed, problem = pcall(function()
            const command = Platform.serializedCommand("linux", {
                Arguments = {
                    "-c",
                    [[
                    sleep 30 >/dev/null 2>&1 &
                    printf 'CHILD %s\n' "$!"
                ]]
                },
                Program = "sh"
            }, directory)
            const opened = process.exec(command.Program, command.Arguments)
            assert(opened.ok, opened.stderr)
            child = assert(string.match(opened.stdout, "CHILD (%d+)"), "The detached child must report its PID.")
            assert(process.exec("kill", { "-0", assert(child) }).ok, "The detached child must still be running.")
            const acquired = process.exec("flock", { "--nonblock", `{directory}/launch.lock`, "true" })
            expect(acquired.ok).to.equal(true)
        end)
        if child then
            process.exec("kill", { child })
        end
        fs.removeDir(directory)
        assert(completed, problem)
    end)
end
