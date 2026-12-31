--- tests/unit/core/lifecycle/reload/test_restart_pause_contract.lua

--- ==============================================================================
--- MODULE: Restart Pause Handoff Contract
--- DESCRIPTION:
--- The handoff is written once, read once and never guessed: every refused file
--- operation and every malformed record stops the restart or the startup, and
--- only an acknowledged pause consumes the record. Every file port is an
--- in-memory double.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.reload.restart_pause"
local MARKER = "/data/app/storage.json.restart-pause"

--- Loads a private handoff over an in-memory disk.
--- @param world table { disk = string|nil, storage_raises, read = function|nil, mkdir = function|nil, write = function|nil, remove = function|nil }
--- @return table handoff
--- @return table calls { mkdir = {}, removed = {} }
local function load_handoff(world)
	local calls = { mkdir = {}, removed = {} }
	local names = { "core.fs.adapters.file_system", "core.fs.adapters.storage", "core.process.adapters.shell_runner",
		"core.text.engine.toml_codec.writer", "luv" }
	--- Reads the in-memory marker as the file adapter does.
	local function read_with_status(path)
		if world.read then return world.read(path) end
		if path ~= MARKER or world.disk == nil then return nil, "absent" end
		return world.disk, "ok"
	end
	local restore = helpers.keep_loaded(names)
	package.loaded[names[1]] = {
		read_with_status = read_with_status, delete = function() return true end,
		write_if_unchanged = function(path, content, expected)
			if world.write then return world.write(path, content) end
			if path ~= MARKER or expected.status ~= "absent" or world.disk ~= nil then return false end
			world.disk = content
			return true
		end,
	}
	package.loaded[names[2]] = { path = function()
		if world.storage_raises then error("no data folder", 0) end
		return "/data/app/storage.json"
	end }
	package.loaded[names[3]] = {
		quote = function(text) return "'" .. text .. "'" end,
		run = function(command)
			calls.mkdir[#calls.mkdir + 1] = command
			if world.mkdir then return world.mkdir() end
			return true
		end,
	}
	package.loaded[names[4]] = { remove_if_unchanged = function(path, files, expected)
		calls.removed[#calls.removed + 1] = { path, expected }
		assert(files.read_with_status == read_with_status and type(files.delete) == "function", "the removal needs its file ports")
		if world.remove then return world.remove() end
		if world.disk ~= expected.content or expected.status ~= "ok" then return false, "changed" end
		world.disk = nil
		return true
	end }
	package.loaded[names[5]] = { os_getpid = function() return 41 end, hrtime = function() return 9000 end }
	local ok, handoff = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(handoff, 0) end
	return handoff, calls
end

--- A handoff record as a restart publishes it.
--- @param paused string
--- @param number number
--- @return string
local function record(paused, number)
	return "ERGOPTI_RESTART_PAUSE_V1\npaused=" .. paused .. "\nowner=41:9000:" .. number .. "\n"
end

--- A controller in one pause state.
--- @param paused boolean|nil
--- @param answer boolean|nil What toggle_pause answers; true by default.
--- @param stuck boolean|nil Whether the state ignores the toggle.
--- @return table controller
local function controller(paused, answer, stuck)
	local self = { paused = paused, toggles = 0 }
	function self.is_paused() return self.paused end
	function self.toggle_pause()
		self.toggles = self.toggles + 1
		if not stuck then self.paused = not self.paused end
		return answer ~= false
	end
	return self
end

helpers.describe("restart pause: publication", function()
	helpers.it("publishes the live state in its own folder, numbered per attempt", function()
		local world = {}
		local handoff, calls = load_handoff(world)
		local lease = handoff.prepare(true)
		helpers.assert_eq({ lease.path, lease.content, world.disk }, { MARKER, record("true", 1), record("true", 1) })
		helpers.assert_eq(#calls.mkdir, 1)
		helpers.assert_contains(calls.mkdir[1], "mkdir -p -- '/data/app' 2>/dev/null")
		helpers.assert_eq(handoff.rollback(lease), true)
		helpers.assert_nil(world.disk, "a refused restart leaves no record")
		handoff.prepare(false)
		helpers.assert_eq(world.disk, record("false", 2))
	end)

	helpers.it("retires only the image it published", function()
		local world = {}
		local handoff = load_handoff(world)
		local lease = handoff.prepare(true)
		world.disk = record("false", 9)
		helpers.assert_eq(handoff.rollback(lease), false)
		helpers.assert_eq(world.disk, record("false", 9))
		world.remove = function() error("refused") end
		helpers.assert_eq(handoff.rollback(lease), false, "a raising removal retired nothing")
		world.remove = function() return nil end
		helpers.assert_eq(handoff.rollback(lease), false, "an unacknowledged removal retired nothing")
	end)

	helpers.it("refuses the restart before it writes anything", function()
		for label, case in pairs({
			["state type"] = { {}, "true", "boolean" },
			["data folder"] = { { storage_raises = true }, true, "no data folder" },
			["pending record"] = { { disk = record("true", 1) }, true, "pending" },
			["raising read"] = { { read = function() error("absent") end }, true, "pending or unreadable" },
			["unreadable record"] = { { read = function() return nil, "error" end }, true, "pending or unreadable" },
			["raising mkdir"] = { { mkdir = function() error("refused") end }, true, "directory" },
			["refused mkdir"] = { { mkdir = function() return false end }, true, "directory" },
		}) do
			local before = case[1].disk
			local wrote = false
			case[1].write = function() wrote = true; return true end
			local lease, detail = load_handoff(case[1]).prepare(case[2])
			helpers.assert_nil(lease, label)
			helpers.assert_contains(detail, case[3], label)
			helpers.assert_eq({ wrote, case[1].disk }, { false, before }, label)
		end
	end)

	helpers.it("takes back a publication that was not acknowledged", function()
		local world = {}
		for label, answer in pairs({ refused = function() return false end, raised = function() error("lost") end }) do
			world.disk = nil
			world.write = function(_, content) world.disk = content; return answer() end
			local handoff, calls = load_handoff(world)
			local lease, detail = handoff.prepare(true)
			helpers.assert_nil(lease, label)
			helpers.assert_contains(detail, "not acknowledged", label)
			helpers.assert_eq(calls.removed, { { MARKER, { status = "ok", content = record("true", 1) } } }, label)
			helpers.assert_nil(world.disk, label .. ": the bytes that did land are withdrawn")
		end
	end)
end)

helpers.describe("restart pause: restoration", function()
	helpers.it("leaves an ordinary start alone", function()
		local running = controller(false)
		local handoff, calls = load_handoff({})
		helpers.assert_eq({ handoff.restore(running) }, { true })
		helpers.assert_eq({ running.toggles, #calls.removed }, { 0, 0 })
	end)

	helpers.it("applies the recorded state once and consumes the record", function()
		for paused, toggles in pairs({ ["true"] = 1, ["false"] = 0 }) do
			local world, running = { disk = record(paused, 3) }, controller(false)
			helpers.assert_eq({ load_handoff(world).restore(running) }, { true }, paused)
			helpers.assert_eq({ running.toggles, tostring(running.paused), world.disk == nil }, { toggles, paused, true })
		end
	end)

	helpers.it("refuses a record it cannot locate, read or parse", function()
		for label, case in pairs({
			["data folder"] = { { storage_raises = true }, "no data folder" },
			["raising read"] = { { read = function() error("lost") end }, "unreadable" },
			-- The absent status of a call that raised proves nothing.
			["raised absent"] = { { read = function() error("absent", 0) end }, "unreadable" },
			["refused read"] = { { read = function() return record("true", 1), "error" end }, "unreadable" },
			["no bytes"] = { { read = function() return nil, "ok" end }, "invalid" },
			["unknown state"] = { { disk = record("maybe", 1) }, "invalid" },
			["other version"] = { { disk = (record("true", 1):gsub("V1", "V2")) }, "invalid" },
			["trailing bytes"] = { { disk = record("true", 1) .. "x" }, "invalid" },
		}) do
			local running, before = controller(false), case[1].disk
			local restored, detail = load_handoff(case[1]).restore(running)
			helpers.assert_eq(restored, false, label)
			helpers.assert_contains(detail, case[2], label)
			helpers.assert_eq({ running.toggles, case[1].disk }, { 0, before }, label)
		end
	end)

	helpers.it("keeps the record until the pause is acknowledged", function()
		for label, case in pairs({
			["already paused"] = { "true", controller(true) }, ["paused for a running record"] = { "false", controller(true) },
			["unknown state"] = { "false", controller(nil) }, ["refused toggle"] = { "true", controller(false, false) },
			["ineffective toggle"] = { "true", controller(false, true, true) },
			["raising controller"] = { "true", { is_paused = function() error("lost") end } },
		}) do
			local world = { disk = record(case[1], 1) }
			local restored, detail = load_handoff(world).restore(case[2])
			helpers.assert_eq(restored, false, label)
			helpers.assert_contains(detail, "transition was not acknowledged", label)
			helpers.assert_eq(world.disk, record(case[1], 1), label .. ": the next start can retry")
		end
	end)

	helpers.it("stops the startup when the record cannot be consumed", function()
		local world = { disk = record("true", 1), remove = function() return false end }
		local restored, detail = load_handoff(world).restore(controller(false))
		helpers.assert_eq(restored, false)
		helpers.assert_contains(detail, "could not be consumed")
	end)
end)

helpers.describe("restart pause: the cases the three systems share", function()
	local file = assert(io.open(helpers.driver_root() .. "/../common/tests/corpus/control/reload_pause_vectors.json", "r"))
	local cases = require("core.text.engine.json").decode(assert(file:read("*a"))).cases
	file:close()
	helpers.assert_true(#cases > 0, "the shared cases are listed")
	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			local world = {}
			for number, step in ipairs(case.steps) do
				local label = case.name .. ", step " .. number
				if step["end"] ~= "stop" then
					local handoff = load_handoff(world)
					local lease = assert(handoff.prepare(step.paused))
					if step["end"] == "refused_reload" then
						helpers.assert_eq(handoff.rollback(lease), true, label)
					end
				end
				if step["end"] ~= "refused_reload" then
					local successor = controller(false)
					helpers.assert_eq(load_handoff(world).restore(successor), true, label)
					helpers.assert_eq(successor.paused, step.next_paused, label)
				end
			end
		end)
	end
end)
