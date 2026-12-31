--- tests/unit/ai/engine/settings/choices/test_enable_admission_reentry_outcomes.lua

--- ==============================================================================
--- MODULE: AI Enable Probe, A Newer Request During An Older One
--- DESCRIPTION:
--- A source read or a settlement question can cancel the probe and start the
--- next one: the older request must leave the newer one owned. A transport that
--- answered no operation is never authorized, and each refusal is logged.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME, HTTP = "ai.engine.settings.enable_admission", "core.network.adapters.http_client"
local LOGGER = "core.logger.engine.shim"
local GOOD = { ok = true, status = 200, body = '{"version":"0.12.3"}' }

--- Runs body(world) with an owner over operations the case settles by hand.
local function with_owner(body)
	local saved = {}
	for _, name in ipairs({ NAME, HTTP, LOGGER }) do saved[name] = package.loaded[name] end
	local world = { gets = {}, ops = {}, commits = 0, warnings = {} }
	world.live = { backend = "ollama", model = "m:2b", origin = "http://127.0.0.1:11434", generation = 1,
		enabled = false, paused = false, blocked = false, source = { status = "absent" } }
	package.loaded[LOGGER] = setmetatable({ warn = function(tag, format, ...)
		world.warnings[#world.warnings + 1] = tag .. " " .. string.format(format, ...)
	end }, { __index = function() return function() end end })
	package.loaded[HTTP] = { get_owned = function(_, _, request, callback)
		world.gets[#world.gets + 1] = { request = request, callback = callback }
		if world.no_operation then return nil end
		if world.on_start then world.on_start() end
		local op = { started = true, done = true, cancels = 0 }
		function op.cancel() op.cancels = op.cancels + 1 end
		function op.is_settled()
			if world.on_settled then
				local hook = world.on_settled
				world.on_settled = nil
				hook()
			end
			return op.done
		end
		function op.on_settled() end
		world.ops[#world.ops + 1] = op
		return op
	end }
	local ok, err = pcall(function()
		package.loaded[NAME] = nil
		world.owner = require(NAME).new({
			snapshot = function()
				if world.on_snapshot then
					local hook = world.on_snapshot
					world.on_snapshot = nil
					hook()
				end
				local copy = {}
				for key, value in pairs(world.live) do copy[key] = value end
				return copy
			end,
			commit = function() world.commits = world.commits + 1; return true end,
			reject = function() return false end,
		})
		body(world)
	end)
	for _, name in ipairs({ NAME, HTTP, LOGGER }) do package.loaded[name] = saved[name] end
	assert(ok, err)
end

--- Cancels the probe in flight and starts the next one.
local function supersede(world)
	return function()
		assert(world.owner.cancel(), "the older probe retires")
		assert(world.owner.enable(), "the newer probe starts")
	end
end

helpers.describe("AI enable probe reentry", function()
	helpers.it("keeps the newer probe when a late source read supersedes the older one", function()
		with_owner(function(world)
			world.owner.enable()
			world.on_snapshot = supersede(world)
			world.gets[1].callback(GOOD)
			helpers.assert_eq(#world.gets, 2)
			helpers.assert_eq(world.owner.pending(), true)
			helpers.assert_eq(world.commits, 0)
		end)
	end)

	helpers.it("keeps the newer probe when a cancellation is superseded while it settles", function()
		with_owner(function(world)
			world.owner.enable()
			world.on_settled = supersede(world)
			helpers.assert_eq(world.owner.cancel(), false)
			helpers.assert_eq(world.owner.pending(), true)
		end)
	end)

	helpers.it("stops the probe canceled while its transport was starting", function()
		with_owner(function(world)
			world.on_start = function() helpers.assert_eq(world.owner.cancel(), false) end
			helpers.assert_eq(world.owner.enable(), false)
			helpers.assert_eq(world.ops[1].cancels, 1)
			helpers.assert_eq(world.owner.pending(), false, "the next switch-on is not refused")
		end)
	end)

	helpers.it("never authorizes a transport that answered no operation", function()
		with_owner(function(world)
			world.no_operation = true
			helpers.assert_eq(world.owner.enable(), false)
			helpers.assert_eq(world.gets[1].request.authorized(), false)
			helpers.assert_eq(world.owner.pending(), true)
		end)
	end)

	helpers.it("refuses a configuration that is no table, and says so", function()
		with_owner(function(world)
			world.on_snapshot = function() error("unreadable") end
			helpers.assert_eq(world.owner.enable(), false)
			helpers.assert_eq(world.owner.pending(), false)
			helpers.assert_eq(world.warnings,
				{ "ai.engine.settings.enable_admission Local AI enable admission refused an unreadable configuration." })
		end)
	end)

	helpers.it("says why an answer was refused", function()
		with_owner(function(world)
			world.owner.enable()
			world.gets[1].callback({ ok = false, status = 0 })
			helpers.assert_eq(#world.warnings, 1)
			helpers.assert_contains(world.warnings[1],
				"ai.engine.settings.enable_admission Local AI enable admission refused: ")
		end)
	end)

	helpers.it("names what a constructor without its owners needs", function()
		with_owner(function()
			local ok, message = pcall(require(NAME).new, {})
			helpers.assert_eq(ok, false)
			helpers.assert_contains(message, "Local AI enable admission requires exact snapshot, commit and rejection owners")
		end)
	end)
end)
