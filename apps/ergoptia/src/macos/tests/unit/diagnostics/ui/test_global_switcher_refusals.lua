--- tests/unit/diagnostics/ui/test_global_switcher_refusals.lua

--- ==============================================================================
--- MODULE: Global Switcher Probe Refusal Reasons
--- DESCRIPTION:
--- The isolated switcher probe posts a real chord on a Mac. Every changed pin,
--- hardware receipt, event identity or application must stop it with its own
--- reason, before the next key is posted, and never read as "observed".
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.global_switcher_world")

--- Requires a run to stop with one reason after exactly `posts` posted keys.
local function stops(reason, posts, faults)
	local world, report = World.run(faults)
	helpers.assert_not_nil(report, "nothing was published for " .. reason)
	helpers.assert_eq(report.status, "refused", reason)
	helpers.assert_eq(report.reason, reason)
	helpers.assert_eq(#world.posts, posts, reason)
	return world, report
end

--- Applies a change once the given number of keys has been posted.
local function after(posts, name, change)
	return { [name] = function(world, ...)
		if #world.posts >= posts then return change(world, ...) end
	end }
end

helpers.describe("global switcher probe healthy chord", function()
	helpers.it("posts Command, Tab down and up, then releases, and reports what it saw", function()
		local world, report = World.run()
		helpers.assert_eq(report.status, "observed")
		helpers.assert_nil(report.reason)
		helpers.assert_eq(world.posts, {
			{ key = 55, down = true, tag = 0x47534F01, command = true },
			{ key = 48, down = true, tag = 0x47534F02, command = true },
			{ key = 48, down = false, tag = 0x47534F03, command = true },
			{ key = 55, down = false, tag = 0x47534F04, command = false },
		})
		helpers.assert_eq(report.observations, {
			{ tag = 0x47534F01, key = 55, type = "flagsChanged", cmd = true },
			{ tag = 0x47534F02, key = 48, type = "keyDown", cmd = true },
			{ tag = 0x47534F03, key = 48, type = "keyUp", cmd = true },
			{ tag = 0x47534F04, key = 55, type = "flagsChanged", cmd = false },
		})
		for _, consumed in ipairs(world.consumed) do helpers.assert_eq(consumed, false) end
		helpers.assert_eq(report.coverage, "isolated_fixture_only")
		helpers.assert_eq(report.hs_pid, 303)
		helpers.assert_eq(report.before_pid, 101)
		helpers.assert_eq(report.after_pid, 202)
		helpers.assert_eq(report.cleanup_debt, false)
		helpers.assert_eq(report.tap_retired, true)
		helpers.assert_eq(report.timer_retired, true)
		helpers.assert_eq(report.tasks_retired, true)
		helpers.assert_eq(report.session_retired, true)
		helpers.assert_eq(report.source_current, true)
		helpers.assert_eq(report.ax_trusted, true)
		helpers.assert_eq(report.hardware_truncated, false)
		helpers.assert_eq(report.event_identity_truncated, false)
		helpers.assert_eq(report.hardware_sample_count, #report.hardware)
		helpers.assert_eq(world.activations, { { pid = 202, all = true }, { pid = 101, all = true } })
		helpers.assert_eq(world.tapped, { World.TYPES.flagsChanged, World.TYPES.keyDown, World.TYPES.keyUp })
		helpers.assert_eq(world.timer.interval, 0.02)
		helpers.assert_eq(world.owner.generation, 2)
		helpers.assert_eq(world.constructed[1], { executable = "/pin/hardware", argument = "1" })
	end)

	helpers.it("runs nothing once retired", function()
		local world = World.run()
		local constructed, publications = #world.constructed, world.publications
		world.timer.callback()
		helpers.assert_eq(#world.constructed, constructed)
		helpers.assert_eq(world.publications, publications)
	end)

	helpers.it("accepts 32 pins and a pinned file of exactly 2 MiB", function()
		local _, report = World.run({ config = function(_, config)
			for index = 3, 32 do config.pins[index] = config.pins[1] end
		end })
		helpers.assert_eq(report.status, "observed")
		_, report = World.run({ content = function(_, path)
			if path == "/pin/source" then return string.rep("x", 2 * 1024 * 1024) end
		end })
		helpers.assert_eq(report.status, "observed")
	end)

	helpers.it("retires a session held by the probe's own keys only after a clear sample", function()
		local world = World.run({ no_effect = function() return true end })
		helpers.assert_eq(world.owner.session_debt, false)
		helpers.assert_eq(world.report.status, "refused")
		helpers.assert_eq(world.report.reason, "observation_deadline")
	end)
end)

local PIN_FAULTS = {
	["pins that are no list"] = function(c) c.pins = "pins" end,
	["no pin at all"] = function(c) c.pins = {} end,
	["33 pins"] = function(c) for index = 3, 33 do c.pins[index] = c.pins[1] end end,
	["a pin that is no table"] = function(c) c.pins[1] = "pin" end,
	["a pin whose path is no text"] = function(c) c.pins[1].path = 7 end,
	["a pin whose device is no number"] = function(c) c.pins[1].dev = "7" end,
	["a pin whose file number is no number"] = function(c) c.pins[1].ino = "2" end,
	["a pin whose digest is no text"] = function(c) c.pins[1].sha256 = 7 end,
	["a short pin digest"] = function(c) c.pins[1].sha256 = "a" end,
	["a hardware path pinned twice"] = function(c) c.pins[1] = c.pins[2] end,
	["a hardware path not pinned"] = function(c) c.hardware = "/pin/other" end,
}

local function on_path(wanted, value) return function(_, path) if path == wanted then return value end end end

--- Answers one numbered look at a path differently.
local function look(number, wanted, value)
	local seen = 0
	return { attributes = function(_, path)
		if path ~= wanted then return nil end
		seen = seen + 1
		if seen == number then return value end
	end }
end

local FILE_FAULTS = {
	["a missing pinned file"] = { attributes = on_path("/pin/hardware", false) },
	["a pinned folder"] = { attributes = on_path("/pin/hardware", { mode = "directory", dev = 7, ino = 3 }) },
	["a pinned file on another device"] = { attributes = on_path("/pin/hardware", { mode = "file", dev = 8, ino = 3 }) },
	["another pinned file"] = { attributes = on_path("/pin/hardware", { mode = "file", dev = 7, ino = 9 }) },
	["an unreadable pinned file"] = { open = on_path("/pin/hardware", true) },
	["a pinned file that cannot close"] = { close = on_path("/pin/hardware", true) },
	["a pinned file of more than 2 MiB"] = { content = on_path("/pin/hardware", string.rep("x", 2 * 1024 * 1024 + 1)) },
	["a pinned file removed while read"] = look(2, "/pin/hardware", false),
	["a pinned file moved to another device while read"] = look(2, "/pin/hardware", { dev = 8, ino = 3 }),
	["a pinned file replaced while read"] = look(2, "/pin/hardware", { dev = 7, ino = 9 }),
	["another digest"] = { digest = function() return string.rep("b", 64) end },
	["a digest that is no text"] = { digest = function() return 7 end },
	["a short digest"] = { digest = function() return "aa" end },
	["a digest that is not hexadecimal"] = { digest = function() return string.rep("z", 64) end,
		config = function(_, c) c.pins[1].sha256, c.pins[2].sha256 = string.rep("z", 64), string.rep("z", 64) end },
}

helpers.describe("global switcher probe source pins", function()
	for label, change in pairs(PIN_FAULTS) do
		helpers.it("samples nothing with " .. label, function()
			local reason = label:find("hardware path", 1, true) and "hardware_source_revoked" or "source_revoked"
			local world = stops(reason, 0, { config = function(_, c) change(c) end })
			helpers.assert_eq(#world.constructed, 0)
		end)
	end

	for label, faults in pairs(FILE_FAULTS) do
		helpers.it("samples nothing with " .. label, function()
			local world = World.run(faults)
			helpers.assert_eq(#world.constructed, 0, label)
			helpers.assert_eq(#world.posts, 0)
			helpers.assert_true(world.report.status ~= "observed")
		end)
	end

	local CONFIG_FAULTS = {
		["a missing configuration"] = { attributes = on_path(World.CONFIG, false) },
		["a configuration on another device"] = { attributes = on_path(World.CONFIG, { mode = "file", dev = 8, ino = 1 }) },
		["another configuration file"] = { attributes = on_path(World.CONFIG, { mode = "file", dev = 7, ino = 9 }) },
		["a configuration that became a folder"] = { attributes = on_path(World.CONFIG,
			{ mode = "directory", dev = 7, ino = 1 }) },
		["an unreadable configuration"] = { open = on_path(World.CONFIG, true) },
		["a configuration that cannot close"] = { close = on_path(World.CONFIG, true) },
		["a changed configuration"] = { content = on_path(World.CONFIG, "changed") },
		["a cancellation file"] = { attributes = on_path(World.DIRECTORY .. "/cancel", {}) },
	}
	for label, change in pairs(CONFIG_FAULTS) do
		helpers.it("posts no key after " .. label, function()
			local world, report = stops("source_revoked", 0, after(0, next(change), function(w, ...)
				if w.timer then return change[next(change)](w, ...) end
			end))
			helpers.assert_eq(report.source_current, false, label)
		end)
	end

	for label, value in pairs({ ["a folder"] = { mode = "directory", dev = 7, ino = 1 },
		["no device"] = { mode = "file", ino = 1 }, ["no file number"] = { mode = "file", dev = 7 } }) do
		helpers.it("refuses to load a configuration with " .. label, function()
			helpers.assert_eq(pcall(World.start, { attributes = on_path(World.CONFIG, value) }), false)
		end)
	end

	helpers.it("refuses to load a configuration replaced while it is read", function()
		for _, value in ipairs({ { mode = "file", dev = 8, ino = 1 }, { mode = "file", dev = 7, ino = 9 } }) do
			helpers.assert_eq(pcall(World.start, look(2, World.CONFIG, value)), false)
		end
	end)
end)

--- Alters the frame the helper returned.
local function receipt(change) return { frame = function(_, value) change(value) end } end

local RECEIPT_FAULTS = {
	["hardware_receipt_refused"] = {
		{ completion = function(_, out) out.code = 1 end }, { completion = function(_, out) out.stderr = "warn" end },
		{ completion = function(_, out) out.stdout = 7 end },
		{ completion = function(_, out) out.stdout = out.stdout .. string.rep(" ", 513) end },
		{ decode = function() return "frame" end }, { decode = function() error("bad json") end },
		receipt(function(v) v.version = 2 end), receipt(function(v) v.request = v.request + 1 end),
		receipt(function(v) v.source = "combined_session" end), receipt(function(v) v.held = "none" end),
		receipt(function(v) v.flags = "0" end), receipt(function(v) v.listen_access = 1 end),
		receipt(function(v) v.post_access = 1 end),
	},
	["session_receipt_refused"] = {
		receipt(function(v) v.session = "session" end), receipt(function(v) v.session.version = 2 end),
		receipt(function(v) v.session.request = v.request + 1 end),
		receipt(function(v) v.session.source = "hid_system" end), receipt(function(v) v.session.held = "none" end),
		receipt(function(v) v.session.flags = 1.5 end), receipt(function(v) v.session.flags = -1 end),
		receipt(function(v) v.session.extra = true end), receipt(function(v) v.session.held = { key = 55 } end),
		receipt(function(v) v.session.held = { [2] = 55 } end), receipt(function(v) v.session.held = { [0] = 55 } end),
		receipt(function(v) v.session.held = { 55.5 } end),
		receipt(function(v) v.session.held = { [1] = 55, [3] = 48 } end),
	},
	["session_precondition_held"] = {
		receipt(function(v) v.session.held = { 56 } end), receipt(function(v) v.session.flags = 0x20000 end),
		receipt(function(v) v.session.flags = 0x800000 end),
	},
	["physical_modifier_or_tab_held"] = {
		receipt(function(v) v.held = { 55 } end), receipt(function(v) v.flags = 0x20000 end),
		receipt(function(v) v.flags = 0x800000 end),
	},
}

helpers.describe("global switcher probe hardware receipts", function()
	for reason, cases in pairs(RECEIPT_FAULTS) do
		for index, faults in ipairs(cases) do
			helpers.it(reason .. " " .. index, function()
				local world = stops(reason, 0, faults)
				helpers.assert_eq(#world.report.observations, 0)
			end)
		end
	end

	helpers.it("accepts a receipt of exactly 512 bytes and flags outside the modifiers", function()
		local _, report = World.run({
			completion = function(_, out) out.stdout = out.stdout .. string.rep(" ", 512 - #out.stdout) end,
			frame = function(_, value) value.flags = 0x100 end,
		})
		helpers.assert_eq(report.status, "observed")
	end)

	helpers.it("refuses a session that stays held after the chord", function()
		local world, report = World.run(after(4, "frame", function(_, value) value.session.held = { 55 } end))
		helpers.assert_eq(report.reason, "session_release_unobserved")
		helpers.assert_eq(report.status, "pending")
		helpers.assert_eq(report.cleanup_debt, true)
		helpers.assert_eq(#world.posts, 4)
	end)

	helpers.it("keeps only the first 64 frames and says it dropped the rest", function()
		-- A key held after the first post keeps the probe sampling before its release.
		local world = World.run(after(1, "frame", function(_, value) value.held = { 54 } end), 200)
		helpers.assert_eq(#world.report.hardware, 64)
		helpers.assert_eq(world.report.hardware_truncated, true)
		helpers.assert_true(world.report.hardware_sample_count > 64)
	end)

	helpers.it("numbers its requests from 1 to 9999 and starts again", function()
		local world = World.tick(World.start(after(1, "frame", function(_, value) value.held = { 54 } end)), 8)
		world.owner.request = 9998
		World.tick(world, 6)
		local seen = {}
		for _, call in ipairs(world.constructed) do seen[#seen + 1] = call.argument end
		helpers.assert_true(table.concat(seen, ","):find("9999,1,", 1, true) ~= nil, table.concat(seen, ","))
	end)
end)
