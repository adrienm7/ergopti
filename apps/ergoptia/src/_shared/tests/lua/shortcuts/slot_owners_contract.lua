--- _shared/tests/lua/shortcuts/slot_owners_contract.lua

--- ==============================================================================
--- MODULE: Slot Owner Messages Contract
--- DESCRIPTION:
--- The small owners around the shortcut slots: the ★ key's evidence checks, the
--- keyboard assignment rows, the tap-key list's publication, the timed pause
--- and the personal parts, each with the message a refusal leaves in the log.
--- Registered by both Lua drivers.
--- ==============================================================================

local M = {}

-- Lua 5.4 moved unpack into the table library; LuaJIT keeps the global.
local unpack_ = table.unpack or unpack

--- The message raised by fn, or a failure when it does not raise.
local function raised(helpers, fn)
	local ok, message = pcall(fn)
	helpers.assert_true(not ok, "the call raises")
	return tostring(message)
end

local function star_options()
	return {
		platform = "linux",
		default_action = "copy",
		is_action = function(id) return id == "copy" end,
		source = { generation = 1, status = "ready", candidates = {
			{ code = "KeyC", native_code = 8, identity = "k", text = "★", direct = true, dead = false },
		} },
		known_codes = { KeyC = true },
		explicit_claims = {},
		configuration_generation = 1,
		admission = { master = true, paused = false, inhibited = false },
	}
end

local function register_star(helpers)
	local Policy = require("shortcuts.engine.star_slot_core")

	helpers.describe("★ slot evidence checks (shared contract)", function()
		local cases = {
			{ "requires an owner generation", function(o) o.source.generation = -1 end },
			{ "requires an owner generation", function(o) o.source.generation = 1.5 end },
			{ "physical catalogue is missing", function(o) o.known_codes = nil end },
			{ "invalid source status", function(o) o.source.status = "busy" end },
			{ "lacks its candidates", function(o) o.source.candidates = nil end },
			{ "must be a dense array", function(o) o.source.candidates = { a = true } end },
			{ "contain a hole", function(o) o.source.candidates = { o.source.candidates[1], nil, o.source.candidates[1] } end },
			{ "outside the physical catalogue", function(o) o.source.candidates[1].code = "KeyZ" end },
			{ "lacks its native code", function(o) o.source.candidates[1].native_code = nil end },
			{ "lacks its physical identity", function(o) o.source.candidates[1].identity = "" end },
			{ "lacks direct-tap evidence", function(o) o.source.candidates[1].direct = nil end },
			{ "requires the ordinary action catalogue", function(o) o.is_action = nil end },
			{ "manifest default is not a runnable action", function(o) o.default_action = "paste" end },
			{ "configured action is not owned", function(o) o.stored_action = "paste" end },
			{ "configuration lacks its generation", function(o) o.configuration_generation = nil end },
			{ "explicit claim provenance is missing", function(o) o.explicit_claims = nil end },
			{ "admission requires live category", function(o) o.admission.paused = nil end },
		}
		for index, case in ipairs(cases) do
			helpers.it("(slot-owners) ★ evidence " .. index .. ": " .. case[1], function()
				local options = star_options()
				case[2](options)
				helpers.assert_contains(raised(helpers, function() Policy.resolve(options) end), case[1])
			end)
		end

		helpers.it("(slot-owners) an unavailable or ambiguous ★ source stays inactive", function()
			local options = star_options()
			options.source.status = "unavailable"
			helpers.assert_eq(Policy.resolve(options).reason, "source_unavailable")
			options = star_options()
			local second = { code = "KeyC", native_code = 9, identity = "other", text = "★", direct = true, dead = false }
			options.source.candidates[2] = second
			helpers.assert_eq(Policy.resolve(options).reason, "source_ambiguous")
			second.dead, options.source.candidates[1].text = true, "a"
			helpers.assert_eq(Policy.resolve(options).reason, "source_dead")
		end)

		helpers.it("(slot-owners) names the stored path and binding of the ★ slot", function()
			local decision = Policy.resolve(star_options())
			helpers.assert_eq(decision.path, "shortcuts.keyboard.meta_star")
			helpers.assert_eq(decision.binding_id, "keyboard__meta_star")
		end)

		helpers.it("(slot-owners) an unknown platform has no ★ slot", function()
			helpers.assert_contains(raised(helpers, function() Policy.slot("beos") end), "star slot: unknown platform")
		end)
	end)
end

local function register_assignment(helpers)
	local Assignment = require("shortcuts.engine.assignment")
	local function yes() return true end
	local function no() return false end

	helpers.describe("keyboard assignment rows (shared contract)", function()
		helpers.it("(slot-owners) marks a user assignment as an intentional row", function()
			local row = Assignment.operation("meta_j", "none", yes, yes)
			helpers.assert_eq(row,
				{ section = "shortcuts.keyboard", key = "meta_j", value = "none", intent = "keyboard_assignment" })
			helpers.assert_eq(Assignment.is_intentional(row), true)
			helpers.assert_eq(Assignment.is_intentional({ section = "shortcuts.keyboard", key = "meta_j" }), false)
		end)

		helpers.it("(slot-owners) says which half of an assignment is refused", function()
			helpers.assert_contains(raised(helpers, function() Assignment.operation("", "none", yes, yes) end),
				"requires its actual slot and action owners")
			helpers.assert_contains(raised(helpers, function() Assignment.operation("a", "none", no, yes) end),
				"slot is not owned")
			helpers.assert_contains(raised(helpers, function() Assignment.operation("a", "none", yes, no) end),
				"action is not assignable")
			helpers.assert_contains(raised(helpers, function()
				Assignment.is_intentional({ intent = "keyboard_assignment", section = "other", key = "a", value = "none" })
			end), "exact nondelete ordinary action row")
		end)

		helpers.it("(slot-owners) reads the manifest's keyboard defaults only", function()
			helpers.assert_eq(Assignment.manifest_defaults({
				{ section = "shortcuts.keyboard", id = "meta_j", default = "copy" },
				{ section = "shortcuts.keys", id = "meta_k", default = "copy" },
				{ section = "shortcuts.keyboard", default = "copy" },
				{ section = "shortcuts.keyboard", id = "meta_l" },
			}), { meta_j = "copy" })
		end)

		helpers.it("(slot-owners) refuses each incomplete assignment argument", function()
			local operations = {
				{ 12, "none", yes, yes }, { "", "none", yes, yes }, { "a", 12, yes, yes },
				{ "a", "none", true, yes }, { "a", "none", yes, true },
			}
			for index, arguments in ipairs(operations) do
				helpers.assert_contains(raised(helpers, function() Assignment.operation(unpack_(arguments)) end),
					"requires its actual slot and action owners", "case " .. index)
			end
			for _, change in ipairs({ { key = "" }, { key = 4 }, { value = false }, { delete = true } }) do
				local row = Assignment.operation("a", "none", yes, yes)
				for field, value in pairs(change) do row[field] = value end
				helpers.assert_contains(raised(helpers, function() Assignment.is_intentional(row) end),
					"exact nondelete ordinary action row")
			end
		end)

	end)
end

local function register_assignment_walk(helpers)
	local Assignment = require("shortcuts.engine.assignment")

	helpers.describe("keyboard assignment reading (shared contract)", function()
		helpers.it("(slot-owners) walks owned slots and refuses a bad physical slot in a candidate", function()
			local seen = {}
			local logger = { warn = function() end }
			local function walk(keyboard, candidate)
				Assignment.walk({ shortcuts = { keyboard = keyboard } },
					function(slot, action) seen[#seen + 1] = slot .. "=" .. action end,
					function(slot) return slot == "meta_j" end, candidate, logger)
			end
			walk({ meta_j = "copy" }, true)
			helpers.assert_eq(seen, { "meta_j=copy" })
			helpers.assert_contains(raised(helpers, function() walk({ physical_bad = "copy" }, true) end),
				"physical keyboard candidate contains an invalid slot")
		end)

		helpers.it("(slot-owners) names each entry the walk ignores, with why", function()
			local Outdated = require("settings.engine.migration.outdated")
			Outdated.reset_for_tests()
			local details = {}
			local logger = { warn = function(_, _, path, detail) details[path] = detail end }
			local function nothing() error("nothing to consume") end
			local paths = Outdated.collect_reports(function()
				Assignment.walk({ shortcuts = { keyboard = { physical_bad = "copy", stale = "copy" } } },
					nothing, function() return false end, false, logger)
			end)
			helpers.assert_eq(paths, { ["shortcuts.keyboard.physical_bad"] = true, ["shortcuts.keyboard.stale"] = true })
			helpers.assert_eq(details["shortcuts.keyboard.physical_bad"], "invalid physical shortcut identity")
			helpers.assert_eq(details["shortcuts.keyboard.stale"], Outdated.UNKNOWN_SLOT)
			for _, case in ipairs({
				{ { shortcuts = "text" }, { shortcuts = true } },
				{ { shortcuts = { keyboard = "text" } }, { ["shortcuts.keyboard"] = true } },
				{ {}, {} },
				{ { shortcuts = {} }, {} },
			}) do
				helpers.assert_eq(Outdated.collect_reports(function()
					Assignment.walk(case[1], nothing, nothing, false, logger)
				end), case[2])
			end
			Outdated.reset_for_tests()
		end)

		helpers.it("(slot-owners) lists the physical assignments sorted, with their labels", function()
			local explicit, expected = { meta_j = "paste" }, {}
			for _, key in ipairs({ "KeyA", "KeyE", "KeyK", "KeyM", "KeyP", "KeyT", "KeyW", "KeyZ" }) do
				local id = "physical_none_" .. key
				explicit[id] = "copy"
				expected[#expected + 1] = { id = id, label = "label " .. id, action = "copy" }
			end
			helpers.assert_eq(Assignment.physical_rows(explicit, function(slot) return "label " .. slot end), expected)
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	register_star(helpers)
	register_assignment(helpers)
	register_assignment_walk(helpers)
end

return M
