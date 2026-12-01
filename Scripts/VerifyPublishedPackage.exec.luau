#!/usr/bin/env -S lune run

--[[

VerifyPublishedPackage.exec

Installs the exact release version in an isolated consumer before tagging a release. This
checks registry availability even when the publisher exits successfully after an HTTP
error.

[Usage] ./Scripts/VerifyPublishedPackage.exec.luau

--]]

const fs = require("@lune/fs")
const process = require("@lune/process")
const serde = require("@lune/serde")

const VerifyPublishedPackage = {}

function VerifyPublishedPackage.exec()
    assert(#process.args == 0, "[Usage] ./Scripts/VerifyPublishedPackage.exec.luau")
    const manifest = serde.decode("toml", fs.readFile("wally.toml"))
    if not fs.isDir("Build") then
        fs.writeDir("Build")
    end
    const directory = fs.createTempDir("Build", "WallyVerify.")
    const completed, problem = pcall(function()
        fs.writeFile(
            `{directory}/wally.toml`,
            serde.encode("toml", {
                package = {
                    name = "verification/rbxstudio-consumer",
                    private = true,
                    realm = manifest.package.realm,
                    registry = manifest.package.registry,
                    version = "0.0.0"
                },
                dependencies = { Rbxstudio = `{manifest.package.name}@={manifest.package.version}` }
            })
        )
        const result = process.exec("wally", { "install", "--project-path", directory }, { stdio = "inherit" })
        assert(
            result.ok,
            `The published package "{manifest.package.name}@{manifest.package.version}" could not be installed.`
        )
        fs.writeFile(`{directory}/.luaurc`, serde.encode("json", { aliases = { packages = "./Packages/" } }))
        const imported = process.exec("lune", { "run", "-" }, {
            cwd = directory,
            env = { HOME = "", USERPROFILE = "" },
            stdio = {
                stdin = [[
                    const Studio = require("@packages/Rbxstudio")
                    assert(type(Studio.openFile) == "function")
                    assert(type(Studio.openPlace) == "function")
                    assert(type(Studio.openFileCommand) == "function")
                ]]
            }
        })
        assert(imported.ok, `The published library could not be imported.\n{imported.stderr}`)
        assert(imported.stdout == "", "Importing the published library must not execute CLI commands.")
        fs.writeFile(
            `{directory}/default.project.json`,
            serde.encode("json", { name = "RbxstudioConsumer", tree = { ["$path"] = "Packages" } })
        )
        const mapped = process.exec("rojo", { "sourcemap", "default.project.json" }, { cwd = directory })
        assert(mapped.ok, `The published library could not be mapped by Rojo.\n{mapped.stderr}`)
    end)
    fs.removeDir(directory)
    assert(completed, problem)
    print(`Verified published package "{manifest.package.name}@{manifest.package.version}".`)
end

VerifyPublishedPackage.exec()
