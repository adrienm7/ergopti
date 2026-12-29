--- _shared/tests/lua/shortcuts/sequence_config_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Configuration Contract
--- DESCRIPTION:
--- What a Lua driver reads from config.toml for its double taps and sequences:
--- the bindings, the settings and their defaults, the group names, the message
--- of a refused setting and the rows it declares as read. macOS and Linux
--- register it.
--- ==============================================================================

local DEFAULTS = {
	["shortcuts.sequence_settings.leader"] = "",
	["shortcuts.sequence_settings.unknown_continuation"] = "pass",
	["shortcuts.sequence_settings.show_hints"] = true,
}

--- The manifest reader of a driver that binds `rows` out of the box.
local function deps(rows)
	return {
		driver = "linux", slots = { "primary_m" },
		manifest_default = function(key) return DEFAULTS[key] end,
		manifest_rows = function() return rows or {} end,
	}
end

--- The message options() raises for a configuration.
local function refusal(helpers, Config, decoded)
	local ok, failure = pcall(Config.options, decoded, deps())
	helpers.assert_eq(ok, false, "the configuration is refused")
	return failure
end

local function settings(values) return { shortcuts = { sequence_settings = values } } end

--- Settings, defaults and their refusals.
local function setting_cases(helpers, Config)
	helpers.describe("shortcut sequence configuration: the settings", function()
		helpers.it("(sequence-config) stored settings win over the defaults", function()
			local options = Config.options(settings({
				double_tap_window_ms = 250, next_key_timeout_ms = 0, hint_delay_ms = 1,
				leader = "alt_space", unknown_continuation = "report", show_hints = false,
			}), deps())
			helpers.assert_eq({ options.double_window_ms, options.step_wait_ms, options.hint_wait_ms },
				{ 250, 0, 1 })
			helpers.assert_eq({ options.leader, options.unknown, options.hints_on }, { "alt_space", "report", false })
			helpers.assert_eq(options.driver, "linux")
			helpers.assert_eq(options.slots, { "primary_m" })
		end)

		helpers.it("(sequence-config) absent settings read their single sources", function()
			local options = Config.options({}, deps())
			helpers.assert_eq({ options.double_window_ms, options.step_wait_ms, options.hint_wait_ms },
				{ 300, 1500, 400 })
			helpers.assert_eq({ options.leader, options.unknown, options.hints_on }, { "", "pass", true })
		end)

		helpers.it("(sequence-config) a malformed setting is refused by name", function()
			local timing = "shortcut sequences: shortcuts.sequence_settings.double_tap_window_ms"
				.. " must be a whole number of milliseconds, got "
			for _, value in ipairs({ "250", 1.5, -1 }) do
				helpers.assert_eq(refusal(helpers, Config, settings({ double_tap_window_ms = value })),
					timing .. tostring(value))
			end
			helpers.assert_eq(refusal(helpers, Config, settings({ show_hints = "yes" })),
				"shortcut sequences: shortcuts.sequence_settings.show_hints must be a boolean, got yes")
			helpers.assert_eq(refusal(helpers, Config, settings({ leader = 3 })),
				"shortcut sequences: shortcuts.sequence_settings.leader must be a string, got 3")
		end)

		helpers.it("(sequence-config) a section that is no table is refused by name", function()
			for _, name in ipairs({ "sequences", "sequence_groups", "sequence_settings" }) do
				helpers.assert_eq(refusal(helpers, Config, { shortcuts = { [name] = "off" } }),
					"shortcut sequences: shortcuts." .. name .. " must be a table, got off")
			end
		end)

		helpers.it("(sequence-config) a timing the registry lacks is named", function()
			local saved = package.loaded["core.timing.engine.timings"]
			package.loaded["core.timing.engine.timings"] = { ms = function() return nil end }
			local ok, failure = pcall(Config.options, {}, deps())
			package.loaded["core.timing.engine.timings"] = saved
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "shortcut sequences: no timing for ")
		end)

		helpers.it("(sequence-config) a missing configuration or manifest reader is refused", function()
			local rows = function() return {} end
			local ok, failure = pcall(Config.options, nil, deps())
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "shortcut sequences: decoded configuration required")
			for _, broken in ipairs({ false, { manifest_rows = rows }, { manifest_default = rows } }) do
				ok, failure = pcall(Config.options, {}, broken or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(failure, "shortcut sequences: manifest reader required")
			end
		end)

		helpers.it("(sequence-config) only a named group keeps its name", function()
			local options = Config.options({ shortcuts = { sequence_groups = {
				["seq-leader-w"] = "Windows", ["seq-leader-t"] = "", ["seq-leader-v"] = 3,
			} } }, deps())
			helpers.assert_eq(options.groups, { ["seq-leader-w"] = "Windows" })
		end)
	end)
end

--- The bindings and the rows declared as read.
local function binding_cases(helpers, Config)
	helpers.describe("shortcut sequence configuration: the bindings", function()
		helpers.it("(sequence-config) the user's bindings are read sorted, with their options", function()
			local read = Config.bindings({ shortcuts = { sequences = {
				["double-shift"] = 7,
				["double-primary_v"] = { action = "paste", scope = "all", apps = { "code" } },
				["double-primary_c"] = { action = "copy", swallow = true, scope = "only", apps = { "code" } },
				["double-primary_b"] = "bold",
				["double-primary_x"] = "none",
			} } }, function() return {
				{ id = "double-alt", default = "palette" },
				{ id = "double-meta", default = "none" },
				{ id = "double-primary_b", default = "other" },
			} end)
			helpers.assert_eq(read, {
				{ trigger = "double-primary_b", action = "bold" },
				{ trigger = "double-primary_c", action = "copy", swallow = true,
					scope = { mode = "only", apps = { "code" } } },
				{ trigger = "double-primary_v", action = "paste", swallow = false },
				{ trigger = "double-shift" },
				{ trigger = "double-alt", action = "palette", shipped = true },
			})
		end)

		helpers.it("(sequence-config) the rows of the three sections are declared as read", function()
			local marks = {}
			local function mark(...) marks[#marks + 1] = table.concat({ ... }, "/") end
			Config.mark_config_reads({ shortcuts = {
				sequences = { ["double-shift"] = "a1" },
				sequence_groups = { ["seq-leader-w"] = "Windows" },
				sequence_settings = { show_hints = false },
			} }, mark)
			helpers.assert_eq(marks, {
				"shortcuts/sequences/double-shift",
				"shortcuts/sequence_groups/seq-leader-w",
				"shortcuts/sequence_settings/show_hints",
			})
			marks = {}
			Config.mark_config_reads({ shortcuts = { sequences = "off", sequence_settings = 3 } }, mark)
			Config.mark_config_reads({}, mark)
			helpers.assert_eq(marks, {})
		end)

		helpers.it("(sequence-config) a binding's parameters are stored under its trigger", function()
			helpers.assert_eq(Config.binding_id("double-shift"), "sequence__double-shift")
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param Config table The shared configuration reader.
return function(helpers, Config)
	setting_cases(helpers, Config)
	binding_cases(helpers, Config)
end
