--- tests/unit/core/ui/editors/test_sequences_editor_refusals.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Editor Refusals (Linux)
--- DESCRIPTION:
--- A configuration that cannot be read or written keeps its bytes and the
--- running shortcuts, and the page says the change was refused. The modifiers
--- the tap-holds take are told with the action of their tap, and none is taken
--- while the tap-holds are not loaded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.lua.shortcuts.sequence_window_contract")

local WRITER = "core.text.engine.toml_codec.writer"
local BODY = '[shortcuts.sequences]\n"tap3-primary_c" = "select_line"\n'

--- Runs one case in an open editor whose page is ready.
--- @param run function (host)
--- @param options table|nil { tap = the tap-hold's action, loaded, body }
local function with_editor(run, options)
	options = options or {}
	local host, replace, finish = Contract.host(options.body or BODY)
	host.lines = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "success", "error" }) do
		logger[level] = function(source, format, ...)
			host.lines[#host.lines + 1] = level .. " " .. source .. " " .. string.format(format, ...)
		end
	end
	replace("core.logger.engine.shim", logger)
	replace("core.ui.ui.session_window", nil)
	replace("core.ui.ui.webview_manager", {
		show = function() return true end, current_epoch = function() return 7 end,
		eval_js = function(_, script) host.scripts[#host.scripts + 1] = script return true end,
	})
	replace("gestures.engine.manager", { get_action_label = Contract.ACTIONS.get_action_label,
		get_action_parameter_spec = Contract.ACTIONS.get_action_parameter_spec, get_picker_items = Contract.picker_items })
	replace("menu.ui.builder.dialogs", { open_action_picker = function() return options.picker end })
	replace("tap_hold.engine.manager", {
		is_initialized = function() return options.loaded ~= false end, get_tap_action = function() return options.tap end,
		claims_tap = function(id)
			if options.loaded == false then error("the tap-holds are not loaded") end
			return id == "left_shift"
		end, set_release_pairs = function() end,
	})
	replace("tap_hold.ui.menu_tap_holds", { _tap_hold_action_label = function(tap) return "tap " .. tap end })
	replace("shortcuts.engine.layout_switch", { current = function(refresh)
		return refresh == true and { { "left_ctrl", "left_shift" } } or {}
	end })
	local ok, failure = xpcall(function()
		local Window = require("shortcuts.ui.sequences_editor")
		helpers.assert_true(Window.open())
		function host.send(message) Window.on_message(message, nil, { epoch = 7 }) end
		host.send("ready")
		run(host, replace)
	end, debug.traceback)
	finish()
	if not ok then error(failure, 0) end
end

--- Removes the binding of the case and answers the page's notice.
local function remove(host)
	host.send({ action = "remove", session = host.state().session, trigger = "tap3-primary_c" })
	return host.state().notice
end

--- Replaces one function of the real configuration writer.
local function with_writer(replace, name, answer)
	local double = setmetatable({ [name] = answer }, { __index = require(WRITER) })
	replace(WRITER, double)
end

helpers.describe("shortcut sequence editor over a configuration it cannot change (Linux)", function()
	helpers.it("names itself in the log once open", function()
		with_editor(function(host)
			helpers.assert_eq(host.lines, { "success shortcut_sequences_editor The shortcut sequence editor window opened." })
		end)
	end)

	helpers.it("answers no page once its session is forgotten", function()
		with_editor(function(host)
			local pushes = #host.scripts
			host.send("ready")
			helpers.assert_eq(#host.scripts, pushes + 1, "the open session answers")
			require("shortcuts.ui.sequences_editor")._reset()
			host.send("ready")
			helpers.assert_eq(#host.scripts, pushes + 1)
		end)
	end)

	helpers.it("writes nothing when the configuration cannot be read", function()
		with_editor(function(host, replace)
			local written = 0
			with_writer(replace, "read_classified", function() return nil, "error" end)
			package.loaded[WRITER].batch_write = function()
				written = written + 1
				return true
			end
			helpers.assert_eq(remove(host), "write_refused")
			helpers.assert_eq({ written, host.reloads, host.file() }, { 0, 0, BODY })
		end)
	end)

	helpers.it("keeps the rows, and says why, when the write is refused", function()
		with_editor(function(host, replace)
			with_writer(replace, "batch_write", function() return false, "the file changed" end)
			helpers.assert_eq(remove(host), "write_refused")
			helpers.assert_eq({ host.reloads, host.file(), host.state().bindings[1].trigger }, { 0, BODY, "tap3-primary_c" })
			helpers.assert_eq(host.lines[2], "error shortcut_sequences_editor The shortcut sequences could not be saved: the file changed.")
		end)
	end)

	helpers.it("writes over exactly the bytes it read", function()
		with_editor(function(host, replace)
			local expected
			with_writer(replace, "batch_write", function(_, _, _, precondition)
				expected = precondition
				return true
			end)
			helpers.assert_eq(remove(host), "saved")
			helpers.assert_eq(expected, { status = "ok", content = BODY })
			helpers.assert_eq(host.reloads, 1)
		end)
	end)

	helpers.it("creates the configuration when there is none yet", function()
		with_editor(function(host, replace)
			local expected
			with_writer(replace, "read_classified", function() return nil, "absent" end)
			package.loaded[WRITER].batch_write = function(_, _, _, precondition)
				expected = precondition
				return true
			end
			helpers.assert_eq(remove(host), "saved")
			helpers.assert_eq(expected, { status = "absent" })
		end)
	end)
end)

helpers.describe("shortcut sequence editor beside the tap-holds and the picker (Linux)", function()
	helpers.it("names the tap of a modifier a tap-hold takes, unless it has none", function()
		for tap, label in pairs({ copy = "tap copy", [""] = false, none = "tap none" }) do
			with_editor(function(host)
				helpers.assert_eq(host.state().claimed, { { role = "shift", key = "left_shift", label = label or nil } }, tap)
			end, { tap = tap })
		end
		with_editor(function(host)
			helpers.assert_eq(host.state().claimed, { { role = "shift", key = "left_shift" } })
		end)
	end)

	helpers.it("takes no modifier while the tap-holds are not loaded", function()
		with_editor(function(host)
			local state = host.state()
			helpers.assert_eq(state.claimed, {})
			helpers.assert_true(#state.free_roles > 0)
		end, { loaded = false })
	end)

	helpers.it("asks the desktop again for the pairs that switch its layout", function()
		with_editor(function(host)
			helpers.assert_eq(host.state().layout_switch.pairs, { { "left_ctrl", "left_shift" } })
		end)
	end)

	for _, case in ipairs({ { picker = true }, { picker = false, notice = "picker_refused" }, { picker = 1, notice = "picker_refused" } }) do
		helpers.it("tells whether the action picker opened: " .. tostring(case.picker), function()
			with_editor(function(host)
				local pushes = #host.scripts
				host.send({ action = "assign", session = host.state().session, trigger = "tap3-primary_c" })
				helpers.assert_eq({ #host.scripts - pushes, host.state().notice }, { case.notice and 1 or 0, case.notice })
			end, { picker = case.picker })
		end)
	end
end)
