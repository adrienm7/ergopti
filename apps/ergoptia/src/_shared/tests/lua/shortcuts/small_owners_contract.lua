--- _shared/tests/lua/shortcuts/small_owners_contract.lua

--- ==============================================================================
--- MODULE: Small Shortcut Owners Contract
--- DESCRIPTION:
--- The tap-key list's publication, the refusals of the timed pause and of the
--- personal parts, and the counts the Shortcuts submenus show. Registered by
--- both Lua drivers.
--- ==============================================================================

local M = {}

local TAP_MODULE = "shortcuts.engine.tap_keys"

--- The message raised by fn, or a failure when it does not raise.
local function raised(helpers, fn)
	local ok, message = pcall(fn)
	helpers.assert_true(not ok, "the call raises")
	return tostring(message)
end

--- Requires the error of a one-line function to point at that line: the caller's.
local function raised_at_caller(helpers, call, expected)
	local message = raised(helpers, call)
	helpers.assert_contains(message, expected)
	local info = debug.getinfo(call, "S")
	helpers.assert_contains(message, info.short_src:match("[^/]*$") .. ":" .. info.linedefined .. ":")
end

--- Runs fn with package.loaded[name] replaced, then restores it.
local function with_module(name, value, fn)
	local saved = package.loaded[name]
	package.loaded[name] = value
	local ok, failure = pcall(fn)
	package.loaded[name] = saved
	if not ok then error(failure, 0) end
end

local function register_catalogue(helpers)
	local Catalogue = require("shortcuts.engine.catalogue")

	local function ports(owner, entries)
		return {
			keys_rel_path = "tap_keys.json",
			resolve_path = function(rel) return "/shared/" .. rel end,
			read = function() return "" end,
			decode = function() return { keys = entries } end,
			valid_entry = function() return true end,
			invalid_entry_message = "is invalid",
			owner = owner,
		}
	end

	helpers.describe("tap-key list publication (shared contract)", function()
		helpers.it("(small-owners) publishes its ids while the list is the one it read", function()
			local Publication = require("settings.engine.publication.binding_publication")
			local owner = {}
			with_module(TAP_MODULE, owner, function()
				local list = Catalogue.new_tap_keys(ports(owner, { { id = "a" }, { id = "b" } }))
				owner.published_binding_catalogue = list.published_binding_catalogue
				Publication.register("tap", TAP_MODULE, owner, list.published_binding_catalogue)
				helpers.assert_nil(list.published_binding_catalogue(), "nothing before the list is read")
				local keys = list.keys()
				helpers.assert_eq(list.published_binding_catalogue(), { prefix = "tap_key__", slots = { a = true, b = true } })
				keys[2].id = "c"
				helpers.assert_nil(list.published_binding_catalogue(), "a renamed key withdraws it")
				keys[2].id = "b"
				keys[3] = { id = "d" }
				helpers.assert_nil(list.published_binding_catalogue(), "an added key withdraws it")
				keys[3], keys[2] = nil, nil
				helpers.assert_nil(list.published_binding_catalogue(), "a removed key withdraws it")
				list.reset()
				helpers.assert_nil(list.published_binding_catalogue())
			end)
		end)

		helpers.it("(small-owners) names the list file it refuses", function()
			local broken = ports({}, {})
			helpers.assert_contains(raised(helpers, Catalogue.new_tap_keys(broken).keys),
				"tap_keys: /shared/tap_keys.json is malformed")
			broken = ports({}, { { id = "a" } })
			broken.valid_entry = function() return false end
			helpers.assert_contains(raised(helpers, Catalogue.new_tap_keys(broken).keys),
				"tap_keys: an entry of /shared/tap_keys.json is invalid")
		end)

		helpers.it("(small-owners) names the missing port or field of a list owner", function()
			for _, name in ipairs({ "resolve_path", "read", "decode", "valid_entry" }) do
				local broken = ports({}, {})
				broken[name] = nil
				helpers.assert_contains(raised(helpers, function() Catalogue.new_tap_keys(broken) end), "port " .. name)
			end
			for _, name in ipairs({ "keys_rel_path", "invalid_entry_message", "owner" }) do
				local broken = ports({}, {})
				broken[name] = nil
				helpers.assert_contains(raised(helpers, function() Catalogue.new_tap_keys(broken) end),
					"needs its path, entry message and owner")
			end
			helpers.assert_contains(raised(helpers, function() Catalogue.new_tap_keys(nil) end), "needs its ports")
		end)

		helpers.it("(small-owners) hands out the action catalogue that can judge ids", function()
			local manager = { is_assignable = function() return true end }
			local logged = 0
			local logger = { error = function() logged = logged + 1 end }
			with_module("gestures.engine.manager", manager, function()
				helpers.assert_true(rawequal(Catalogue.action_catalogue(logger, "t"), manager))
			end)
			helpers.assert_eq(logged, 0)
			with_module("gestures.engine.manager", true, function()
				helpers.assert_nil(Catalogue.action_catalogue(logger, "t"))
			end)
			helpers.assert_eq(logged, 1)
		end)
	end)
end

local function register_pause(helpers)
	local TimedPause = require("shortcuts.engine.timed_pause")

	helpers.describe("timed pause refusals (shared contract)", function()
		helpers.it("(small-owners) tells the caller what an incomplete driver lacks", function()
			local without = function() TimedPause.new(nil) end
			raised_at_caller(helpers, without, "The timed pause needs its ports.")
			local function noop() end
			local ports = { is_paused = noop, pause = noop, resume = noop, schedule = noop, cancel = noop }
			local partial = function() TimedPause.new(ports) end
			raised_at_caller(helpers, partial, "The timed pause needs its on_resumed port.")
		end)

		helpers.it("(small-owners) nothing is pending once stopped or once the timer fired", function()
			local paused, timers, resumed = false, {}, 0
			local pause = TimedPause.new({
				is_paused = function() return paused end,
				pause = function() end,
				resume = function() resumed = resumed + 1 end,
				schedule = function(_, fn) timers[#timers + 1] = fn; return fn end,
				cancel = function() end,
				on_resumed = function() end,
			})
			pause.start(1)
			pause.stop()
			helpers.assert_eq(pause.pending(), false)
			timers[1]()
			pause.start(1)
			timers[2]()
			helpers.assert_eq(pause.pending(), false, "a pause that never settled leaves no timer")
			paused = true
			pause.start(1)
			timers[3]()
			helpers.assert_eq(resumed, 1)
			helpers.assert_eq(pause.pending(), false, "a driver that reports no resume leaves no timer")
		end)

		helpers.it("(small-owners) admits the whole minutes of its bounds only", function()
			helpers.assert_eq(TimedPause.admits(1), true)
			helpers.assert_eq(TimedPause.admits(TimedPause.MAX_MINUTES), true)
			for _, minutes in ipairs({ 0, 1.5, TimedPause.MAX_MINUTES + 1, "1" }) do
				helpers.assert_eq(TimedPause.admits(minutes), false)
			end
		end)

		helpers.it("(small-owners) a replaced timer that still fires ends nothing", function()
			local paused, timers, resumed = false, {}, 0
			local pause = TimedPause.new({
				is_paused = function() return paused end,
				pause = function() paused = true end,
				resume = function() paused, resumed = false, resumed + 1 end,
				schedule = function(_, fn) timers[#timers + 1] = fn; return fn end,
				cancel = function() end,
				on_resumed = function() end,
			})
			pause.changed(true)
			helpers.assert_eq(pause.pending(), false)
			pause.start(1)
			pause.start(2)
			timers[1]()
			helpers.assert_eq(resumed, 0)
			helpers.assert_eq(pause.pending(), true)
			timers[2]()
			helpers.assert_eq(resumed, 1)
		end)
	end)
end

--- Ports of the personal registry over one saved table.
local function personal_ports(saved)
	return {
		owner = "small-owners",
		saved = function() return saved end,
		persist = function(name, enabled) saved[name] = enabled; return true end,
		category_on = function() return true end,
		default_for = function() return false end,
	}
end

--- Runs fn over a fresh personal registry and leaves it released.
local function with_registry(ports, fn)
	local Features = require("shortcuts.engine.personal_features")
	Features.shutdown()
	Features.init(ports)
	local ok, failure = pcall(fn)
	Features.shutdown()
	if not ok then error(failure, 0) end
end

local function register_personal_refusals(helpers)
	local Features = require("shortcuts.engine.personal_features")

	helpers.describe("personal parts refusals (shared contract)", function()
		helpers.it("(small-owners) tells the caller what an init lacks", function()
			Features.shutdown()
			local bad = personal_ports({})
			bad.on_changed = "x"
			local cases = {
				{ function() Features.init(nil) end, "init requires its ports" },
				{ function() Features.init({ owner = "" }) end, "init requires an owner" },
				{ function() Features.init({ owner = 3 }) end, "init requires an owner" },
				{ function() Features.init({ owner = "o" }) end, "port saved is missing" },
				{ function() Features.init(bad) end, "on_changed must be a function" },
			}
			for _, case in ipairs(cases) do raised_at_caller(helpers, case[1], case[2]) end
			helpers.assert_eq(Features.is_initialised(), false)
			with_registry(personal_ports({}), function()
				local other = function() Features.init({ owner = "other" }) end
				raised_at_caller(helpers, other, "by small-owners")
			end)
		end)

		helpers.it("(small-owners) every query before init is refused at its caller", function()
			Features.shutdown()
			for _, query in ipairs({
				function() Features.register("a") end,
				function() Features.enabled("a") end,
				function() Features.rows() end,
				function() Features.scope_paths() end,
				function() Features.toggle("a") end,
			}) do
				raised_at_caller(helpers, query, "personal_features: not initiali")
			end
		end)

		helpers.it("(small-owners) refuses a bad registration at the line of the user's file", function()
			with_registry(personal_ports({}), function()
				local named = function() Features.register("with space") end
				raised_at_caller(helpers, named, '"with space" is not a valid name')
				local described = function() Features.register("part", 3) end
				raised_at_caller(helpers, described, "the description of part must be a string")
				helpers.assert_eq(Features.rows(), {})
			end)
		end)

		helpers.it("(small-owners) refuses unreadable switches at the caller's line", function()
			local ports = personal_ports({})
			with_registry(ports, function()
				Features.register("part", "Part")
				ports.saved = function() return "nothing" end
				local rows = function() Features.rows() end
				raised_at_caller(helpers, rows, "the saved switches are unavailable")
				ports.saved = function() return { part = "yes" } end
				raised_at_caller(helpers, rows, "the switch of part is not a boolean")
			end)
		end)

	end)
end

local function register_personal_state(helpers)
	local Features = require("shortcuts.engine.personal_features")

	helpers.describe("personal parts state (shared contract)", function()
		helpers.it("(small-owners) tells the menu of each new part and each saved switch", function()
			local ports, changes = personal_ports({}), 0
			ports.on_changed = function() changes = changes + 1 end
			with_registry(ports, function()
				Features.register("part")
				Features.register("part")
				helpers.assert_eq(changes, 1)
				helpers.assert_eq(Features.toggle("part"), true)
				helpers.assert_eq(changes, 2)
				ports.persist = function() return false end
				helpers.assert_eq(Features.toggle("part"), false)
				helpers.assert_eq(changes, 2)
			end)
			with_registry(personal_ports({}), function()
				Features.register("part")
				helpers.assert_eq(Features.toggle("part"), true, "a menu callback is optional")
			end)
		end)

		helpers.it("(small-owners) the same owner starts again over an empty registry", function()
			with_registry(personal_ports({}), function()
				Features.register("kept", "Kept")
				Features.init(personal_ports({}))
				helpers.assert_eq(Features.rows(), {})
				helpers.assert_contains(raised(helpers, function() Features.init({ owner = "other" }) end),
					"by small-owners")
			end)
		end)

		helpers.it("(small-owners) an invalid or unregistered name never runs or saves", function()
			local saved = { unknown = true }
			with_registry(personal_ports(saved), function()
				Features.register("part", "Part")
				for _, name in ipairs({ "with space", "unknown" }) do
					helpers.assert_eq(Features.toggle(name), false)
					helpers.assert_eq(Features.enabled(name), false)
				end
				helpers.assert_eq(saved, { unknown = true })
			end)
		end)

		helpers.it("(small-owners) accepts a name of the longest size only", function()
			local longest = string.rep("a", Features.MAX_NAME_BYTES)
			helpers.assert_eq(Features.normalize(longest), longest)
			helpers.assert_nil(Features.normalize(longest .. "a"))
			helpers.assert_eq(Features.normalize("A"), "a")
			helpers.assert_nil(Features.normalize(""))
			helpers.assert_nil(Features.normalize(12))
			helpers.assert_nil(Features.normalize(nil))
		end)
	end)
end

local function register_counts(helpers)
	local Counts = require("shortcuts.engine.menu_counts")
	local Features = require("shortcuts.engine.personal_features")

	helpers.describe("Shortcuts submenu counts (shared contract)", function()
		helpers.it("(small-owners) counts the personal parts switched on", function()
			Features.shutdown()
			helpers.assert_eq(Counts.personal_parts(), 0)
			Features.init(personal_ports({ first = true, second = false, third = true }))
			for _, name in ipairs({ "first", "second", "third" }) do Features.register(name) end
			local count = Counts.personal_parts()
			Features.shutdown()
			helpers.assert_eq(count, 2)
		end)

		helpers.it("(small-owners) counts every listed anti-sleep preset", function()
			with_module("shortcuts.engine.actions.auto_click",
				{ preset_rows = function() return { {}, {}, {} } end }, function()
					helpers.assert_eq(Counts.awake_preset_count(), 3)
				end)
		end)

		helpers.it("(small-owners) counts an extension's usable entries only", function()
			helpers.assert_eq(Counts.extension_entries({ {}, { separator = true }, { disabled = true }, {} }), 2)
			helpers.assert_eq(Counts.extension_entries(nil), 0)
			helpers.assert_eq(Counts.extension_entries("rows"), 0)
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	register_catalogue(helpers)
	register_pause(helpers)
	register_personal_refusals(helpers)
	register_personal_state(helpers)
	register_counts(helpers)
end

return M
