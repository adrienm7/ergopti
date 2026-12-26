--- tests/unit/layouts/engine/test_pending_layout_contract.lua

--- ==============================================================================
--- MODULE: Pending Layout Activation Contract Tests
--- DESCRIPTION:
--- Pins what the pending record promises around the ordinary story: what it
--- stores, which collaborators and stored records it refuses, when a selection
--- in flight still owns its layout, and what a boot reports about each layout.
---
--- FEATURES & RATIONALE:
--- 1. The store is a small in-memory port that counts its calls, so « nothing
---    was written » is checked and not supposed.
--- 2. A boot is a second load of the module over the same store: the state the
---    module keeps in memory must not be needed to finish a request.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULE = "layouts.engine.pending_layout_activation"
-- 1800000000 is 2027-01-15 08:00:00 UTC.
local INSTALLED_AT, INSTALLED_TEXT = 1800000000, "2027-01-15T08:00:00Z"

--- Builds the in-memory world the collaborators act on.
--- @return table world, table deps
local function new_world()
	local world = { stored = nil, keys = {}, reads = 0, writes = 0, live = {}, asked = {}, selections = {}, logs = {} }
	local deps = {
		storage = {
			read_exact = function(key)
				world.keys[key] = true
				world.reads = world.reads + 1
				if world.read_refused then return false, nil end
				return true, world.stored
			end,
			set = function(key, value)
				world.keys[key] = true
				world.writes, world.stored = world.writes + 1, value
				return not world.write_refused
			end,
			delete = function(key)
				world.keys[key] = true
				world.writes = world.writes + 1
				if not world.delete_lost then world.stored = nil end
				return not world.write_refused
			end,
		},
		is_live = function(name)
			world.asked[#world.asked + 1] = name
			if world.live[name] == "unreadable" then return nil, "no list" end
			return world.live[name] == true, nil
		end,
		select = function(id, on_done)
			world.selections[#world.selections + 1] = { id = id, done = on_done }
			if world.select_raises then error("no launcher") end
			return world.select_answer
		end,
		encode_json = Json.encode,
		decode_json = Json.decode,
		now = function() return INSTALLED_AT end,
		reason = "macos_requires_logout",
	}
	return world, deps
end

--- Loads a fresh module over a world, as a boot does.
--- @param world table
--- @param deps table
--- @return table Pending
local function boot(world, deps)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(component, message, ...)
			helpers.assert_eq(component, "keymap.pending_layout_activation", "the line names its component")
			world.logs[#world.logs + 1] = { level = level, text = string.format(message, ...) }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	local Pending = helpers.load_with_stubs(MODULE)
	if deps then Pending.init(deps) end
	return Pending
end

--- Takes the levels logged since the last call: what the module told, not how.
--- @param world table
--- @return string levels Comma-separated.
local function told(world)
	local levels = {}
	for index, line in ipairs(world.logs) do levels[index] = line.level end
	world.logs = {}
	return table.concat(levels, ",")
end

--- Registers a case that restores every module and global it loaded.
--- @param name string
--- @param body function fn(world, deps)
local function case(name, body)
	helpers.it(name, function()
		helpers.with_stub_scope({ MODULE, "core.logger.engine.logger" }, function() body(new_world()) end)
	end)
end

--- Expects a refusal naming its cause at the line that made the call.
--- @param fragment string
--- @param call function
local function refuses(fragment, call)
	local message = tostring(helpers.assert_throws(call))
	helpers.assert_contains(message, fragment)
	helpers.assert_contains(message, "test_pending_layout_contract.lua")
end

--- Stores one entry the way a previous session left it.
--- @param world table
--- @param select boolean
local function leave_pending(world, select)
	world.stored = Json.encode({ schema = 1, layouts = {
		bepo = { keyboard_name = "Bépo", select = select, recorded_at = INSTALLED_AT },
	} })
end

local function register_ownership()
	case("refuses every entry point before init, at the caller's line", function(world)
		local Pending = boot(world, nil)
		helpers.assert_eq(Pending.is_initialized(), false)
		for _, name in ipairs({ "record", "request_select", "forget", "pending", "resume" }) do
			refuses("pending_layout_activation." .. name .. " called before init()", function() Pending[name]("bepo", "Bépo") end)
		end
	end)

	case("takes its collaborators once", function(world, deps)
		local Pending = boot(world, deps)
		helpers.assert_eq(Pending.is_initialized(), true)
		helpers.assert_eq(told(world), "debug")
		refuses("called twice", function() Pending.init(deps) end)
	end)

	case("refuses an incomplete set of collaborators and stays uninitialized", function(world, complete)
		local Pending = boot(world, nil)
		local function without(target, field, value)
			local copy = {}
			for key, original in pairs(target) do copy[key] = original end
			copy[field] = value
			return copy
		end
		local broken = {
			{ "needs its collaborators", nil },
			{ "needs storage", without(complete, "storage", nil) },
			{ "needs the reason", without(complete, "reason", nil) },
			{ "needs the reason", without(complete, "reason", "") },
		}
		for _, name in ipairs({ "read_exact", "set", "delete" }) do
			broken[#broken + 1] = { "needs storage", without(complete, "storage", without(complete.storage, name, true)) }
		end
		for _, name in ipairs({ "is_live", "select", "encode_json", "decode_json", "now" }) do
			broken[#broken + 1] = { "init needs " .. name, without(complete, name, true) }
		end
		for index = 1, #broken do
			local err = helpers.assert_throws(function() Pending.init(broken[index][2]) end)
			helpers.assert_contains(tostring(err), broken[index][1])
			helpers.assert_eq(Pending.is_initialized(), false)
		end
	end)
end

local function register_record()
	case("stores the layout, its name, the wish to use it and the time it was installed", function(world, deps)
		local Pending = boot(world, deps)
		told(world)
		helpers.assert_eq(Pending.record("bepo", "Bépo"), true)
		helpers.assert_eq(told(world), "info")
		helpers.assert_eq(Json.decode(world.stored), { schema = 1, layouts = {
			bepo = { keyboard_name = "Bépo", select = false, recorded_at = INSTALLED_AT },
		} })
		Pending.record("bepo", "Bépo")
		helpers.assert_eq(Pending.pending("bepo").select, false, "recording again asks for no selection")
		told(world)
		helpers.assert_eq(Pending.request_select("bepo"), true)
		helpers.assert_eq(told(world), "info")
		helpers.assert_eq(Pending.pending("bepo"),
			{ keyboard_name = "Bépo", select = true, recorded_at = INSTALLED_AT })
		helpers.assert_nil(Pending.pending("ergol"))
		Pending.forget("bepo")
		helpers.assert_eq(world.keys, { pending_layout_activation = true },
			"another key would lose what an earlier version recorded")
	end)

	case("writes nothing for an identity or a time it cannot keep", function(world, deps)
		local Pending = boot(world, deps)
		for _, identity in ipairs({ { nil, "Bépo" }, { 5, "Bépo" }, { "", "Bépo" }, { "bepo", nil }, { "bepo", 5 }, { "bepo", "" } }) do
			told(world)
			helpers.assert_eq(Pending.record(identity[1], identity[2]), false)
			helpers.assert_eq(told(world), "error")
		end
		for _, time in ipairs({ "1800000000", 0.5, 0 / 0, 1 / 0, 1e100 }) do
			deps.now = function() return time end
			helpers.assert_eq(Pending.record("bepo", "Bépo"), false, "time " .. tostring(time))
			helpers.assert_eq(told(world), "error")
		end
		helpers.assert_eq(world.writes, 0)
	end)

	case("reports a write as failed when the store refuses it, even if the value arrived", function(world, deps)
		local Pending = boot(world, deps)
		Pending.record("bepo", "Bépo")
		told(world)
		world.write_refused = true
		helpers.assert_eq(Pending.record("bepo", "Bépo"), false)
		helpers.assert_eq(told(world), "error", "a refused write announces no success")
		helpers.assert_eq(Pending.request_select("bepo"), false)
		helpers.assert_eq(told(world), "error")
		world.write_refused = false
		deps.encode_json = function() return nil end
		local before = world.writes
		helpers.assert_eq(Pending.record("bepo", "Bépo"), false)
		helpers.assert_eq(told(world), "error")
		helpers.assert_eq(world.writes, before, "an unencodable record never reaches the store")
	end)

	case("refuses to select a layout that is not pending, and writes nothing", function(world, deps)
		local Pending = boot(world, deps)
		told(world)
		helpers.assert_eq(Pending.request_select("bepo"), false)
		helpers.assert_eq(world.writes, 0)
		helpers.assert_contains(world.logs[1].text, "it is not pending", "an absent request is no read failure")
		helpers.assert_eq(told(world), "error")
	end)
end

local function register_forget()
	case("forgets one layout and keeps the others", function(world, deps)
		local Pending = boot(world, deps)
		Pending.record("bepo", "Bépo")
		Pending.record("ergol", "Ergo-L")
		told(world)
		helpers.assert_eq(Pending.forget("bepo"), true)
		helpers.assert_eq(told(world), "debug")
		helpers.assert_nil(Pending.pending("bepo"))
		helpers.assert_eq(Pending.pending("ergol").keyboard_name, "Ergo-L")
	end)

	case("has nothing to write for a layout that was not pending", function(world, deps)
		local Pending = boot(world, deps)
		helpers.assert_eq(Pending.forget("bepo"), true)
		helpers.assert_eq(world.writes, 0)
	end)

	case("reports a lost or refused removal of the last layout", function(world, deps)
		local Pending = boot(world, deps)
		Pending.record("bepo", "Bépo")
		told(world)
		world.delete_lost = true
		helpers.assert_eq(Pending.forget("bepo"), false)
		helpers.assert_eq(told(world), "error", "a lost removal announces no success")
		world.delete_lost, world.write_refused = false, true
		helpers.assert_eq(Pending.forget("bepo"), false)
	end)

	case("proves no removal while the store cannot be read back", function(world, deps)
		local Pending = boot(world, deps)
		Pending.record("bepo", "Bépo")
		local delete = deps.storage.delete
		deps.storage.delete = function(key)
			world.read_refused = true
			return delete(key)
		end
		helpers.assert_eq(Pending.forget("bepo"), false)
	end)
end

local function register_stored_record()
	local valid = '{"keyboard_name":"B","select":true,"recorded_at":1}'
	local function entry(id, body) return '{"schema":1,"layouts":{"' .. id .. '":' .. body .. "}}" end

	case("refuses a stored record it did not write, and leaves it alone", function(world, deps)
		local Pending = boot(world, deps)
		for _, raw in ipairs({
			42, "{", "5", '{"layouts":{}}', '{"schema":1}', '{"schema":1,"layouts":5}',
			'{"schema":1,"layouts":[' .. valid .. "]}", entry("", valid), entry("b", "5"),
			entry("b", '{"select":true,"recorded_at":1}'),
			entry("b", '{"keyboard_name":"","select":true,"recorded_at":1}'),
			entry("b", '{"keyboard_name":"B","recorded_at":1}'),
			entry("b", '{"keyboard_name":"B","select":true}'),
			entry("b", '{"keyboard_name":"B","select":true,"recorded_at":1.5}'),
			entry("b", '{"keyboard_name":"B","select":true,"recorded_at":"1"}'),
		}) do
			world.stored = raw
			told(world)
			helpers.assert_eq(Pending.resume(), { confirmed = 0, waiting = 0, unreadable = 1 }, tostring(raw))
			helpers.assert_nil(Pending.pending("b"))
			helpers.assert_eq(Pending.forget("b"), false)
			helpers.assert_eq(Pending.record("b", "B"), false)
			helpers.assert_eq(told(world), "error,error,error", "each refused call says so once")
		end
		helpers.assert_eq(world.writes, 0)
		world.stored = entry("b", valid)
		helpers.assert_eq(Pending.pending("b").keyboard_name, "B", "the entry the refused ones were made from is valid")
	end)

	case("takes nothing from a decoder that raised, whatever it raised", function(world, deps)
		leave_pending(world, true)
		deps.decode_json = function() error({ schema = 1, layouts = {} }) end
		helpers.assert_eq(boot(world, deps).resume().unreadable, 1)
	end)

	case("says why a record cannot be read", function(world, deps)
		local Pending = boot(world, deps)
		for _, expected in ipairs({
			{ 42, "not a JSON string" }, { "{", "not a pending-layout record" }, { entry("b", "5"), "invalid layout entry" },
		}) do
			world.stored = expected[1]
			Pending.resume()
			helpers.assert_contains(world.logs[#world.logs].text, expected[2])
		end
		world.read_refused = true
		Pending.resume()
		helpers.assert_contains(world.logs[#world.logs].text, "could not be read")
	end)
end

helpers.describe("pending layout: ownership", register_ownership)
helpers.describe("pending layout: recording", register_record)
helpers.describe("pending layout: forgetting", register_forget)
helpers.describe("pending layout: stored record", register_stored_record)

local function register_selection()
	case("finishes at the next boot a selection asked for in the previous session", function(world, deps)
		leave_pending(world, true)
		world.live["Bépo"] = true
		local Pending = boot(world, deps)
		helpers.assert_eq(Pending.resume(), { confirmed = 1, waiting = 0, unreadable = 0 })
		helpers.assert_eq(#world.selections, 1)
		helpers.assert_eq(world.selections[1].id, "bepo")
		helpers.assert_not_nil(Pending.pending("bepo"), "the request stays until the selection settles")
		told(world)
		world.selections[1].done(true)
		helpers.assert_eq(told(world), "debug,info", "forgotten, then selected")
		helpers.assert_nil(world.stored)
	end)

	case("settles a selection once", function(world, deps)
		leave_pending(world, true)
		world.live["Bépo"] = true
		local Pending = boot(world, deps)
		Pending.resume()
		local done = world.selections[1].done
		told(world)
		done(false, "refused", "no launcher")
		helpers.assert_eq(told(world), "warn")
		done(true)
		helpers.assert_not_nil(Pending.pending("bepo"), "a second answer cannot overturn the first")
		Pending.resume()
		helpers.assert_eq(#world.selections, 2, "a settled failure is asked again")
	end)

	case("keeps a wish renewed while the older selection was in flight", function(world, deps)
		leave_pending(world, true)
		world.live["Bépo"] = true
		local Pending = boot(world, deps)
		Pending.resume()
		helpers.assert_eq(Pending.request_select("bepo"), true)
		world.selections[1].done(true)
		helpers.assert_not_nil(Pending.pending("bepo"))
	end)

	case("leaves the store alone when the layout was forgotten during its selection", function(world, deps)
		leave_pending(world, true)
		world.live["Bépo"] = true
		local Pending = boot(world, deps)
		Pending.resume()
		Pending.forget("bepo")
		local reads, writes = world.reads, world.writes
		world.selections[1].done(true)
		helpers.assert_eq({ world.reads, world.writes }, { reads, writes })
	end)

	case("asks again after a selection that could not start", function(world, deps)
		leave_pending(world, true)
		world.live["Bépo"] = true
		local Pending = boot(world, deps)
		for attempt, refusal in ipairs({ { answer = false }, { raises = true }, { answer = false } }) do
			world.select_answer, world.select_raises = refusal.answer, refusal.raises
			Pending.resume()
			helpers.assert_eq(#world.selections, attempt)
			helpers.assert_eq(world.logs[#world.logs].level, "error")
			helpers.assert_not_nil(Pending.pending("bepo"))
		end
	end)

	case("starts over after the test seam released the collaborators", function(world, deps)
		leave_pending(world, true)
		world.live["Bépo"] = true
		local Pending = boot(world, deps)
		Pending.resume()
		Pending._reset()
		helpers.assert_eq(Pending.is_initialized(), false)
		Pending.init(deps)
		Pending.resume()
		helpers.assert_eq(#world.selections, 2, "the released session's selection owns nothing")
	end)
end

local function register_boot_report()
	case("asks macOS about each layout by its keyboard name, in a stable order", function(world, deps)
		local Pending = boot(world, deps)
		for _, id in ipairs({ "d", "b", "a", "c", "e" }) do Pending.record(id, "Name " .. id) end
		world.live["Name b"], world.live["Name c"], world.live["Name d"] = true, true, "unreadable"
		world.live["Name e"] = "unreadable"
		told(world)
		helpers.assert_eq(Pending.resume(), { confirmed = 2, waiting = 1, unreadable = 2 })
		helpers.assert_eq(told(world), "warn,info,debug,info,debug,error,error", "each layout is accounted for")
		helpers.assert_eq(table.concat(world.asked, ","), "Name a,Name b,Name c,Name d,Name e")
		helpers.assert_eq(#world.selections, 0)
		helpers.assert_nil(Pending.pending("b"))
		helpers.assert_eq({ Pending.pending("a") ~= nil, Pending.pending("d") ~= nil }, { true, true })
	end)

	case("counts every layout still off", function(world, deps)
		local Pending = boot(world, deps)
		Pending.record("a", "Name a")
		Pending.record("b", "Name b")
		helpers.assert_eq(Pending.resume(), { confirmed = 0, waiting = 2, unreadable = 0 })
	end)

	case("dates each layout by its install, so a logout that did not help is visible", function(world, deps)
		leave_pending(world, false)
		local Pending = boot(world, deps)
		Pending.resume()
		local off = world.logs[#world.logs]
		helpers.assert_eq(off.level, "warn")
		helpers.assert_contains(off.text, INSTALLED_TEXT)
		helpers.assert_contains(off.text, "macos_requires_logout")
		world.live["Bépo"] = true
		Pending.resume()
		helpers.assert_contains(world.logs[#world.logs - 1].text, INSTALLED_TEXT)
	end)
end

--- Builds the production collaborators over stand-ins of the modules they name.
--- @param calls table Receives each forwarded call.
--- @return table deps
local function production(calls)
	package.loaded["core.fs.adapters.storage"] = { read_exact = "read", set = "set", delete = "delete" }
	package.loaded["layouts.engine.input_sources"] = { is_live_enabled = function(name)
		calls[#calls + 1] = name
		return nil, "unreadable list"
	end }
	package.loaded["layouts.engine.registry.registry"] = {
		REASON_REQUIRES_LOGOUT = "macos_requires_logout",
		select = function(id, on_done)
			calls[#calls + 1] = { id, on_done }
			return false
		end,
	}
	-- Required plainly: the stub loader would drop these stand-ins first.
	return require(MODULE).production_deps()
end

local function register_production()
	helpers.it("hands the module the driver's own storage, live list, selection and clock", function()
		helpers.with_stub_scope({ MODULE, "core.fs.adapters.storage", "layouts.engine.input_sources",
			"layouts.engine.registry.registry" }, function()
			local calls = {}
			local deps = production(calls)
			helpers.assert_eq(deps.storage, { read_exact = "read", set = "set", delete = "delete" })
			helpers.assert_eq({ deps.is_live("Bépo") }, { nil, "unreadable list" })
			local function on_done() end
			helpers.assert_eq(deps.select("bepo", on_done), false)
			helpers.assert_eq(calls[1], "Bépo")
			helpers.assert_eq(calls[2][1], "bepo")
			helpers.assert_true(calls[2][2] == on_done, "the selection answers the module's own callback")
			helpers.assert_eq(deps.reason, "macos_requires_logout")
			helpers.assert_eq(deps.decode_json(deps.encode_json({ schema = 1 })), { schema = 1 })
			helpers.assert_true(math.abs(deps.now() - os.time()) <= 1, "installs are dated by the wall clock")
		end)
	end)
end

helpers.describe("pending layout: selection after the login", register_selection)
helpers.describe("pending layout: boot report", register_boot_report)
helpers.describe("pending layout: production collaborators", register_production)
