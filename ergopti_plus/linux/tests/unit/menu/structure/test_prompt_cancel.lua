--- tests/unit/menu/structure/test_prompt_cancel.lua
---
--- ==============================================================================
--- MODULE: Menu Prompt Cancel Regression Guard (Linux driver)
--- DESCRIPTION:
--- A zenity Cancel treated as an empty answer on LuaJIT.
---
--- ROOT CAUSE ENCODED:
--- A native Cancel must remain nil rather than an accepted empty string. Real
--- LuaJIT pipe close acknowledgements can be true despite a non-zero child exit;
--- core/ui/ui/text_prompt.lua delegates that distinction to the checked shell owner.
--- This integration test retains the real rendered tap-hold delay callback:
--- cancellation never writes, while a confirmed 300 ms answer writes 0.3 s.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Calls the writer records while a scenario runs. Reset before each click.
local writer_calls = {}

--- Installs a fake tap-hold writer through the package cache and returns the
--- previous entry for unconditional restore. The menu requires the module at
--- build time, so the click reaches this spy instead of the filesystem.
--- @return any Previous package.loaded entry (possibly nil).
local function install_fake_writer()
	local previous = package.loaded["platform.remap.tap_hold_writer"]
	package.loaded["platform.remap.tap_hold_writer"] = {
		set_threshold = function(key_id, seconds, guard)
			if guard ~= nil then
				assert(type(guard) == "function", "deferred editor guard")
				assert(guard() == true, "the confirmed editor remains current")
			end
			writer_calls[#writer_calls + 1] = { key_id, seconds }
			return true
		end,
	}
	return previous
end

--- Runs fn with native dialog boundaries recording stdout and child exit status.
--- The public text prompt uses the checked shell authority; other dialog callers
--- keep their pipe seam. Both authorities are restored even on failure.
--- @param read_body string Dialog stdout.
--- @param close_status number Exit status number.
--- @param fn function Body to run inside the sandbox.
--- @return table Commands handed to io.popen.
local function with_zenity(read_body, close_status, fn)
	local real_popen = io.popen
	local shell = require("core.process.adapters.shell_runner")
	local real_checked = shell.exec_checked
	local commands = {}
	shell.exec_checked = function(command)
		if not command:find("dialog_host.lua' --entry", 1, true) then return real_checked(command) end
		commands[#commands + 1] = command
		return close_status == 0, read_body, close_status == 0 and nil or "command exited with status " .. close_status
	end
	-- The tray's prompts are asynchronous (text_prompt.ask_async): the entry
	-- dialog is a child the loop watches, answered here as it exits.
	local real_async = shell.run_async
	shell.run_async = function(interpreter, args, options, on_done)
		if args[2] ~= "--entry" then return real_async(interpreter, args, options, on_done) end
		commands[#commands + 1] = table.concat(args, " ")
		on_done({ ok = close_status == 0, stdout = read_body, code = close_status,
			error = close_status == 0 and nil or "command exited with status " .. close_status })
		return {}
	end
	io.popen = function(cmd)
		commands[#commands + 1] = tostring(cmd)
		return {
			read = function() return read_body end,
			lines = function()
				return function() return nil end
			end,
			close = function() return close_status end,
		}
	end
	-- Probing the leaf rows also clicks rows that tell a refusal in an error
	-- dialog: it is recorded and acknowledged, never shown.
	local real_execute = os.execute
	os.execute = function(command)
		if type(command) ~= "string" or not command:find("dialog_host.lua", 1, true) then return real_execute(command) end
		commands[#commands + 1] = command
		return 0
	end
	local ok, err = pcall(fn)
	io.popen = real_popen
	os.execute = real_execute
	shell.exec_checked = real_checked
	shell.run_async = real_async
	if not ok then error(err, 0) end
	return commands
end

--- Rendered-row children across the shapes the manifest renderer emits.
local function children_of(row)
	if type(row.menu) == "table" then return row.menu end
	if type(row.items) == "table" then return row.items end
	if type(row.submenu) == "table" then return row.submenu end
	return nil
end

--- Rendered-row callback across the shapes the manifest renderer emits.
local function callback_of(row)
	if type(row.fn) == "function" then return row.fn end
	if type(row.action) == "function" then return row.action end
	return nil
end

--- Finds the delay row's callback: the leaf of a per-key submenu, one level
--- down, whose click shells out to `zenity --entry`. The row that shows the
--- key's delay is itself the command (no nested delay submenu).
--- @param mb table The loaded menu builder.
--- @param manager table An initialised tap-hold manager.
--- @return function|nil
local function find_delay_row(mb, manager)
	local items = mb.build({ _version = "test", on_quit = function() end, tap_holds = manager,
		is_paused = function() return false end })
	local title = require("core.i18n.engine.i18n").get("menu.tapholds.title")
	local section = nil
	for _, item in ipairs(items) do
		if item.title == title then section = item end
	end
	helpers.assert_true(section ~= nil, "Tap-Holds section present in menu")
	for _, key_row in ipairs(children_of(section) or {}) do
		for _, row in ipairs(children_of(key_row) or {}) do
			local cb = callback_of(row)
			if cb and children_of(row) == nil then
				local commands = with_zenity("", 1, function() pcall(cb) end)
				for _, cmd in ipairs(commands) do
					if cmd:find("dialog_host.lua", 1, true) and cmd:find("--entry", 1, true) then return cb end
				end
			end
		end
	end
	return nil
end

--- The user file the last manager() wrote, removed after its test.
local last_user_path

--- A tap-hold manager on the shared defaults.
local function manager()
	local Manager = helpers.load_module("platform.remap.tap_hold_manager")
	local user_path = os.tmpname()
	last_user_path = user_path
	-- Tap-holds on over the shared defaults: with no file the category reads
	-- off, and an off category greys every row of its submenu (category-off rule).
	local file = assert(io.open(user_path, "wb"))
	assert(file:write("[tap_hold]\ninherit_defaults = true\n"))
	assert(file:close())
	-- The switch is a config.toml row beside the file.
	file = assert(io.open(user_path .. ".config.toml", "wb"))
	assert(file:write("[tap_holds]\nenabled = true\n"))
	assert(file:close())
	Manager.init({
		keyboard_hook = { set_remapper = function() end, key_text = function() return nil end,
			held_modifiers = function() return {} end,
			held_text_modifier_codes = function() return {} end,
			held_shortcut_modifier_codes = function() return {} end },
		execute_action = function() end,
		on_text_injected = function() end,
		action_names = function() return {} end,
		defaults_path = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml"),
		user_path = user_path,
		config_path = user_path .. ".config.toml",
	})
	return Manager
end

helpers.describe("menu_builder: zenity Cancel changes nothing (prompt-cancel)", function()

	helpers.it("prompt-cancel: cancelling the tap-hold delay prompt keeps the writer untouched", function()
		local previous = install_fake_writer()
		local th = manager()
		local ok, err = pcall(function()
			-- The builder captures TextPrompt at load time. Earlier adapter tests
			-- reload Shell, so bind this public owner to the current authority.
			helpers.load_module("core.ui.ui.text_prompt")
			local mb = helpers.load_module("menu.ui.builder.builder")
			local delay = find_delay_row(mb, th)
			helpers.assert_true(delay ~= nil,
				"a delay row shelling out to zenity --entry must exist — "
					.. "without it this test proves nothing")
			-- The checked authority reports the real native exit-one cancellation.
			writer_calls = {}
			with_zenity("", 1, function() pcall(delay) end)
			helpers.assert_eq(#writer_calls, 0,
				"Cancel is not an empty answer — it must change nothing")
		end)
		th._reset_for_test()
		os.remove(last_user_path); os.remove(last_user_path .. ".config.toml")
		package.loaded["platform.remap.tap_hold_writer"] = previous
		if not ok then error(err, 0) end
	end)

	helpers.it("prompt-cancel: a confirmed delay is written in seconds", function()
		local previous = install_fake_writer()
		local th = manager()
		local ok, err = pcall(function()
			-- The builder captures TextPrompt at load time. Earlier adapter tests
			-- reload Shell, so bind this public owner to the current authority.
			helpers.load_module("core.ui.ui.text_prompt")
			local mb = helpers.load_module("menu.ui.builder.builder")
			local delay = find_delay_row(mb, th)
			helpers.assert_true(delay ~= nil, "a delay row must exist")
			writer_calls = {}
			with_zenity("300\n", 0, function() pcall(delay) end)
			helpers.assert_eq(#writer_calls, 1, "one write for one confirmed answer")
			helpers.assert_eq(writer_calls[1][2], 0.3, "300 ms is 0.3 s in the file")
		end)
		th._reset_for_test()
		os.remove(last_user_path); os.remove(last_user_path .. ".config.toml")
		package.loaded["platform.remap.tap_hold_writer"] = previous
		if not ok then error(err, 0) end
	end)

end)
