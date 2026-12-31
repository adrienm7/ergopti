--- tests/unit/hotstrings/engine/expander/owners/test_owner_log_tags.lua

--- ==============================================================================
--- MODULE: Small Owners, Their Log Lines
--- DESCRIPTION:
--- A field report is read by the module tag of each log line, and a selftest
--- publication keeps the reason of its first refused key.
--- ==============================================================================

local helpers = require("tests.helpers")

local function with_logged(modules, callback)
	local lines = {}
	local scope = { "core.logger.engine.logger" }
	for _, name in ipairs(modules) do scope[#scope + 1] = name end
	helpers.with_fresh_modules(scope, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(tag, format, ...) lines[#lines + 1] = { level, tag, format:format(...) } end
		end })
		callback(lines)
	end)
end

helpers.describe("small owners: the tag of their log lines", function()
	helpers.it("tags a delay that could not be armed", function()
		with_logged({ "hotstrings.engine.catalogue.typed_word_owner", "core.events.timer_scheduler",
			"hotstrings.engine.catalogue.typed_word" }, function(lines)
			local options
			package.loaded["core.events.timer_scheduler"] = { after = function() return {}, false end }
			package.loaded["hotstrings.engine.catalogue.typed_word"] = {
				new = function(given) options = given; return {} end,
			}
			require("hotstrings.engine.catalogue.typed_word_owner").attach({})
			options.after(1, function() end)
			helpers.assert_eq({ lines[1][1], lines[1][2] }, { "error", "hotstrings.catalogue.typed_word" })
		end)
	end)

	helpers.it("tags a refused capture and a refused erase", function()
		with_logged({ "hotstrings.engine.expander.game_chat_capture",
			"hotstrings.engine.expander.typed_text_erase" }, function(lines)
			local nothing = function() end
			local ports = {}
			for _, name in ipairs({ "front_window", "hint", "select_region", "capture_window", "match",
				"matcher_options", "reference_path", "ensure_dir", "copy", "remove", "save" }) do
				ports[name] = nothing
			end
			ports.front_app = nothing
			require("hotstrings.engine.expander.game_chat_capture").run(ports, "com.example.game", nothing)
			local erase = require("hotstrings.engine.expander.typed_text_erase").new({ buffer = "" }, nothing, nothing)
			helpers.assert_eq(erase("abc", "", "", 0, 1), false)
			helpers.assert_eq({ lines[1][2], lines[2][2] },
				{ "keymap.game_chat_capture", "keymap.typed_text_erase" })
		end)
	end)

	helpers.it("keeps a publication's first refusal and logs it under the gate", function()
		with_logged({ "hotstrings.engine.expander.selftest_gate", "platform.input.synthetic_input",
			"diagnostics.engine.field_run.selftest" }, function(lines)
			local deferred = {}
			package.loaded["platform.input.synthetic_input"] = { defer_after_callback = function(label, fn)
				deferred[#deferred + 1] = { label, fn }
				return true
			end }
			local Publisher = require("diagnostics.engine.field_run.selftest")
			local Gate = require("hotstrings.engine.expander.selftest_gate")
			Gate._ports = { field_run_running = function() return true end,
				focused_own_window_id = function() return 1 end }
			local generation = Publisher.publish(2)
			Gate.admits({ duplicate = false })
			Gate.admits({ duplicate = true })
			helpers.assert_eq(Gate.refusal(generation), "other_window")
			helpers.assert_eq(deferred[1][1], "keymap selftest refusal")
			deferred[1][2]()
			local last = lines[#lines]
			helpers.assert_eq({ last[1], last[2] }, { "warn", "keymap.selftest_gate" })
		end)
	end)
end)
