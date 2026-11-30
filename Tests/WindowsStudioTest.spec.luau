--[[

WindowsStudioTest.spec

Tests Windows Studio discovery and launch command construction without a local Studio
installation. Covers both installation scopes, deterministic selection, and quoting.

--]]

const Testable = require("@devpackages/Testable")
const WindowsStudio = require("@rbxstudiocli/Helpers/WindowsStudio")
const fs = require("@lune/fs")
const process = require("@lune/process")
const expect, it = Testable.expect, Testable.it

return function()
    for _, key in { "LOCALAPPDATA", "ProgramFiles", "ProgramFiles(x86)", "ProgramW6432" } do
        it(`finds a Studio installation through "{key}"`, function()
            const directory = "C:/Install Root/Roblox/Versions"
            const executable = `{directory}/version-new/RobloxStudioBeta.exe`
            const files = {
                IsDir = function(path)
                    return path == directory
                end,
                IsFile = function(path)
                    return path == executable
                end,
                ModifiedAt = function()
                    return 10
                end,
                ReadDir = function()
                    return { "unrelated", "version-new" }
                end,
            }
            expect(WindowsStudio.findPath({ [key] = "C:\\Install Root" }, files)).to.equal(executable)
            expect(WindowsStudio.findPath({ [key] = "C:\\Install Root" }, files)).to.equal(executable)
        end)
    end

    it("chooses the newest executable rather than a hash's alphabetical order", function()
        const directory = "C:/Studio/Roblox/Versions"
        const files = {
            IsDir = function(path)
                return path == directory
            end,
            IsFile = function()
                return true
            end,
            ModifiedAt = function(path)
                return if string.find(path, "version-a", 1, true) then 20 else 10
            end,
            ReadDir = function()
                return { "version-z", "version-a" }
            end,
        }
        expect(WindowsStudio.findPath({ ProgramFiles = "C:/Studio" }, files)).to.equal(
            `{directory}/version-a/RobloxStudioBeta.exe`
        )
    end)

    it("returns nothing for absent roots or unrelated files", function()
        const files = {
            IsDir = function()
                return true
            end,
            IsFile = function()
                return false
            end,
            ModifiedAt = function()
                error("An unrelated file must not be inspected.")
            end,
            ReadDir = function()
                return { "RobloxPlayerBeta.exe" }
            end,
        }
        expect(WindowsStudio.findPath({}, files)).to.equal(nil)
        expect(WindowsStudio.findPath({ LOCALAPPDATA = "", ProgramFiles = "C:/Other" }, files)).to.equal(nil)
    end)

    it("keeps a stable result when installation paths overlap or timestamps tie", function()
        const files = {
            IsDir = function()
                return true
            end,
            IsFile = function()
                return true
            end,
            ModifiedAt = function()
                return 10
            end,
            ReadDir = function()
                return { "version-z", "version-a" }
            end,
        }
        const environment = { ProgramFiles = "C:/Programs", ProgramW6432 = "c:\\programs" }
        const expected = "C:/Programs/Roblox/Versions/version-a/RobloxStudioBeta.exe"
        expect(WindowsStudio.findPath(environment, files)).to.equal(expected)
        expect(WindowsStudio.findPath(environment, files)).to.equal(expected)
    end)

    for _, case in
        {
            { "", '""' },
            { "plain", '"plain"' },
            { "a b", '"a b"' },
            { 'a"b', '"a\\"b"' },
            { "C:\\folder\\", '"C:\\folder\\\\"' },
            { 'a\\"b', '"a\\\\\\"b"' },
            { "%PATH% & $(command)", '"%PATH% & $(command)"' },
        }
    do
        it(`quotes the native argument "{case[1]}"`, function()
            expect(WindowsStudio.quoteArgument(case[1])).to.equal(case[2])
            expect(WindowsStudio.quoteArgument(case[1])).to.equal(case[2])
        end)
    end

    it("quotes paths and arguments without invoking a Unix shell or cmd", function()
        const command = WindowsStudio.launchCommand(
            "C:/Program Files/O'Brien/RobloxStudioBeta.exe",
            { "-task", "EditFile", "-localPlaceFile", "C:/Game [1]/a'b.rbxl" },
            "C:/Home O'Brien/.rbxstudio-cli/last-launch",
            5
        )
        expect(string.find(command, "-FilePath 'C:/Program Files/O''Brien/RobloxStudioBeta.exe'", 1, true)).to.be.ok()
        expect(string.find(command, "\"C:/Game [1]/a''b.rbxl\"", 1, true)).to.be.ok()
        expect(string.find(command, "$timestamp = 'C:/Home O''Brien/.rbxstudio-cli/last-launch'", 1, true)).to.be.ok()
        expect(string.find(command, "AbandonedMutexException", 1, true)).to.be.ok()
        expect(string.find(command, "finally", 1, true)).to.be.ok()
        expect(string.find(command, "$mutex.ReleaseMutex()", 1, true)).to.be.ok()
        expect(string.find(command, "sh -c", 1, true)).to.equal(nil)
        expect(string.find(command, "cmd /c", 1, true)).to.equal(nil)
    end)

    it("omits ArgumentList for an empty argument list", function()
        const command = WindowsStudio.launchCommand("C:/Studio.exe", {}, "C:/last-launch", 5)
        expect(string.find(command, "ArgumentList", 1, true)).to.equal(nil)
        expect(string.find(command, "Start-Process -FilePath 'C:/Studio.exe' -ErrorAction Stop", 1, true)).to.be.ok()
    end)

    if process.os == "windows" then
        it("recovers a truncated timestamp and releases the mutex after a failed native launch", function()
            const allocated = process.exec("powershell", { "-NoProfile", "-Command", "[IO.Path]::GetTempFileName()" })
            assert(allocated.ok, allocated.stderr)
            const timestamp = string.gsub(allocated.stdout, "[\r\n]+$", "")
            const succeeded, problem = pcall(function()
                fs.writeFile(timestamp, "unfinished")
                const command = WindowsStudio.launchCommand("cmd.exe", { "/c", "exit", "0" }, timestamp, 1)
                const launched = process.exec("powershell", { "-NoProfile", "-NonInteractive", "-Command", command })
                assert(launched.ok, launched.stderr)
                expect(tonumber(fs.readFile(timestamp))).to.be.ok()

                const previous = fs.readFile(timestamp)
                const failing = WindowsStudio.launchCommand(`{timestamp}.missing.exe`, {}, timestamp, 1)
                const failed = process.exec("powershell", { "-NoProfile", "-NonInteractive", "-Command", failing })
                expect(failed.ok).to.equal(false)
                expect(fs.readFile(timestamp)).to.equal(previous)

                const recovered = process.exec("powershell", { "-NoProfile", "-NonInteractive", "-Command", command })
                assert(recovered.ok, recovered.stderr)
                expect(tonumber(fs.readFile(timestamp))).to.be.ok()
            end)
            fs.removeFile(timestamp)
            assert(succeeded, problem)
        end)
    end
end
