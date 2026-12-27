--- tests/unit/shortcuts/caps_word/test_auto_off_writes.lua

--- ==============================================================================
--- MODULE: What The CapsWord Menu Writes
--- DESCRIPTION:
--- Each row of the CapsWord submenu writes one leaf of config.toml, applies it
--- at once and tells the running session. A refused change writes nothing,
--- leaves the values in force and says why in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Config = require("tests.unit.shortcuts.caps_word.auto_off_config")

--- Asserts that a change was refused with one log line and no effect.
local function assert_refused(case, change, level, message)
	local text, settings, lines = case.text(), case.auto_off.settings(), #case[level]
	helpers.assert_eq(change(case.auto_off), false, message)
	helpers.assert_eq(case.text(), text, message .. ": the file is as it was")
	helpers.assert_eq(case.auto_off.settings(), settings, message .. ": the values in force are as they were")
	helpers.assert_eq(#case[level], lines + 1, message .. ": said once")
	helpers.assert_eq(case[level][lines + 1], { Config.LOG, message })
end

--- The last line the settings themselves logged.
local function last_info(case)
	local line
	for _, entry in ipairs(case.info) do if entry[1] == Config.LOG then line = entry[2] end end
	return line
end

helpers.describe("CapsWord menu writes", function()
	helpers.it("switches every pointer kind and key kind off, and back to its default", function()
		Config.with(nil, function(case)
			local groups = { { case.auto_off.pointer_kinds(), "set_pointer", "pointer", "pointer" },
				{ case.auto_off.key_kinds(), "set_key_kind", "key_kinds", "keys" } }
			for _, group in ipairs(groups) do
				for _, kind in ipairs(group[1]) do
					local default = case.auto_off.settings()[group[3]][kind]
					for _, wanted in ipairs({ not default, default }) do
						helpers.assert_eq(case.auto_off[group[2]](kind, wanted), true, kind)
						helpers.assert_eq(case.auto_off.settings()[group[3]][kind], wanted, kind .. " applies at once")
						helpers.assert_eq(last_info(case), "shortcuts.caps_word." .. group[4] .. "." .. kind .. " set to " .. tostring(wanted) .. ".")
						local stored = (case.stored()[group[4]] or {})[kind]
						if wanted == default then helpers.assert_eq(stored, nil, kind .. ": a default is not written")
						else helpers.assert_eq(stored, wanted, kind .. " is written") end
						helpers.assert_eq(case.reread()[group[3]][kind], wanted, kind .. " is kept for the next session")
					end
				end
			end
			helpers.assert_eq(#case.warn + #case.error, 0)
		end)
	end)
	helpers.it("sets the delay, and zero for never", function()
		Config.with(nil, function(case)
			for _, seconds in ipairs({ 3, 0.5, 0 }) do
				helpers.assert_eq(case.auto_off.set_idle_timeout_seconds(seconds), true)
				helpers.assert_eq(case.auto_off.settings().idle_timeout_seconds, seconds)
				helpers.assert_eq(case.stored().idle_timeout_seconds, seconds)
				helpers.assert_eq(last_info(case), "shortcuts.caps_word.idle_timeout_seconds set to " .. tostring(seconds) .. ".")
			end
			helpers.assert_eq(case.auto_off.policy().idle_ms, nil)
		end)
	end)
	helpers.it("checks and unchecks delimiters, keeping what this build does not know", function()
		Config.with({ source = '[shortcuts.caps_word]\nterminators = ["tab", "odd", "later"]\n' }, function(case)
			helpers.assert_eq(case.auto_off.set_terminator("comma", true), true)
			helpers.assert_eq(case.auto_off.settings().terminators, { "tab", "comma" })
			helpers.assert_eq(case.stored().terminators, { "tab", "comma", "odd", "later" })
			helpers.assert_eq(last_info(case), "shortcuts.caps_word.terminators set to tab, comma, odd, later.")
			helpers.assert_eq(case.auto_off.set_terminator("tab", false), true)
			helpers.assert_eq(case.stored().terminators, { "comma", "odd", "later" })
		end)
		Config.with(nil, function(case)
			helpers.assert_eq(case.auto_off.set_terminator("space", false), true)
			helpers.assert_eq(case.stored().terminators, { "nbsp", "nnbsp", "tab", "enter", "comma", "semicolon", "period" })
			helpers.assert_eq(case.auto_off.set_terminator("space", true), true)
			helpers.assert_eq(case.stored().terminators, nil, "the default list is not written")
		end)
	end)
	helpers.it("tells the running session the policy it just wrote", function()
		local told = {}
		local manager = { caps_word_policy_published = function(policy) told[#told + 1] = policy end }
		Config.with({ manager = manager }, function(case)
			helpers.assert_eq(case.auto_off.set_idle_timeout_seconds(3), true)
			helpers.assert_eq(#told, 1)
			helpers.assert_eq(told[1].idle_ms, 3000)
			helpers.assert_true(told[1] == case.auto_off.policy())
			helpers.assert_eq(case.auto_off.set_pointer("wheel", true), false)
			helpers.assert_eq(#told, 1, "a refused change is not told")
		end)
	end)
	helpers.it("writes without a running session to tell", function()
		for label, manager in pairs({ ["no manager"] = false, ["a manager that takes no policy"] = {},
			["a manager with a value there"] = { caps_word_policy_published = true, configuration_admitted = false } }) do
			Config.with(nil, function(case)
				package.loaded[Config.MANAGER] = manager
				helpers.assert_eq(case.auto_off.set_idle_timeout_seconds(3), true, label)
				helpers.assert_eq(case.auto_off.settings().idle_timeout_seconds, 3, label)
			end)
		end
	end)
end)




helpers.describe("CapsWord menu refusals", function()
	helpers.it("refuses values of another kind", function()
		Config.with(nil, function(case)
			assert_refused(case, function(m) return m.set_idle_timeout_seconds(-1) end, "warn", "Invalid CapsWord delay '-1' refused.")
			assert_refused(case, function(m) return m.set_idle_timeout_seconds("3") end, "warn", "Invalid CapsWord delay '3' refused.")
			assert_refused(case, function(m) return m.set_pointer("wheel", true) end, "warn", "CapsWord pointer change 'wheel' = 'true' refused.")
			assert_refused(case, function(m) return m.set_pointer("gesture", "no") end, "warn", "CapsWord pointer change 'gesture' = 'no' refused.")
			assert_refused(case, function(m) return m.set_pointer("gesture") end, "warn", "CapsWord pointer change 'gesture' = 'nil' refused.")
			assert_refused(case, function(m) return m.set_key_kind("letters", true) end, "warn", "CapsWord key change 'letters' = 'true' refused.")
			assert_refused(case, function(m) return m.set_key_kind("shortcut", 1) end, "warn", "CapsWord key change 'shortcut' = '1' refused.")
			assert_refused(case, function(m) return m.set_key_kind("shortcut") end, "warn", "CapsWord key change 'shortcut' = 'nil' refused.")
			assert_refused(case, function(m) return m.set_terminator("odd", true) end, "error",
				"CapsWord auto-off change was not persisted: unknown_terminator.")
		end)
	end)
	helpers.it("never replaces a delimiter setting it cannot read", function()
		for source, reason in pairs({
			["shortcuts = 1\n"] = "invalid shortcuts section",
			["[shortcuts]\ncaps_word = 1\n"] = "invalid CapsWord section",
			['[shortcuts.caps_word]\nterminators = "space"\n'] = "invalid delimiter list",
			["[shortcuts.caps_word]\nterminators = {}\n"] = "invalid delimiter list",
			["[shortcuts.caps_word.terminators]\nspace = true\n"] = "invalid delimiter list",
			['[shortcuts.caps_word]\nterminators = ["space", 42]\n'] = "invalid delimiter entry",
			['[shortcuts.caps_word]\nterminators = [true, "space"]\n'] = "invalid delimiter entry",
		}) do
			Config.with({ source = source }, function(case)
				assert_refused(case, function(m) return m.set_terminator("space", false) end, "error",
					"CapsWord auto-off change was not persisted: " .. reason .. ".")
			end)
		end
	end)
end)




helpers.describe("CapsWord menu writes that fail", function()
	helpers.it("waits for the shortcuts scope that is writing", function()
		for _, admitted in ipairs({ false, "yes" }) do
			Config.with({ manager = { configuration_admitted = function() return admitted end } }, function(case)
				for _, change in ipairs({ function(m) return m.set_pointer("gesture", false) end,
					function(m) return m.set_terminator("space", false) end }) do
					assert_refused(case, change, "error", "CapsWord auto-off change refused: a shortcut configuration scope is still pending.")
				end
			end)
		end
		Config.with({ manager = { configuration_admitted = function() return true end } }, function(case)
			helpers.assert_eq(case.auto_off.set_pointer("gesture", false), true)
		end)
	end)
	helpers.it("reports a file that cannot be read or written, and keeps the values in force", function()
		Config.with({ source = "[shortcuts.caps_word]\nidle_timeout_seconds = 3\n" }, function(case)
			case.auto_off.settings()
			case.rewrite("[broken")
			helpers.assert_eq(case.auto_off.set_pointer("gesture", false), false)
			helpers.assert_eq(case.text(), "[broken")
			helpers.assert_eq(case.auto_off.settings().pointer.gesture, true)
			helpers.assert_true(case.error[1][2]:find("^CapsWord auto%-off change was not persisted: .*CapsWord configuration is malformed%.$") ~= nil,
				case.error[1][2])
		end)
		local Writer = require("core.text.engine.toml_codec.writer")
		local write = Writer.batch_write
		Config.with(nil, function(case)
			Writer.batch_write = function() return false, "disk full" end
			local ok, problem = pcall(assert_refused, case, function(m) return m.set_pointer("gesture", false) end, "error",
				"CapsWord auto-off change was not persisted: disk full.")
			Writer.batch_write = function() return "yes" end
			local vague, vague_problem = pcall(assert_refused, case, function(m) return m.set_pointer("gesture", false) end, "error",
				"CapsWord auto-off change was not persisted: yes.")
			Writer.batch_write = write
			helpers.assert_true(ok, tostring(problem))
			helpers.assert_true(vague, tostring(vague_problem))
		end)
	end)
	helpers.it("does not overwrite a hand edit made during the write", function()
		local Writer = require("core.text.engine.toml_codec.writer")
		local write = Writer.batch_write
		Config.with({ source = "[shortcuts.caps_word]\nidle_timeout_seconds = 3\n" }, function(case)
			local edited = "[shortcuts.caps_word]\nidle_timeout_seconds = 5\n"
			Writer.batch_write = function(...)
				case.rewrite(edited)
				return write(...)
			end
			local called, committed = pcall(case.auto_off.set_pointer, "gesture", false)
			Writer.batch_write = write
			helpers.assert_eq({ called, committed }, { true, false })
			helpers.assert_eq(case.text(), edited)
			helpers.assert_eq(case.auto_off.settings().pointer.gesture, true)
		end)
	end)
end)
