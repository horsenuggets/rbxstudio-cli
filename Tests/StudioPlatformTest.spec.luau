--[[

StudioPlatformTest.spec

Tests portable launch requests, native options, and serialization boundaries without
starting Studio or depending on installed platform tools.

--]]

const Platform = require("../Source/Rbxstudio/Platform")
const Testable = require("@devpackages/Testable")
const expect, it = Testable.expect, Testable.it

return function()
    it("resolves relative paths and preserves absolute Unix paths", function()
        for _, os in { "linux", "macos" } do
            expect(Platform.filePath(os, "My Place.rbxl", "/workspace/game")).to.equal("/workspace/game/My Place.rbxl")
            expect(Platform.filePath(os, "/other/Place.rbxlx", "/workspace/game")).to.equal("/other/Place.rbxlx")
        end
    end)

    it("normalizes Windows separators without prefixing drive or UNC absolute paths", function()
        expect(Platform.filePath("windows", "Places/My Place.rbxl", "C:\\Workspace\\Game")).to.equal(
            "C:\\Workspace\\Game\\Places\\My Place.rbxl"
        )
        expect(Platform.filePath("windows", "D:/Places/My Place.rbxl", "C:/Game")).to.equal("D:\\Places\\My Place.rbxl")
        expect(Platform.filePath("windows", "D:\\Places\\Place.rbxlx", "C:/Game")).to.equal("D:\\Places\\Place.rbxlx")
        expect(Platform.filePath("windows", "//server/share/Place.rbxl", "C:/Game")).to.equal(
            "\\\\server\\share\\Place.rbxl"
        )
        expect(Platform.filePath("windows", "\\\\server\\share\\Place.rbxl", "C:/Game")).to.equal(
            "\\\\server\\share\\Place.rbxl"
        )
        expect(function()
            Platform.filePath("windows", "D:Place.rbxl", "C:/Game")
        end).to.throw()
    end)

    it("resolves single-separator Windows paths from the drive or share root", function()
        expect(Platform.filePath("windows", "\\Places\\Place.rbxl", "C:\\Workspace\\Game")).to.equal(
            "C:\\Places\\Place.rbxl"
        )
        expect(Platform.filePath("windows", "/Places/Place.rbxl", "D:/Workspace/Game/")).to.equal(
            "D:\\Places\\Place.rbxl"
        )
        expect(Platform.filePath("windows", "\\Places\\Place.rbxl", "\\\\server\\share\\Game")).to.equal(
            "\\\\server\\share\\Places\\Place.rbxl"
        )
        expect(Platform.filePath("windows", "\\Places\\Place.rbxl", "\\\\?\\C:\\Game")).to.equal(
            "\\\\?\\C:\\Places\\Place.rbxl"
        )
    end)

    it("passes Windows opener targets literally and requests a new macOS instance", function()
        const target = "C:\\Games\\O'Brien & [1]\\Place.rbxl"
        expect(Platform.openCommand("windows", target)).to.deepEqual({
            Arguments = { target },
            Program = "explorer.exe"
        })
        const url = Platform.placeUrl("123", "456")
        expect(url).to.equal("roblox-studio:1+launchmode:edit+task:EditPlace+placeId:123+universeId:456")
        expect(Platform.openCommand("windows", url).Arguments).to.deepEqual({ url })
        expect(Platform.openCommand("macos", url)).to.deepEqual({ Arguments = { "-n", url }, Program = "open" })
        expect(Platform.openCommand("macos", "/Games/My Place.rbxl").Arguments).to.deepEqual({
            "-n",
            "/Games/My Place.rbxl"
        })
        expect(function()
            Platform.openCommand("linux", target)
        end).to.throw()
    end)

    it("parses only Studio PIDs from tasklist CSV and deduplicates Unix process lists", function()
        const output = table.concat({
            '"RobloxStudioBeta.exe","123","Console","1","100,000 K"',
            '"RobloxPlayerBeta.exe","999","Console","1","12,000 K"',
            '"RobloxStudioBeta.exe","456","Console","2","500 K"',
            '"RobloxStudioBeta.exe","123","Console","1","100,000 K"'
        }, "\r\n")
        expect(Platform.processIds("windows", output)).to.deepEqual({ ["123"] = true, ["456"] = true })
        for _, os in { "linux", "macos" } do
            expect(Platform.processIds(os, " 123\n456\n123\n")).to.deepEqual({ ["123"] = true, ["456"] = true })
            expect(Platform.processIds(os, "")).to.deepEqual({})
        end
        expect(Platform.processIds("windows", "INFO No tasks are running.")).to.deepEqual({})
    end)

    it("requests exact Studio process names when listing processes", function()
        expect(Platform.listCommand("windows")).to.deepEqual({
            Arguments = { "/FI", "IMAGENAME eq RobloxStudioBeta.exe", "/FO", "CSV", "/NH" },
            Program = "tasklist"
        })
        expect(Platform.listCommand("macos")).to.deepEqual({ Arguments = { "-x", "RobloxStudio" }, Program = "pgrep" })
        expect(Platform.listCommand("linux")).to.deepEqual({ Arguments = { "-x", "roblox-studio" }, Program = "pgrep" })
    end)

    it("supports local places, projects, and disabling plugins in native file arguments", function()
        const path = "C:/Game/O'Brien & [1].rbxlx"
        expect(Platform.fileArguments(path, false)).to.deepEqual({ "-task", "EditFile", "-localPlaceFile", path })
        expect(Platform.fileArguments(path, false, false)).to.deepEqual(Platform.fileArguments(path, false))
        expect(Platform.fileArguments(path, false, true)).to.deepEqual({
            "-task",
            "EditFile",
            "-localPlaceFile",
            path,
            "-disableLoadUserPlugins"
        })
        expect(Platform.fileArguments("default.project.json", true, true)).to.deepEqual({
            "-task",
            "EditFile",
            "-localProjectFile",
            "default.project.json",
            "-disableLoadUserPlugins"
        })
    end)

    it("preserves native place revision, script, line, and plugin options", function()
        const base = { "-task", "EditPlace", "-placeId", "123", "-universeId", "456" }
        expect(Platform.placeArguments("123", "456")).to.deepEqual(base)
        expect(Platform.placeArguments("123", "456", {})).to.deepEqual(base)
        const scriptPath = "game.ServerScriptService.O'Brien & [1]"
        expect(Platform.placeArguments("123", "456", {
            Line = 42,
            NoPlugins = true,
            ScriptPath = scriptPath,
            Version = "7"
        })).to.deepEqual({
            "-task",
            "EditPlaceRevision",
            "-placeId",
            "123",
            "-universeId",
            "456",
            "-placeVersion",
            "7",
            "-openScriptPath",
            scriptPath,
            "-startLine",
            "42",
            "-endLine",
            "42",
            "-disableLoadUserPlugins"
        })
        expect(Platform.placeArguments("123", "456", { ScriptPath = scriptPath, NoPlugins = false })).to.deepEqual({
            "-task",
            "EditPlace",
            "-placeId",
            "123",
            "-universeId",
            "456",
            "-openScriptPath",
            scriptPath
        })
        expect(Platform.placeArguments("123", "456", { Line = 1 })).to.deepEqual({
            "-task",
            "EditPlace",
            "-placeId",
            "123",
            "-universeId",
            "456",
            "-startLine",
            "1",
            "-endLine",
            "1"
        })
    end)

    it("keeps Unix executable and arguments outside shell source during serialization", function()
        const command = {
            Arguments = { "", "a b", "O'Brien", "$(touch unwanted); &", 'a"b', "line\nbreak" },
            Program = "/Applications/Studio & [1]/Studio"
        }
        const original = table.clone(command.Arguments)
        for _, os in { "linux", "macos" } do
            const directory = "/tmp/launch O'Brien & [1]"
            const serialized = Platform.serializedCommand(os, command, directory)
            expect(serialized.Program).to.equal(if os == "macos" then "lockf" else "flock")
            expect(serialized.Arguments[1]).to.equal(if os == "macos" then "-k" else "--close")
            const shellIndex = assert(table.find(serialized.Arguments, "sh"))
            expect(serialized.Arguments[shellIndex - 1]).to.equal(`{directory}/launch.lock`)
            expect(serialized.Arguments[shellIndex + 1]).to.equal("-c")
            const script = serialized.Arguments[shellIndex + 2]
            expect(string.find(script, 'exec "$@"', 1, true)).to.be.ok()
            expect(string.find(script, command.Program, 1, true)).to.equal(nil)
            expect(string.find(script, "$(touch unwanted)", 1, true)).to.equal(nil)
            expect({ unpack(serialized.Arguments, shellIndex + 4) }).to.deepEqual({
                `{directory}/last-launch`,
                if os == "macos" then "RobloxStudio" else "roblox-studio",
                command.Program,
                unpack(original)
            })
        end
        expect(command.Arguments).to.deepEqual(original)
    end)

    it("reads the process baseline taken inside the serialized launch", function()
        expect(Platform.launchBaseline("WAIT 3\nRBXSTUDIO_BEFORE 123,456\r\n")).to.deepEqual({
            ["123"] = true,
            ["456"] = true
        })
        expect(Platform.launchBaseline("RBXSTUDIO_BEFORE \n")).to.deepEqual({})
        expect(Platform.launchBaseline("The native lock could not be acquired.")).to.equal(nil)
    end)

    it("quotes Windows serialization values as literals rather than PowerShell expressions", function()
        const serialized = Platform.serializedCommand("windows", {
            Arguments = { "a b", "O'Brien", "$(Get-Process); &", 'a"b', "C:\\tail\\" },
            Program = "C:/Studio O'Brien/Studio.exe"
        }, "C:/Home O'Brien/.rbxstudio-cli")
        expect(serialized.Program).to.equal("powershell")
        expect({ unpack(serialized.Arguments, 1, 3) }).to.deepEqual({ "-NoProfile", "-NonInteractive", "-Command" })
        expect(#serialized.Arguments).to.equal(4)
        const script = serialized.Arguments[4]
        expect(string.find(script, "-FilePath 'C:/Studio O''Brien/Studio.exe'", 1, true)).to.be.ok()
        expect(string.find(script, "$timestamp = 'C:/Home O''Brien/.rbxstudio-cli/last-launch'", 1, true)).to.be.ok()
        expect(
            string.find(script, [[-ArgumentList '"a b" "O''Brien" "$(Get-Process); &" "a\"b" "C:\tail\\"']], 1, true)
        ).to.be.ok()
    end)
end
