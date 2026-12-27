--- tests/unit/keyboard/engine/install_reports/test_component_update_offer.lua

--- ==============================================================================
--- MODULE: Keyboard Component Update Offer Answers
--- DESCRIPTION:
--- Pins which leftover keyboard/engine/runtime/component_update.lua names, when
--- it asks the user, what « Later » writes, and the log line of each answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")
local Reason = require("keyboard.adapters.runtime.owner").REASON
local DRIVER_ABSENT = require("keyboard.adapters.runtime.vhid").REASON_ABSENT

local MODULES = { "core.logger.engine.logger", "keyboard.engine.runtime.component_update" }
local TAG = "remap.component_update"

--- Runs a scenario with a fresh offer over fakes.
--- @param world table { former, version, postponed, refuses_write, refuses_show }.
--- @param run function fn(observe, world, lines, Update).
local function with_offer(world, run)
	helpers.with_fresh_modules(MODULES, function()
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		local Update = require("keyboard.engine.runtime.component_update")
		world.shown = {}
		run(Update.new({
			former_present = function() return world.former == true end,
			version = function() return world.version end,
			postponed = {
				get = function() return world.postponed end,
				set = function(version)
					if world.refuses_write then return false end
					world.postponed = version
					return true
				end,
			},
			show = function(leftover, on_postponed)
				if world.refuses_show then return false end
				world.shown[#world.shown + 1] = leftover
				world.later = on_postponed
				return true
			end,
		}), world, lines, Update)
	end)
end

helpers.describe("keyboard component update offer: leftovers", function()
	helpers.it("names a leftover only where an earlier component is", function()
		with_offer({}, function(_, _, _, Update)
			for _, case in ipairs({
				{ Reason.IDENTITY_REFUSED, false, "outdated" },
				{ Reason.IDENTITY_REFUSED, true, "outdated" },
				{ Reason.NOT_INSTALLED, true, "former" },
				{ Reason.NOT_INSTALLED, false, nil },
				{ DRIVER_ABSENT, true, "former" },
				{ DRIVER_ABSENT, false, nil },
				{ "something_else", true, nil },
				{ nil, true, nil },
			}) do
				helpers.assert_eq(Update.leftover(case[1], case[2]), case[3], tostring(case[1]) .. " " .. tostring(case[2]))
			end
		end)
	end)
end)

helpers.describe("keyboard component update offer: the question", function()
	helpers.it("asks once per start and names the version and the leftover in the log", function()
		with_offer({ former = true, version = "2.0" }, function(observe, world, lines)
			helpers.assert_true(observe(Reason.NOT_INSTALLED))
			helpers.assert_true(observe(Reason.IDENTITY_REFUSED), "the open question covers this block too")
			helpers.assert_eq(world.shown, { "former" })
			helpers.assert_eq(lines, { "info|" .. TAG
				.. "|Offering the keyboard component update to 2.0 (former component found)." })
		end)
	end)

	helpers.it("asks nothing without a leftover or without a pinned version", function()
		with_offer({ former = false, version = "2.0" }, function(observe, world, lines)
			helpers.assert_eq(observe(Reason.NOT_INSTALLED), false)
			helpers.assert_eq(world.shown, {})
			helpers.assert_eq(lines, {})
		end)
		with_offer({ former = true }, function(observe, world, lines)
			helpers.assert_eq(observe(Reason.NOT_INSTALLED), false)
			helpers.assert_eq(world.shown, {})
			helpers.assert_eq(lines, {})
		end)
	end)

	helpers.it("remembers « Later » for this version only", function()
		with_offer({ version = "2.0", postponed = "1.9" }, function(observe, world, lines)
			helpers.assert_true(observe(Reason.IDENTITY_REFUSED))
			helpers.assert_eq(world.postponed, "1.9", "nothing is remembered before the click")
			world.later()
			helpers.assert_eq(world.postponed, "2.0")
			helpers.assert_eq(#lines, 1, "a remembered answer is not an error")
		end)
		with_offer({ version = "2.0", postponed = "2.0" }, function(observe, world, lines)
			helpers.assert_true(observe(Reason.IDENTITY_REFUSED))
			helpers.assert_eq(world.shown, {})
			helpers.assert_eq(lines, { "info|" .. TAG
				.. "|The keyboard component update to 2.0 was postponed; the Tap-Holds menu still offers it." })
		end)
	end)

	helpers.it("says when « Later » cannot be remembered", function()
		with_offer({ version = "2.0", refuses_write = true }, function(observe, world, lines)
			observe(Reason.IDENTITY_REFUSED)
			world.later()
			helpers.assert_eq(lines[2], "error|" .. TAG
				.. "|The postponed update to 2.0 could not be remembered; the next start asks again.")
		end)
	end)

	helpers.it("says when the question cannot be shown, and asks at the next block", function()
		with_offer({ version = "2.0", refuses_show = true }, function(observe, world, lines)
			helpers.assert_eq(observe(Reason.IDENTITY_REFUSED), false)
			helpers.assert_eq(lines, { "error|" .. TAG .. "|The keyboard component update message could not be shown." })
			world.refuses_show = false
			helpers.assert_true(observe(Reason.IDENTITY_REFUSED))
			helpers.assert_eq(world.shown, { "outdated" })
		end)
	end)
end)

helpers.describe("keyboard component update offer: ports", function()
	helpers.it("refuses to start with any port missing", function()
		with_offer({}, function(_, _, _, Update)
			local function noop() end
			local function ports()
				return { former_present = noop, version = noop, show = noop, postponed = { get = noop, set = noop } }
			end
			local broken = { ["no port"] = "x" }
			for _, name in ipairs({ "former_present", "version", "show", "postponed" }) do
				broken[name] = ports()
				broken[name][name] = "x"
			end
			for _, name in ipairs({ "get", "set" }) do
				broken["postponed." .. name] = ports()
				broken["postponed." .. name].postponed[name] = "x"
			end
			helpers.assert_eq(type(Update.new(ports())), "function")
			for label, candidate in pairs(broken) do
				local message = Log.raised(function() Update.new(candidate) end)
				helpers.assert_true(message:find("Missing keyboard component update port$") ~= nil, label .. ": " .. message)
			end
		end)
	end)
end)
