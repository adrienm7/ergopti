--- tests/unit/gestures/engine/actions/dispatch/test_parameter_store.lua

--- ==============================================================================
--- MODULE: The values stored for the bindings
--- DESCRIPTION:
--- A value is stored only for a binding this build has and an action that accepts
--- it; a refusal leaves every stored value as it was. A proof taken before a change
--- of value stops being valid with that change.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local it, eq = Dispatch.it, helpers.assert_eq

local LINK, OTHER = "https://one.example", "https://two.example"

--- Publishes the slots of one native owner, as the owner does when it loads.
local function publish(domain, module, prefix, slot)
	local owner = {}
	owner.published_binding_catalogue = function()
		return { prefix = prefix, slots = { [slot] = true } }
	end
	package.loaded[module] = nil
	require("settings.engine.publication.binding_publication").register(domain, module, owner,
		owner.published_binding_catalogue)
	package.loaded[module] = owner
end

--- Publishes every owner the driver can be asked about.
local function publish_owners()
	publish("keyboard", "shortcuts.engine.keyboard_shortcuts", "keyboard__", "primary_1")
	publish("tap", "shortcuts.engine.tap_keys", "tap_key__", "number_row_left")
	publish("gesture", "gestures.engine", "", "tap_3")
	require("keyboard.engine.layers.script_chord_catalogue").get()
end

--- Starts the module over the given stored values.
local function start(world, params)
	world.state = { ga = {}, action_params = params }
	world.actions.init(world.state)
	return world.state
end

local RETIRED = {
	keyboard__gone = "no keyboard shortcut slot of this build has this name",
	tap_key__gone = "no number-row tap key of this build has this name",
	script__gone = "no script chord slot of this build has this name",
}

helpers.describe("which bindings this build has", function()
	it("are those their owner publishes, and a refusal names its reason", function(world)
		publish_owners()
		for binding, reason in pairs(RETIRED) do
			eq({ world.actions.action_parameter_binding_fits(binding) }, { false, reason })
		end
		for _, binding in ipairs({ "keyboard__primary_1", "tap_key__number_row_left", "script__script_altgr_enter",
			"tap_3" }) do
			eq(world.actions.action_parameter_binding_fits(binding), true, binding)
		end
		eq({ world.actions.action_parameter_binding_fits("tap_9") }, { false })
		eq(world.actions.action_parameter_binding_fits(42), nil)
		eq(world.actions.action_parameter_binding_fits(nil), nil)
	end)

	it("are not judged before their owner publishes them", function(world)
		for _, name in ipairs({ "shortcuts.engine.keyboard_shortcuts", "shortcuts.engine.tap_keys", "gestures.engine" }) do
			package.loaded[name] = nil
		end
		for _, binding in ipairs({ "keyboard__gone", "tap_key__gone", "tap_9" }) do
			eq(world.actions.action_parameter_binding_fits(binding), nil, binding)
		end
	end)
end)

helpers.describe("reading a value", function()
	local reports
	local function watch_reports()
		reports = {}
		package.loaded["settings.engine.migration.outdated"] = {
			report = function(path, reason, logger)
				reports[#reports + 1] = { path = path, reason = reason, logs = type(logger.warn) == "function" }
			end,
		}
	end

	it("gives nothing for a retired binding and reports the entry to clean", function(world)
		publish_owners()
		watch_reports()
		for binding in pairs(RETIRED) do eq(world.actions.get_action_parameter(binding, "open_url"), "", binding) end
		local params = { tap_9__open_url = LINK, keyboard__primary_1__open_url = LINK }
		for binding in pairs(RETIRED) do params[binding .. "__open_url"] = LINK end
		start(world, params)
		for binding, reason in pairs(RETIRED) do
			eq(world.actions.get_action_parameter(binding, "search_web"), "", binding)
			eq(#reports, 0, "an entry that is not stored has nothing to clean")
			eq(world.actions.get_action_parameter(binding, "open_url"), "", binding)
			eq(reports, { { path = { "gestures", "action_parameters", binding .. "__open_url" }, reason = reason,
				logs = true } })
			watch_reports()
		end
		eq(world.actions.get_action_parameter("keyboard__primary_1", "open_url"), LINK)
		eq(world.actions.get_action_parameter("tap_9", "open_url"), LINK, "a gesture is judged when it is stored")
		world.state.action_params = "unusable"
		eq(world.actions.get_action_parameter("keyboard__gone", "open_url"), "")
		eq(#reports, 0)
	end)

	it("gives nothing before the driver started or when nothing is stored", function(world)
		eq(world.actions.get_action_parameter("tap_3", "open_url"), "")
		eq(world.actions.get_all_action_parameters(), {})
		start(world, nil)
		eq(world.actions.get_action_parameter("tap_3", "open_url"), "")
		eq(world.actions.get_all_action_parameters(), {})
		world.state.action_params = { tap_3__ = LINK, __open_url = OTHER }
		eq(world.actions.get_action_parameter("tap_3", nil), LINK)
		eq(world.actions.get_action_parameter(nil, "open_url"), OTHER)
		eq(world.actions.get_action_parameter("tap_3", "open_url"), "")
	end)

	it("gives a workflow step the value of that step", function(world)
		start(world, { workflow_step__open_url = OTHER })
		local seen
		require("shortcuts.engine.workflows.step_value").run("open_url", LINK, {
			parameter_spec = world.actions.get_action_parameter_spec, validate = world.actions.validate_action_parameter,
			execute = function(action, binding) seen = world.actions.get_action_parameter(binding, action) end,
		})
		eq(seen, LINK)
		eq(world.actions.get_action_parameter("workflow_step", "open_url"), "")
	end)

	it("hands out a copy of all of them", function(world)
		start(world, { tap_3__open_url = LINK })
		local copy = world.actions.get_all_action_parameters()
		eq(copy, { tap_3__open_url = LINK })
		copy.tap_3__open_url = OTHER
		eq(world.state.action_params, { tap_3__open_url = LINK })
	end)
end)

helpers.describe("storing a value", function()
	it("keeps the values of the other bindings", function(world)
		eq(world.actions.set_action_parameter("tap_3", "open_url", LINK), false, "nothing is stored before the start")
		start(world, nil)
		eq(world.actions.set_action_parameter("tap_3", "open_url", LINK), true)
		eq(world.actions.set_action_parameter("tap_4", "open_url", OTHER), true)
		eq(world.state.action_params, { tap_3__open_url = LINK, tap_4__open_url = OTHER })
	end)

	it("refuses every invalid value and every retired binding, and saves nothing", function(world)
		publish_owners()
		start(world, { tap_3__open_url = LINK })
		package.loaded["ai.engine.prediction.selection_translation"] = { is_valid = function() return false end }
		package.loaded["menu.engine.manifest_menu"] = { resolve_menu_ref = function() end }
		local kind_of = {}
		for action, meta in pairs(package.loaded["_generated.action_catalogue"].actions) do
			if meta.parameter then
				for _, value in ipairs({ "", 42, {} }) do
					eq(world.actions.set_action_parameter("tap_3", action, value), false, action)
				end
				local message = world.actions.parameter_error(action)
				eq(kind_of[message] or meta.parameter, meta.parameter, "each kind of value has its own refusal")
				kind_of[message] = meta.parameter
			end
		end
		for binding in pairs(RETIRED) do eq(world.actions.set_action_parameter(binding, "open_url", LINK), false) end
		eq(world.actions.set_action_parameter("tap_9", "open_url", LINK), false)
		eq(world.state.action_params, { tap_3__open_url = LINK })
	end)

	it("replaces them all, or none", function(world)
		eq(world.actions.replace_action_parameters({}), false, "nothing is replaced before the start")
		start(world, { tap_3__open_url = LINK })
		for _, refused in ipairs({ "text", { [1] = LINK }, { tap_3__open_url = 42 }, { tap_3__open_url = "not a link" } }) do
			eq(world.actions.replace_action_parameters(refused), false)
			eq(world.state.action_params, { tap_3__open_url = LINK })
		end
		local complete = { tap_4__open_url = OTHER, tap_4__from_another_build = "kept" }
		eq(world.actions.replace_action_parameters(complete), true)
		eq(world.state.action_params, complete)
		complete.tap_4__open_url = LINK
		eq(world.state.action_params.tap_4__open_url, OTHER, "the caller's table is not adopted")
	end)
end)

helpers.describe("a proof that no value changed", function()
	it("ends with any change of value", function(world)
		local before_start = world.actions.capture_parameter_delivery_guard()
		eq(before_start(), false)
		start(world, { tap_3__open_url = LINK })
		eq(before_start(), false)
		local guard = world.actions.capture_parameter_delivery_guard()
		eq(guard(), true)
		eq(world.actions.set_action_parameter("tap_3", "open_url", LINK), true)
		eq(guard(), false, "the same value set again is a change")
		guard = world.actions.capture_parameter_delivery_guard()
		eq(world.actions.replace_action_parameters({ tap_3__open_url = LINK }), true)
		eq(guard(), false)
		guard = world.actions.capture_parameter_delivery_guard()
		world.state.action_params = { tap_3__open_url = LINK }
		eq(guard(), false, "another table is another set of values")
		eq(world.actions.capture_parameter_delivery_guard()(), true)
	end)
end)

helpers.describe("a proof that the file and the driver agree", function()
	local asked
	local function recognizes(binding)
		asked[#asked + 1] = tostring(binding)
		return binding ~= "elsewhere"
	end
	local function capture(world, source, callback)
		asked = {}
		return world.actions.capture_parameter_source_guard({ gestures = { action_parameters = source } },
			callback or recognizes)
	end

	it("needs a started driver, a document and a rule", function(world)
		eq(capture(world, {}), nil)
		start(world, nil)
		eq(capture(world, {}), nil)
		world.state.action_params = {}
		eq(world.actions.capture_parameter_source_guard("text", recognizes), nil)
		eq(world.actions.capture_parameter_source_guard({}, "rule"), nil)
		eq(capture(world, "text"), nil)
		eq(world.actions.capture_parameter_source_guard({}, recognizes)(), true)
		eq(world.actions.capture_parameter_source_guard({ gestures = "text" }, recognizes)(), true)
	end)

	it("compares the valid values of the bindings the caller recognizes", function(world)
		start(world, { tap_3__open_url = LINK, elsewhere__open_url = LINK, junk = "x" })
		for _, case in ipairs({
			{ { tap_3__open_url = LINK }, true }, { { tap_3__open_url = LINK, elsewhere__open_url = OTHER }, true },
			{ { tap_3__open_url = LINK, tap_4__open_url = "not a link" }, true },
			{ { tap_3__open_url = LINK, other_junk = "y" }, true },
			{ { tap_3__open_url = OTHER }, false }, { {}, false },
			{ { tap_3__open_url = LINK, tap_4__open_url = LINK }, false },
		}) do
			local guard = capture(world, case[1])
			eq(guard ~= nil and guard(), case[2])
			for _, binding in ipairs(asked) do
				eq(binding == "tap_3" or binding == "tap_4" or binding == "elsewhere", true, binding)
			end
		end
	end)

	it("ends with any change of value, even one made while it is taken", function(world)
		start(world, { tap_3__open_url = LINK })
		local source = { tap_3__open_url = LINK }
		local guard = capture(world, source)
		eq(guard(), true)
		eq(world.actions.set_action_parameter("tap_3", "open_url", LINK), true)
		eq(guard(), false)
		guard = capture(world, source)
		world.state.action_params = { tap_3__open_url = LINK }
		eq(guard(), false)
		eq(capture(world, source, function()
			world.actions.set_action_parameter("tap_3", "open_url", LINK)
			return true
		end), nil)
	end)
end)
