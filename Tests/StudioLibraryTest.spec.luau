--[[

StudioLibraryTest.spec

Tests package imports and recoverable public API failures without starting Studio. A fresh
subprocess removes home variables before importing to catch CLI or environment side
effects.

--]]

const Platform = require("../Source/Rbxstudio/Platform")
const PowerShell = require("../Source/Rbxstudio/PowerShell")
const Rbxstudio = require("../")
const Testable = require("@devpackages/Testable")
const process = require("@lune/process")
const serde = require("@lune/serde")
const expect, it = Testable.expect, Testable.it

return function()
    it("exports callable library operations from the package root", function()
        for _, name in { "isRunning", "launch", "openFile", "openFileCommand", "openPlace" } do
            expect(type(Rbxstudio[name])).to.equal("function")
        end
        expect(Rbxstudio).to.equal(require("../Source/Rbxstudio"))
    end)

    it("maps the library and its helpers into a Rojo sourcemap", function()
        const result = process.exec("rojo", { "sourcemap", "default.project.json" })
        assert(result.ok, result.stderr)
        const sourcemap = serde.decode("json", result.stdout)
        expect(sourcemap.className).to.equal("ModuleScript")
        local hasLauncher = false
        for _, child in sourcemap.children do
            hasLauncher = hasLauncher or child.name == "Launcher"
        end
        expect(hasLauncher).to.equal(true)
    end)

    it("imports without a home directory or CLI dispatch in a fresh process", function()
        const result = process.exec("lune", { "run", "-", "--help" }, {
            stdio = {
                stdin = [[
                    const process = require("@lune/process")
                    process.env.HOME = nil
                    process.env.USERPROFILE = nil
                    const library = require("./")
                    assert(type(library.openFile) == "function")
                    assert(type(library.openPlace) == "function")
                    print("Library import completed.")
                ]]
            }
        })
        assert(result.ok, result.stderr)
        expect(result.stdout).to.equal("Library import completed.\n")
        expect(result.stderr).to.equal("")
    end)

    it("throws a catchable missing-file error rather than terminating the caller", function()
        const ok, problem = pcall(Rbxstudio.openFile, "Tests/nonexistent-launcher-file/Place.rbxl")
        expect(ok).to.equal(false)
        expect(string.find(tostring(problem), "File not found", 1, true)).to.be.ok()
    end)

    it("rejects invalid place IDs before any network or launch operation", function()
        for _, id in { "", "0", "-1", "1.5", "123abc", " 123", "1e3", "123+universeId:456" } do
            const ok, problem = pcall(Rbxstudio.openPlace, id)
            expect(ok).to.equal(false)
            expect(string.find(tostring(problem), "positive integer", 1, true)).to.be.ok()
        end
    end)

    it("quotes recovery commands without evaluating path metacharacters", function()
        if process.os == "linux" then
            return
        end
        const path = "Places/O'Brien & $(unexpected) [1].rbxl"
        const absolute = Platform.filePath(process.os, path, process.cwd)
        const command = Rbxstudio.openFileCommand(path)
        if process.os == "windows" then
            expect(command).to.equal(`explorer.exe {PowerShell.quote(absolute)}`)
        else
            const directory = string.gsub(process.cwd, "/+$", "")
            expect(command).to.equal(`open -n '{directory}/Places/O'\\''Brien & $(unexpected) [1].rbxl'`)
        end
    end)
end
