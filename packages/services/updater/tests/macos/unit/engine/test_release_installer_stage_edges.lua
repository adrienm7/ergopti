--- tests/unit/updater/engine/test_release_installer_stage_edges.lua

--- ==============================================================================
--- MODULE: Chosen Release Staging Edges (macOS)
--- DESCRIPTION:
--- Every refusal before the staging child starts, the request and environment it
--- receives, the classification of its exit, and the download progress poll.
--- Ports only: no script runs.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's file name comes from the products manifest.
local APP_NAME = require("core.text._generated.repo_paths").products["app.file_stem"]
local Fixture = require("tests.unit.updater.engine.release_installer_fixture")

local with_installer, logged = Fixture.with_installer, Fixture.logged

--- Stages one asset and returns the spawned call and the recorded answers.
local function staged(Installer, world, asset, on_progress)
	local answers = {}
	local started = Installer.stage(asset or Fixture.asset(), function(...) answers[#answers + 1] = table.pack(...) end,
		on_progress)
	return started, world.spawns[#world.spawns], answers
end

helpers.describe("release staging: refusals before any child starts", function()
	helpers.it("needs a packaged app and a declared archive format", function()
		with_installer({ env = {} }, function(Installer, world, lines)
			helpers.assert_eq(Installer.stage(Fixture.asset(), print), false)
			helpers.assert_eq(Installer.stage(nil, print), false)
			local errors = require("tests.unit.updater.engine.updater_log_fixture").texts(lines, "error")
			helpers.assert_eq(#errors, 2)
			for index, tag in ipairs({ Fixture.TAG, "nil" }) do
				local head = "Cannot stage " .. tag .. ": this is not a packaged "
				helpers.assert_eq(errors[index]:sub(1, #head), head)
				helpers.assert_true(errors[index]:sub(#head + 1):match("^%a+%.$") ~= nil, errors[index])
			end
			helpers.assert_eq(lines[#lines].tag, "updater.release_installer")
			helpers.assert_eq(#world.spawns, 0)
		end)
		with_installer({}, function(Installer, world, lines)
			helpers.assert_eq(Installer.stage(nil, print), false)
			helpers.assert_eq(Installer.stage("v1.0.0", print), false)
			helpers.assert_eq(Installer.stage(Fixture.asset({ format = "dmg" }), print), false)
			local refusal = "Cannot stage a release without its declared native archive format."
			logged(lines, "error", { refusal, refusal, refusal })
			helpers.assert_eq(#world.spawns, 0)
		end)
	end)

	for label, content in pairs({ unreadable = false, no_budget = "{}" }) do
		helpers.it("refuses without the shared archive budget (" .. label .. ")", function()
			with_installer({ files = { ["updater/data/defaults.json"] = content } }, function(Installer, world, lines)
				helpers.assert_eq(Installer.stage(Fixture.asset(), print), false)
				logged(lines, "error", { "Cannot stage " .. Fixture.TAG
					.. ": the shared release archive budget is unavailable." })
				helpers.assert_eq(#world.spawns, 0)
			end)
		end)
		helpers.it("refuses without the shared proxy policy (" .. label .. ")", function()
			with_installer({ files = { ["proxy_policy.json"] = content } }, function(Installer, world, lines)
				helpers.assert_eq(Installer.stage(Fixture.asset(), print), false)
				logged(lines, "error", { "The release proxy policy is unavailable." })
				helpers.assert_eq(#world.spawns, 0)
			end)
		end)
	end

	helpers.it("refuses an address the proxy policy cannot route", function()
		with_installer({}, function(Installer, world, lines)
			helpers.assert_eq(Installer.stage(Fixture.asset({ url = "ftp://example.test/a.zip" }), print), false)
			logged(lines, "error", { "The release proxy route is invalid." })
			helpers.assert_eq(#world.spawns, 0)
		end)
	end)

	helpers.it("checks system curl by name before an explicit proxy route", function()
		with_installer({ env = { ERGOPTI_LAUNCHER_EXECUTABLE = Fixture.EXECUTABLE, HTTPS_PROXY = "http://p:8" },
			curl = false }, function(Installer, world)
			helpers.assert_eq(Installer.stage(Fixture.asset(), print), false)
			helpers.assert_eq(world.curl_checks, { "the release download" })
			helpers.assert_eq(#world.spawns, 0)
		end)
	end)
end)

helpers.describe("release staging: the child and its answer", function()
	helpers.it("starts the constant script with the exact arguments and says what it does", function()
		with_installer({}, function(Installer, world, lines)
			local started, call = staged(Installer, world)
			helpers.assert_eq(started, true)
			helpers.assert_eq(call.executable, "/bin/sh")
			local stage_dir = call.args[6]
			helpers.assert_eq(call.args, { "-c", Installer.STAGE_SCRIPT, "stage", Fixture.URL, Fixture.DIGEST,
				stage_dir, "0.0.0-dev.139", Fixture.APP, "zip", APP_NAME .. ".app" })
			logged(lines, "start", { "Downloading and verifying " .. Fixture.TAG .. " into " .. stage_dir .. "…" })
			helpers.assert_eq(#world.polls, 0, "no observer, no size poll")
		end)
	end)

	helpers.it("names each stage by the time and an attempt number", function()
		with_installer({ env = { ERGOPTI_LAUNCHER_EXECUTABLE = "/Users/a//" .. APP_NAME .. ".app/Contents/MacOS/" .. APP_NAME } },
			function(Installer, world)
				local date = os.date
				os.date = function(format) return format end
				local ok, err = pcall(function()
					local _, first = staged(Installer, world)
					local _, second = staged(Installer, world)
					local stem = "/Users/a/.ergopti-release-install-!%Y%m%d-%H%M%S-"
					helpers.assert_eq({ first.args[6], second.args[6] }, { stem .. "1", stem .. "2" })
				end)
				os.date = date
				helpers.assert_true(ok, tostring(err))
			end)
	end)

	helpers.it("sends a request just under the worker's size bound", function()
		with_installer({}, function(Installer, world)
			local Codec = require("core.fs.adapters.json_codec")
			local encode = Codec.encode
			Codec.encode = function() return string.rep("x", 65535) end
			local ok, started = pcall(Installer.stage, Fixture.asset(), print)
			Codec.encode = encode
			helpers.assert_eq({ ok, started, #world.spawns }, { true, true, 1 })
		end)
	end)

	helpers.it("places the stage beside an app at the filesystem root", function()
		with_installer({ env = { ERGOPTI_LAUNCHER_EXECUTABLE = "/" .. APP_NAME .. ".app/Contents/MacOS/" .. APP_NAME } },
			function(Installer, world)
				local _, call = staged(Installer, world)
				helpers.assert_true(call.args[6]:match("^/%.ergopti%-release%-install%-") ~= nil, call.args[6])
			end)
	end)
end)

helpers.describe("release staging: the exit classification", function()
	helpers.it("answers the verified app once and logs it", function()
		with_installer({}, function(Installer, world, lines)
			local _, call, answers = staged(Installer, world)
			local app = call.args[6] .. "/app/" .. APP_NAME .. ".app"
			call.on_done(0, "READY " .. app .. "\n", "")
			helpers.assert_eq(answers[1][1], app)
			helpers.assert_nil(answers[1][2])
			helpers.assert_nil(answers[1][3])
			logged(lines, "success", { "Release " .. Fixture.TAG .. " downloaded and verified." })
			logged(lines, "error", {})
		end)
	end)

	for _, case in ipairs({
		{ code = 10, stage = "download" }, { code = 19, stage = "download" }, { code = 3, stage = "download" },
		{ code = nil, stage = "download" }, { code = 20, stage = "verify" }, { code = 21, stage = "verify" },
		{ code = 28, stage = "verify" }, { code = 27, stage = "signature" }, { code = 0, stage = "verify" },
		{ code = 1, stage = "download", ready = true },
	}) do
		helpers.it("classifies exit " .. tostring(case.code) .. " as a " .. case.stage .. " failure", function()
			with_installer({}, function(Installer, world, lines)
				local _, call, answers = staged(Installer, world)
				local stdout = case.ready and ("READY " .. call.args[6] .. "/app/" .. APP_NAME .. ".app\n")
					or "FAILED curl:6\n"
				call.on_done(case.code, stdout, "curl: (6) no host \n\n")
				local detail = "exit " .. tostring(case.code) .. ": curl: (6) no host"
				helpers.assert_nil(answers[1][1])
				helpers.assert_eq(answers[1][2], case.stage)
				helpers.assert_eq(answers[1][3], detail)
				if case.stage == "download" then
					helpers.assert_eq(answers[1][4], Installer.failure_receipt(stdout))
				else
					helpers.assert_nil(answers[1][4])
				end
				logged(lines, "error", { "Release " .. Fixture.TAG .. " refused at the " .. case.stage
					.. "; its stage " .. call.args[6] .. " is removed (" .. detail .. ")." })
				logged(lines, "success", {})
			end)
		end)
	end

	helpers.it("survives a child that answers no text at all", function()
		with_installer({}, function(Installer, world)
			local _, call, answers = staged(Installer, world)
			call.on_done(0, nil, nil)
			helpers.assert_eq(answers[1][2], "verify")
			helpers.assert_eq(answers[1][3], "exit 0: ")
		end)
	end)

	helpers.it("reads a failure fact only from a whole text line", function()
		with_installer({}, function(Installer)
			helpers.assert_eq(Installer.failure_receipt("FAILED curl:60\n").curl_exit, 60)
			for _, stdout in ipairs({ "note\nFAILED curl:60\n", "FAILED curl:60\nmore", "FAILED curl:60", 60 }) do
				helpers.assert_eq(Installer.failure_receipt(stdout), {}, tostring(stdout))
			end
			helpers.assert_eq(Installer.failure_receipt(nil), {})
		end)
	end)
end)

helpers.describe("release staging: the download progress poll", function()
	for label, spawn in pairs({
		no_handle = function() return nil end,
		refused = function() return { start = function() return false end } end,
		not_boolean = function() return { start = function() return 1 end } end,
		text_handle = function() return "handle" end,
	}) do
		helpers.it("reports an unstarted child and polls nothing (" .. label .. ")", function()
			with_installer({ spawn = spawn }, function(Installer, world)
				local started = staged(Installer, world, nil, function() end)
				helpers.assert_eq(started, false)
				helpers.assert_eq(#world.polls, 0)
			end)
		end)
	end

	helpers.it("starts no poll for a child that already answered", function()
		with_installer({ spawn = function(on_done)
			return { start = function()
				on_done(10, "", "")
				return true
			end }
		end }, function(Installer, world)
			helpers.assert_eq(staged(Installer, world, nil, function() end), true)
			helpers.assert_eq(#world.polls, 0)
			helpers.assert_eq(world.cancels, 0)
		end)
	end)

	helpers.it("needs a function to observe progress", function()
		with_installer({}, function(Installer, world)
			helpers.assert_eq(staged(Installer, world, nil, "observer"), true)
			helpers.assert_eq(#world.polls, 0)
		end)
	end)
end)

helpers.describe("release staging: the reported download sizes", function()
	helpers.it("tells each new size at the shared frame and cancels its poll once", function()
		with_installer({}, function(Installer, world, lines)
			local told = {}
			local sizes = { false, 10, 10, 4000 }
			local paths = {}
			Installer._file_size = function(path)
				paths[#paths + 1] = path
				return table.remove(sizes, 1) or nil
			end
			local _, call = staged(Installer, world, nil, function(done, total) told[#told + 1] = { done, total } end)
			local frame = require("core.timing.engine.timings").sec("ui", "download_progress_frame_ms")
			helpers.assert_eq(world.polls[1].seconds, frame)
			for _ = 1, 4 do world.polls[1].fn() end
			helpers.assert_eq(told, { { 10 }, { 4000 } }, "no size and an unchanged size tell nothing")
			logged(lines, "error", {})
			helpers.assert_eq(paths[1], call.args[6] .. "/release.zip")
			call.on_done(10, "", "")
			call.on_done(10, "", "")
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == world.polls[1])
		end)
	end)

	helpers.it("logs a raising observer and keeps polling", function()
		with_installer({}, function(Installer, world, lines)
			local size = 0
			Installer._file_size = function()
				size = size + 1
				return size
			end
			staged(Installer, world, Fixture.asset({ size = 1 }), function() error("window gone", 0) end)
			world.polls[1].fn()
			world.polls[1].fn()
			local line = "The release download progress observer raised: window gone."
			logged(lines, "error", { line, line })
		end)
	end)

	helpers.it("reads the size of a present file only", function()
		local answer
		with_installer({ path_status = function() return answer[1], answer[2] end }, function(Installer)
			for _, case in ipairs({ { "present", { size = 12 }, 12 }, { "absent", { size = 12 } },
				{ "present", "attributes" }, { "present", { size = "12" } }, { "present", {} } }) do
				answer = case
				helpers.assert_eq(Installer._file_size("/tmp/release.zip"), case[3])
			end
		end)
	end)
end)
