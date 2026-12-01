#!/usr/bin/env -S lune run

--[[

RunTests.exec

Executes all test suites and exits with appropriate status code. Optionally pass a test
name as an argument to run only that test suite.

[Usage] ./Scripts/RunTests.exec.luau [TestName]

--]]

const Testable = require("@devpackages/Testable")
const process = require("@lune/process")

const TESTS = {
    { Name = "CliReleaseTest", Func = require("../Tests/CliReleaseTest.spec") },
    { Name = "CookieHelpersTest", Func = require("../Tests/CookieHelpersTest.spec") },
    { Name = "ExampleTest", Func = require("../Tests/ExampleTest.spec") },
    { Name = "FileLauncherTest", Func = require("../Tests/FileLauncherTest.spec") },
    { Name = "LinuxLaunchLockTest", Func = require("../Tests/LinuxLaunchLockTest.spec") },
    { Name = "LogHelpersTest", Func = require("../Tests/LogHelpersTest.spec") },
    { Name = "OpenCommandTest", Func = require("../Tests/OpenCommandTest.spec") },
    { Name = "PlatformHelpersTest", Func = require("../Tests/PlatformHelpersTest.spec") },
    { Name = "PowerShellTest", Func = require("../Tests/PowerShellTest.spec") },
    { Name = "ProjectHelpersTest", Func = require("../Tests/ProjectHelpersTest.spec") },
    { Name = "RojoHelpersTest", Func = require("../Tests/RojoHelpersTest.spec") },
    { Name = "StudioLauncherTest", Func = require("../Tests/StudioLauncherTest.spec") },
    { Name = "StudioLibraryTest", Func = require("../Tests/StudioLibraryTest.spec") },
    { Name = "StudioPlatformTest", Func = require("../Tests/StudioPlatformTest.spec") },
    { Name = "TimeHelpersTest", Func = require("../Tests/TimeHelpersTest.spec") },
    { Name = "WindowsStudioTest", Func = require("../Tests/WindowsStudioTest.spec") }
}

const RunTests = {}

function RunTests.exec()
    Testable.configure({ InjectGlobals = false })

    const filterName = process.args[1]
    local testsToRun = TESTS

    if filterName then
        testsToRun = {}
        for _, test in TESTS do
            if test.Name == filterName then
                table.insert(testsToRun, test)
            end
        end

        if #testsToRun == 0 then
            print(`No test suite found with name "{filterName}".`)
            print("Available test suites:")
            for _, test in TESTS do
                print(`- {test.Name}`)
            end
            process.exit(1)
        end
    end

    const _, passed = Testable.run(testsToRun)
    process.exit(if passed then 0 else 1)
end

RunTests.exec()
