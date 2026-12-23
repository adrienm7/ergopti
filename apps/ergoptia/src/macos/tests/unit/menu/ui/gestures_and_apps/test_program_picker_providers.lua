--- tests/unit/menu/ui/gestures_and_apps/test_program_picker_providers.lua

--- Drives actual menu providers and helpers with independent persistence receipts.
local helpers = require("tests.helpers")
local ProgramParameter = require("settings.engine.program_parameter")
local SCALAR = '{"version":1,"executable":"/private/tool","arguments":["two words",""]}'

local function with_provider(kind, options, body)
	local selected = options.action == nil and "run_program" or options.action
	local scalar = options.scalar == nil and SCALAR or options.scalar
	local saved = {}
	for name, value in pairs(package.loaded) do saved[name] = value end
	local fixture = { action = options.foreign_native or "none", canonical_action = "none", parameters = { retained = "unrelated" },
		canonical_parameters = { retained = "unrelated" }, saves = 0, updates = 0, sets = 0, errors = 0 }
	local function copy(source)
		local result = {}
		for key, value in pairs(source) do result[key] = value end
		return result
	end
	local function receipt(mode)
		if mode == "throw" then error("synthetic refusal") end
		if mode == "nil" then return nil end
		return mode ~= "false"
	end
	local publish_assignment
	local function set_action(_, value)
		fixture.sets = fixture.sets + 1
		if value == "none" and options.refuse_restore then return false end
		fixture.action = value
		if value == selected then
			local committed = receipt(options.assign)
			if committed ~= true then return committed end
		end
		if kind ~= "script" then
			if publish_assignment(value) ~= true then return false end
			fixture.canonical_action = value
		end
		return true
	end
	local gestures = {
		is_assignable = function() return true end,
		program_binding_supported = function() return true end,
		program_admission_available = function()
			if options.readiness == "throw" then error(SCALAR) end
			if options.readiness == "nil" then return nil end
			return options.readiness ~= "false"
		end,
		get_sg_names = function() return { "none", selected } end,
		get_action_label = function(value) return value end,
		get_action_parameter_spec = function(action)
			local row = require("_generated.action_catalogue").actions[action]
			return row and row.parameter
		end,
		get_action_parameter = function(binding, action) return fixture.parameters[binding .. "__" .. action] or "" end,
		get_all_action_parameters = function() return copy(fixture.parameters) end,
		replace_action_parameters = function(snapshot) fixture.parameters = copy(snapshot); return true end,
		set_action_parameter = function(binding, action, value)
			fixture.parameters[binding .. "__" .. action] = value
			return receipt(options.parameter)
		end,
		validate_action_parameter = function(_, value)
			if selected == "run_program" then return ProgramParameter.parse(value, "posix") ~= nil end
			return value == scalar
		end,
		parameter_prompt = function() return "Program" end,
		parameter_error = function() return "Invalid program" end,
		send_vocabulary = function() return {} end,
		llm_prompt_choices = function() return {} end,
		llm_prompt_default_count = function() return 1 end,
		llm_vision_choices = function() return {} end,
		llm_language_choices = function() return {} end,
	}
	local binding = kind == "keyboard" and "keyboard__primary_1" or kind == "tap" and "tap_key__number_row_left" or "script__script_altgr_enter"
	local picker_callback, rows, state
	local ok, failure = xpcall(function()
		-- An Add row's numbered caption needs its {1}: every group has one.
		package.loaded["core.i18n.engine.i18n"] = { get = function(key)
				if key:match("_add$") then return key .. " {1}" end
				return key
			end,
			section = function(key) return key end, decorate_section = function(key) return key end }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message, ...) fixture.errors = fixture.errors + 1; fixture.last_error = string.format(message, ...); if message:find("did not commit", 1, true) then fixture.transaction_error = string.format(message, ...) end end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.ui.engine.dialog_util"] = { text_prompt = function(_, _, _, confirm, cancel)
			return options.cancel and cancel or confirm, scalar
		end }
		local original_prompt = package.loaded["core.ui.engine.dialog_util"].text_prompt
		package.loaded["core.ui.engine.dialog_util"].text_prompt = function(...)
			local button, value = original_prompt(...)
			return button, options.scalar or value
		end
		package.loaded["core.ui.engine.dialog_util"].block_alert = function(_, reason) fixture.warning = reason end
		package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function() return nil end }
		package.loaded["shortcuts.adapters.apple_shortcuts_native"] = nil
		package.loaded["core.timing.engine.deferred_work"] = { after = function(_, callback)
			if options.reject_schedule then return false end
			callback(); return true
		end }
		package.loaded["shortcuts.ui.action_picker"] = { open = function(settings, callback)
			helpers.assert_eq(settings.items[1].id, selected)
			helpers.assert_eq(settings.items[1].disabled, options.unavailable and true or nil, "program selection must follow registration readiness")
			if options.unavailable then helpers.assert_eq(settings.items[1].hint, "platform_reason.program_runner_unavailable") end
			picker_callback = callback
		end }
		package.loaded["gestures.engine.actions_aux_owner"] = { program_available = function() return true end }
		package.loaded["shortcuts.engine.input_source_conflict"] = { check = function(_, _, callback) callback({}); return true end }
		package.loaded["core.process.adapters.shell_runner"] = {}
		package.loaded["layouts.adapters.input_source_broker"] = { subscribe = function() return true end }
		package.loaded["shortcuts.engine.bindings"] = { reconcile_tap_keys = function()
			if fixture.action == selected then return receipt(options.reconcile) end
			return true
		end }
		package.loaded["shortcuts.engine.tap_keys"] = {
			ensure_loaded = function() end, keys = function() return { { id = "number_row_left" } } end,
			get_action = function() return fixture.action end, set_action = set_action,
			binding_id = function(id) return "tap_key__" .. id end, display_name = function() return "1" end,
		}
		package.loaded["shortcuts.engine"] = {
			DEFAULT_STATE = { shortcuts = true },
			get_keyboard_slot_groups = function() return { { prefix = "primary_" } } end,
			get_keyboard_group_label = function() return "primary_" end,
			get_keyboard_group_modifiers_label = function() return "Cmd" end,
			assigned_keyboard_slots = function() return { { id = "primary_1", action = fixture.action } } end,
			get_keyboard_action = function() return fixture.action end, set_keyboard_action = set_action,
			keyboard_binding_id = function(id) return "keyboard__" .. id end,
			get_keyboard_slot_label = function(id) return id end,
			get_keyboard_slot_chord = function() return { "cmd" }, "1" end,
		}
		for _, name in ipairs({ "shortcuts.ui.menu.utils", "layouts.ui.menu.keyboard_slots", "tap_hold.ui.menu_tap_keys", "shortcuts.ui.menu.shortcuts" }) do package.loaded[name] = nil end
		state = { shortcuts = true, script_control_shortcuts = { script_altgr_enter = "none" } }
		local ctx = { gestures = gestures, state = state, shortcuts = {},
			save_prefs = function()
				fixture.saves = fixture.saves + 1
				local committed = receipt(options.save)
				if committed == true then
					fixture.canonical_parameters = copy(fixture.parameters)
					fixture.canonical_action = fixture.action
				end
				return committed
			end,
			updateMenu = function() fixture.updates = fixture.updates + 1 end,
		}
		local owner
		owner, publish_assignment = require("tests.support.program_parameter_fixture")(gestures, state, kind,
			function() return fixture.action end, ctx.save_prefs)
		ctx.commit_program_parameter = owner.apply
		if kind == "keyboard" then
			rows = require("layouts.ui.menu.keyboard_slots").provide_rows(ctx)
			-- The assigned slot row follows the group's restore, clear and separator.
			local slot_row
			for _, item in ipairs(rows[1].items) do
				if type(item.label) == "string" and item.label:find("primary_1", 1, true) then slot_row = item end
			end
			assert(slot_row, "the group lists its assigned slot")
			slot_row.action()
		elseif kind == "tap" then
			rows = require("tap_hold.ui.menu_tap_keys").provide_rows(ctx)
			rows[1].action()
		else
			package.loaded["shortcuts.engine.actions.text"] = { WRAP_GROUPS = {} }
			package.loaded["menu.ui.builder.utils"] = {}
			package.loaded["menu.engine.manifest_reader"] = {}
			package.loaded["menu.engine.manifest_menu"] = require("tests.support.declared_menu_parent_fixture").stub(function(id, _, _, groups, _, providers)
				if id == "shortcuts_menu" then return groups.script_control() end
				rows = providers.script_control_shortcuts()
				return rows
			end)
			ctx.script_control = { ACTIONS = { selected }, SCRIPT_BINDING_PREFIX = "script__",
				script_chord_slots = function() return { { id = "script_altgr_enter" } } end,
				script_chord_holder = function() return "right_option" end,
				set_shortcut_action = set_action,
				get_shortcut_actions = function() return { script_altgr_enter = fixture.action } end,
			}
			local held
			ctx.commit_script_action = require("menu.ui.transactions.script_action_transaction").new({
				state = state, script_control = ctx.script_control, paused = function() return false end,
				save_prefs = ctx.save_prefs,
				admission = function(_, fn, claim)
					if held and not held.retry_restore() then return false end
					held = nil
					local result = fn()
					if claim.pending() then held = claim end
					return result
				end,
			}).assign
			require("shortcuts.ui.menu.shortcuts").build(ctx)
			-- The slot row opens the shared picker, as on Windows; the pick runs
			-- the same transaction the inline row ran (menu-script-slots-picker).
			helpers.assert_nil(rows[1].items, "a script slot row must not inline the action catalogue")
			fixture.repeat_action = function()
				picker_callback = nil
				rows[1].action()
				helpers.assert_type(picker_callback, "function")
				return picker_callback(selected)
			end
			fixture.action_receipt = fixture.repeat_action()
		end
		if options.scalar and picker_callback then
			local original = picker_callback
			picker_callback = function(id) return original(id, options.scalar) end
		end
		body(fixture, function()
			if kind ~= "script" then
				helpers.assert_type(picker_callback, "function")
				if options.cancel then return picker_callback(selected) end
				return picker_callback(selected, scalar)
			end
		end, state)
	end, debug.traceback)
	package.loaded["core.process.adapters.shell_runner"] = saved["core.process.adapters.shell_runner"]
	for name in pairs(package.loaded) do if saved[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(saved) do package.loaded[name] = value end
	if not ok then error(failure, 0) end
end

for _, kind in ipairs({ "keyboard", "tap", "script" }) do
	local binding = kind == "keyboard" and "keyboard__primary_1" or kind == "tap" and "tap_key__number_row_left" or "script__script_altgr_enter"
	helpers.describe("program transaction through actual " .. kind .. " provider", function()
		if kind == "script" then
			helpers.it("reports refusal to schedule a script action parameter", function()
				with_provider(kind, { reject_schedule = true }, function(fixture)
					helpers.assert_eq(fixture.action_receipt, false)
					helpers.assert_eq(fixture.action, "none")
					helpers.assert_eq(fixture.saves, 0)
				end)
			end)
			helpers.it("refuses a plain action when its runtime setter refuses", function()
				with_provider(kind, { action = "save", assign = "false" }, function(fixture, _, state)
					helpers.assert_eq(fixture.action_receipt, false)
					helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "none")
					helpers.assert_eq(fixture.saves, 0)
				end)
			end)
			helpers.it("restores a plain action when preference publication refuses", function()
				with_provider(kind, { action = "save", save = "false" }, function(fixture, _, state)
					helpers.assert_eq(fixture.action_receipt, false)
					helpers.assert_eq(fixture.action, "none")
					helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "none")
					helpers.assert_eq(fixture.saves, 1)
				end)
			end)
			helpers.it("retains a refused inverse until the next admitted attempt", function()
				local options = { action = "save", assign = "false", refuse_restore = true }
				with_provider(kind, options, function(fixture, _, state)
					helpers.assert_eq(fixture.action_receipt, false)
					helpers.assert_eq(fixture.repeat_action(), false)
					helpers.assert_eq(fixture.saves, 0)
					options.refuse_restore, options.assign = false, nil
					helpers.assert_true(fixture.repeat_action())
					helpers.assert_eq(fixture.action, "save")
					helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "save")
					helpers.assert_eq(fixture.saves, 1)
				end)
			end)
			helpers.it("retains failed compensation after preference refusal", function()
				local options = { action = "save", save = "false", refuse_restore = true }
				with_provider(kind, options, function(fixture, _, state)
					helpers.assert_eq(fixture.action_receipt, false)
					helpers.assert_eq(fixture.repeat_action(), false)
					helpers.assert_eq(fixture.saves, 1, "no new write while recovery is pending")
					options.refuse_restore, options.save = false, nil
					helpers.assert_true(fixture.repeat_action())
					helpers.assert_eq(fixture.action, "save")
					helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "save")
					helpers.assert_eq(fixture.saves, 2)
				end)
			end)
		end
		if kind ~= "script" then
			helpers.it("keeps the picker open when its parameter handoff is refused", function()
				with_provider(kind, {}, function(fixture, pick)
					local deferred = require("core.timing.engine.deferred_work")
					local previous = deferred.after
					deferred.after = function() return false end
					local ok, result = pcall(pick)
					deferred.after = previous
					helpers.assert_true(ok)
					helpers.assert_eq(result, false)
					helpers.assert_eq(fixture.action, "none")
				end)
			end)
		end
		for _, stage in ipairs({ "parameter", "assign", "save" }) do
			for _, mode in ipairs({ "false", "nil", "throw" }) do
				helpers.it("restores both owners after " .. stage .. " " .. mode, function()
					with_provider(kind, { [stage] = mode }, function(fixture, pick, state)
						pick()
						helpers.assert_eq(fixture.action, "none")
						helpers.assert_eq(fixture.canonical_action, "none")
						helpers.assert_eq(fixture.parameters, { retained = "unrelated" })
						helpers.assert_eq(fixture.canonical_parameters, { retained = "unrelated" })
						helpers.assert_eq(fixture.updates, 0)
						helpers.assert_true(fixture.errors > 0, "refusal must be diagnosed")
						if kind == "script" then helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "none") end
					end)
				end)
			end
		end
		helpers.it("preserves both owners when the parameter prompt is cancelled", function()
			with_provider(kind, { cancel = true }, function(fixture, pick)
				pick()
				helpers.assert_eq(fixture.action, "none")
				helpers.assert_eq(fixture.canonical_action, "none")
				helpers.assert_eq(fixture.parameters, { retained = "unrelated" })
				helpers.assert_eq(fixture.canonical_parameters, { retained = "unrelated" })
				helpers.assert_eq(fixture.sets, 0)
				helpers.assert_eq(fixture.saves, 0)
				helpers.assert_eq(fixture.updates, 0)
			end)
		end)
		helpers.it("publishes parameter and assignment together", function()
			with_provider(kind, {}, function(fixture, pick)
				pick()
				helpers.assert_eq(fixture.action, "run_program", fixture.transaction_error or fixture.last_error)
				helpers.assert_eq(fixture.canonical_action, "run_program")
				helpers.assert_eq(fixture.canonical_parameters, { retained = "unrelated", [binding .. "__run_program"] = SCALAR })
				helpers.assert_eq(fixture.saves, 1)
				helpers.assert_eq(fixture.updates, 1)
			end)
		end)
	end)
end

helpers.describe("program tap reconciliation transaction", function()
	for _, mode in ipairs({ "false", "nil", "throw" }) do
		helpers.it("restores both owners after native reconciliation " .. mode, function()
			with_provider("tap", { reconcile = mode }, function(fixture, pick)
				pick()
				helpers.assert_eq(fixture.action, "none")
				helpers.assert_eq(fixture.canonical_action, "none")
				helpers.assert_eq(fixture.parameters, { retained = "unrelated" })
				helpers.assert_eq(fixture.saves, 0)
				helpers.assert_eq(fixture.updates, 0)
			end)
		end)
	end
end)

helpers.describe("actual program picker admission readiness", function()
	for _, mode in ipairs({ "false", "nil", "throw" }) do
		helpers.it("discloses unavailable ownership after a " .. mode .. " readiness receipt", function()
			with_provider("keyboard", { readiness = mode, unavailable = true }, function(fixture)
				helpers.assert_eq(fixture.sets, 0)
				helpers.assert_eq(fixture.saves, 0)
			end)
		end)
	end
end)

helpers.describe("script program native assignment ownership", function()
	helpers.it("preserves a native slot that disagrees with its menu state", function()
		with_provider("script", { foreign_native = "copy" }, function(fixture, _, state)
			helpers.assert_eq(fixture.action, "copy")
			helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "none")
			helpers.assert_eq(fixture.parameters, { retained = "unrelated" })
			helpers.assert_eq(fixture.sets, 0)
			helpers.assert_eq(fixture.saves, 0)
			helpers.assert_eq(fixture.updates, 0)
		end)
	end)
end)

helpers.describe("program fixture final publication admission", function()
	for _, mode in ipairs({ "false", "nil", "table", "throw" }) do
		helpers.it("keeps the exact source after final admission " .. mode, function()
			with_provider("script", {}, function()
				local port = package.loaded["core.fs.adapters.file_system"]
				local before, status = port.read_with_status("config")
				local called = 0
				local result = port.write_if_unchanged_admitted("config", "candidate", { status = status, content = before }, nil,
					function()
						called = called + 1
						if mode == "throw" then error("private admission refusal") end
						if mode == "table" then return {} end
						if mode == "nil" then return nil end
						return false
					end)
				helpers.assert_eq(result, false)
				helpers.assert_eq(called, 1)
				helpers.assert_eq(port.read_with_status("config"), before)
			end)
		end)
	end
	helpers.it("refuses a genuine external write even when the caller mutates its expected source", function()
		with_provider("script", {}, function()
			local port = package.loaded["core.fs.adapters.file_system"]
			local before, status = port.read_with_status("config")
			local expected, external_ack = { status = status, content = before }, nil
			local result = port.write_if_unchanged_admitted("config", "candidate", expected, nil, function()
				external_ack = port.write_if_unchanged("config", "external-successor", expected)
				expected.content = "external-successor"
				return true
			end)
			helpers.assert_eq(external_ack, true)
			helpers.assert_eq(result, false)
			helpers.assert_eq(port.read_with_status("config"), "external-successor")
		end)
	end)
end)

for _, kind in ipairs({ "keyboard", "tap", "script" }) do
	helpers.describe("reserved program refusal through actual " .. kind .. " provider", function()
		helpers.it("preserves every original assignment and parameter before publication", function()
			with_provider(kind, { scalar = '{"version":1,"executable":"/usr/bin/shortcuts","arguments":["run","11111111-1111-1111-1111-111111111111"]}' }, function(fixture, pick, state)
				pick()
				helpers.assert_eq(fixture.action, "none")
				helpers.assert_eq(fixture.canonical_action, "none")
				helpers.assert_eq(fixture.parameters, { retained = "unrelated" })
				helpers.assert_eq(fixture.canonical_parameters, { retained = "unrelated" })
				helpers.assert_eq(fixture.sets, 0)
				helpers.assert_eq(fixture.saves, 0)
				helpers.assert_eq(fixture.updates, 0)
				helpers.assert_eq(fixture.warning, "platform_reason.program_runner_unavailable")
				if kind == "script" then helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "none") end
			end)
		end)
	end)
end


for _, kind in ipairs({ "keyboard", "tap", "script" }) do
	local binding = kind == "keyboard" and "keyboard__primary_1" or kind == "tap" and "tap_key__number_row_left" or "script__script_altgr_enter"
	helpers.describe("non-program transaction through actual " .. kind .. " provider", function()
		for _, stage in ipairs({ "parameter", "assign", "save" }) do
			for _, mode in ipairs({ "false", "nil", "throw" }) do
				helpers.it("(action-parameter-atomicity) " .. kind .. " preserves both owners after " .. stage .. " " .. mode, function()
					with_provider(kind, { action = "open_url", scalar = "https://example.com", [stage] = mode }, function(fixture, pick, state)
						pick()
						helpers.assert_eq(fixture.action, "none")
						helpers.assert_eq(fixture.canonical_action, "none")
						helpers.assert_eq(fixture.parameters, { retained = "unrelated" })
						helpers.assert_eq(fixture.canonical_parameters, { retained = "unrelated" })
						helpers.assert_eq(fixture.updates, 0)
						if kind == "script" then helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "none") end
					end)
				end)
			end
		end
		helpers.it("(action-parameter-atomicity) " .. kind .. " publishes parameter and assignment exactly once", function()
			with_provider(kind, { action = "open_url", scalar = "https://example.com" }, function(fixture, pick, state)
				pick()
				helpers.assert_eq(fixture.action, "open_url", fixture.transaction_error or fixture.last_error)
				helpers.assert_eq(fixture.canonical_action, "open_url")
				helpers.assert_eq(fixture.parameters, { retained = "unrelated", [binding .. "__open_url"] = "https://example.com" })
				helpers.assert_eq(fixture.canonical_parameters, fixture.parameters)
				helpers.assert_eq(fixture.saves, 1, "the transaction must not run a second ordinary save")
				helpers.assert_eq(fixture.updates, 1)
				if kind == "script" then helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "open_url") end
			end)
		end)
	end)
end


helpers.describe("script prompt cancellation preserves the predecessor binding", function()
	helpers.it("(script-prompt-cancel-predecessor) declined prompt keeps the actual existing native slot", function()
		with_provider("script", { cancel = true, foreign_native = "copy" }, function(fixture, pick, state)
			pick()
			helpers.assert_eq(fixture.action, "copy", "cancellation cannot replace the retained native binding")
			helpers.assert_eq(state.script_control_shortcuts.script_altgr_enter, "none", "the prior independent menu value stays unchanged")
			helpers.assert_eq(fixture.canonical_action, "none")
			helpers.assert_eq(fixture.parameters, { retained = "unrelated" })
			helpers.assert_eq(fixture.canonical_parameters, { retained = "unrelated" })
			helpers.assert_eq(fixture.sets, 0, "a cancelled prompt never enters assignment mutation")
			helpers.assert_eq(fixture.saves, 0)
			helpers.assert_eq(fixture.updates, 0)
		end)
	end)
end)
