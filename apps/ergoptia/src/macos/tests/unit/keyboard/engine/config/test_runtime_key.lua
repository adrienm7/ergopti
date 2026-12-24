--- tests/unit/keyboard/engine/config/test_runtime_key.lua

--- ==============================================================================
--- MODULE: Retired Karabiner Runtime Key, Hidden Close Consent
--- DESCRIPTION:
--- `[karabiner] runtime` of tap_hold.toml chose between Ergopti's own Karabiner
--- runtime and the user's Karabiner-Elements until the shared mode was removed
--- (ADR 011). A file that still holds it loads normally whatever its value: the
--- key is named once, decides nothing and stays in the file. The hidden
--- `close_other_instances` beside it is still read and still strict.
---
--- ROOT CAUSE ENCODED: users wrote `runtime = "shared"` by hand. Refusing the
--- retired value, or a third one, would refuse their whole tap_hold.toml and
--- every tap-hold with it.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Builds a log method that keeps its formatted lines.
--- @param lines table List the lines are appended to.
--- @return function method
local function recorder(lines)
	return function(_, template, ...) lines[#lines + 1] = string.format(template, ...) end
end

--- Runs a body over a private config file.
--- @param source string TOML source.
--- @param body function Receives { config, path, load, read, errors, warnings }.
local function with_file(source, body)
	helpers.with_stub_scope({ "keyboard.engine.runtime.config", "tap_hold.engine.file", "core.fs.adapters.file_system", "core.logger.engine.logger", "core.logger.engine.shim",
		"core.text.engine.toml_codec", "core.text.engine.toml.codec" }, function()
		local errors, warnings = {}, {}
		local logger = helpers.make_logger_stub()
		logger.error, logger.warn = recorder(errors), recorder(warnings)
		package.loaded["core.logger.engine.logger"], package.loaded["core.logger.engine.shim"] = logger, logger
		require("settings.engine.migration.outdated").reset_for_tests()
		local config = helpers.load_with_stubs("keyboard.engine.runtime.config")
		local path = os.tmpname()
		local file = assert(io.open(path, "wb")); assert(file:write(source)); assert(file:close())
		local function read()
			local handle = assert(io.open(path, "rb")); local text = assert(handle:read("*a")); assert(handle:close())
			return text
		end
		-- The portable writer: publication atomicity is the filesystem adapter's own tested concern.
		local files = require("core.fs.adapters.file_system")
		local function publish(destination, content)
			local handle = assert(io.open(destination, "wb")); assert(handle:write(content)); assert(handle:close())
			return true
		end
		files.write_if_unchanged = function(destination, content) return publish(destination, content) end
		files.write = publish
		local ok, err = pcall(body, { config = config, path = path, errors = errors, warnings = warnings, read = read,
			load = function() return config.load_user_config({ { id = "tab" } }, {}, path) end })
		os.remove(path); os.remove(path .. ".tmp")
		if not ok then error(err, 0) end
	end)
end

helpers.describe("retired [karabiner] runtime key (retired-shared-runtime)", function()
	for _, literal in ipairs({ '"shared"', '"owned"', '"ownd"', "true", "1", '["owned"]' }) do
		helpers.it("loads a file holding runtime = " .. literal .. ", names it once and obeys nothing", function()
			local source = "[karabiner]\nintegration_enabled = false\nclose_other_instances = false\nruntime = "
				.. literal .. "\n"
			with_file(source, function(f)
				local state, status = f.load()
				helpers.assert_eq(status, "ok")
				helpers.assert_nil(state.runtime, "no setting carries a runtime any more")
				helpers.assert_eq({ state.enabled, state.close_other_instances }, { false, false },
					"the settings beside the retired key still apply")
				helpers.assert_eq(f.errors, {})
				helpers.assert_eq(#f.warnings, 1)
				helpers.assert_contains(f.warnings[1], "'karabiner.runtime' in '" .. f.path .. "'")
				f.load()
				helpers.assert_eq(#f.warnings, 1, "a second read does not repeat it")
				helpers.assert_eq(f.read(), source, "reading is not a cleanup")
			end)
		end)
	end

	helpers.it("keeps the user's retired key across an ordinary save", function()
		with_file('[karabiner]\nruntime = "shared"\n', function(f)
			local state = f.load()
			state.tap_hold_config.tab = { tap = "copy", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_contains(f.read(), 'runtime = "shared"')
			helpers.assert_eq(f.load().tap_hold_config.tab, { tap = "copy", hold = "none" })
		end)
	end)

	helpers.it("writes no runtime key and warns of none for a file that holds none", function()
		with_file("[tap_hold]\nenabled = true\n", function(f)
			local state = f.load()
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_nil(f.read():find("runtime", 1, true))
			for _, warning in ipairs(f.warnings) do
				helpers.assert_nil(warning:find("runtime", 1, true), warning)
			end
		end)
	end)
end)

helpers.describe("hidden [karabiner] close_other_instances key", function()
	helpers.it("defaults to the decided consent when absent", function()
		with_file("[karabiner]\nintegration_enabled = true\n", function(f)
			helpers.assert_eq(f.load().close_other_instances, true)
		end)
		with_file("[tap_hold]\nenabled = true\n", function(f)
			helpers.assert_eq(f.load().close_other_instances, true)
		end)
	end)

	helpers.it("reads an explicit refusal of the consent", function()
		with_file("[karabiner]\nclose_other_instances = false\n", function(f)
			helpers.assert_eq(f.load().close_other_instances, false)
		end)
	end)

	helpers.it("refuses a value that is not a boolean instead of guessing the consent", function()
		for _, literal in ipairs({ '"no"', "0", "1", '"false"' }) do
			with_file("[karabiner]\nclose_other_instances = " .. literal .. "\n", function(f)
				local state, status = f.load()
				helpers.assert_nil(state)
				helpers.assert_eq(status, "error")
				helpers.assert_contains(f.errors[1], "close_other_instances")
			end)
		end
	end)

	helpers.it("keeps a hand-written refusal across an ordinary save", function()
		with_file("[karabiner]\nclose_other_instances = false\n", function(f)
			local state = f.load()
			state.tap_hold_config.tab = { tap = "copy", hold = "none" }
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_contains(f.read(), "close_other_instances = false")
		end)
	end)

	helpers.it("writes the consent the menu changes, and writes nothing while it is the default", function()
		with_file("[karabiner]\nintegration_enabled = true\n", function(f)
			local state = f.load()
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_eq(f.read():find("close_other_instances", 1, true), nil)
			state.close_other_instances = false
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_contains(f.read(), "close_other_instances = false")
			helpers.assert_eq(f.load().close_other_instances, false)
			state.close_other_instances = true
			helpers.assert_true(f.config.save_user_config(state, f.path))
			helpers.assert_contains(f.read(), "close_other_instances = true")
			helpers.assert_eq(f.load().close_other_instances, true)
		end)
	end)
end)
