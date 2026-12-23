--- _shared/tests/lua/shortcuts/sequence_editor_contract.lua

--- Replays the conversations of the shortcut sequence editor
--- (_shared/tests/corpus/shortcuts/sequence_editor_vectors.json) through the
--- shared Lua session, over an in-memory configuration the session's own rows
--- change. macOS and Linux register it; the AutoHotkey port replays the same file.
local SHIPPED = { { id = "double-shift", default = "a1" } }
local DEFAULTS = {
	["shortcuts.sequence_settings.double_tap_window_ms"] = 300,
	["shortcuts.sequence_settings.next_key_timeout_ms"] = 1500,
	["shortcuts.sequence_settings.hint_delay_ms"] = 400,
	["shortcuts.sequence_settings.leader"] = "",
	["shortcuts.sequence_settings.unknown_continuation"] = "pass",
	["shortcuts.sequence_settings.show_hints"] = true,
}

--- A session over a table, with a recording world.
local function world(Editor, fixture, case, overrides)
	local seen = { rows = {}, pushed = {}, suspended = {}, picks = 0,
		config = { shortcuts = { sequences = {} } } }
	for trigger, value in pairs(case.table or {}) do seen.config.shortcuts.sequences[trigger] = value end
	local ports = {
		driver = fixture.driver,
		read = function() return seen.config end,
		write = function(updates)
			for _, row in ipairs(updates) do
				seen.rows[#seen.rows + 1] = { row.section, row.key, not row.delete and row.value or nil }
				if not row.delete and row.value == false then seen.rows[#seen.rows][3] = false end
				local leaf = row.section:match("[^.]+$")
				seen.config.shortcuts[leaf] = seen.config.shortcuts[leaf] or {}
				if row.delete then seen.config.shortcuts[leaf][row.key] = nil
				else seen.config.shortcuts[leaf][row.key] = row.value end
			end
			return true
		end,
		pick = function(_, _, on_picked)
			seen.picks = seen.picks + 1
			local action = (case.picks or {})[seen.picks]
			if action == nil or fixture.is_null(action) then return false end
			on_picked(action)
			return true
		end,
		label = function(action) return "<" .. action .. ">" end,
		slots = function() return case.slots or {} end,
		claimed = function() return { { role = "shift", key = "left_shift", label = "Copy" } }, { "shift" } end,
		manifest_default = function(key) return DEFAULTS[key] end,
		manifest_rows = function() return SHIPPED end,
		presets = function() return { 200, 300 } end,
		suspend = function(on) seen.suspended[#seen.suspended + 1] = on end,
		layout_switch = function() return { pairs = {}, stopped = false } end,
		push = function(state) seen.pushed[#seen.pushed + 1] = state end,
	}
	for name, port in pairs(overrides or {}) do ports[name] = port end
	return Editor.new(ports), seen
end

--- The state's bindings in the corpus's shape.
local function listed(state)
	local list = {}
	for index, binding in ipairs(state.bindings) do
		list[index] = { binding.trigger, binding.action, binding.shipped and "shipped" or nil }
	end
	return list
end

--- Shared conversations.
local function conversations(helpers, fixture, open)
	helpers.describe("shortcut sequence editor: shared conversations", function()
		for _, case in ipairs(fixture.corpus.cases) do
			helpers.it("(sequence-editor) " .. case.id, function()
				local session, seen = open(case)
				session:handle("ready")
				for index, step in ipairs(case.steps) do
					local label = case.id .. " step " .. index
					seen.rows, seen.pushed = {}, {}
					local message = {}
					for name, value in pairs(step.message) do message[name] = value end
					message.session = message.session or session.token
					local reply, close = session:handle(message)
					helpers.assert_true(not close, label)
					local state = reply or seen.pushed[1]
					helpers.assert_eq(seen.rows, step.rows or {}, label .. ": rows")
					if step.ignored then
						helpers.assert_nil(state, label .. ": no answer")
					else
						helpers.assert_eq(state.notice, step.notice, label .. ": notice")
						if step.list then helpers.assert_eq(listed(state), step.list, label .. ": list") end
					end
				end
			end)
		end
	end)
end

--- Its state, recording and refusals.
local function state_cases(helpers, fixture, open)
	helpers.describe("shortcut sequence editor: its state, recording and refusals", function()
		helpers.it("(sequence-editor) the first state carries what the page needs", function()
			local session = open({ table = { ["double-primary_c"] = "a2" } })
			local state = session:handle("ready")
			helpers.assert_eq(state.platform, fixture.driver)
			helpers.assert_eq(state.settings.double_tap_window_ms, 300)
			helpers.assert_eq(state.settings.show_hints, true)
			helpers.assert_eq(state.presets.hint_delay_ms, { 200, 300 })
			helpers.assert_eq(state.bindings[1].label, "<a2>")
			helpers.assert_eq(state.claimed, { { role = "shift", key = "left_shift", label = "Copy" } })
			helpers.assert_eq(state.free_roles, { "shift" })
			helpers.assert_nil(state.notice)
		end)

		helpers.it("(sequence-editor) a stored value its setting refuses reads as the default", function()
			local session, seen = open({ table = {} })
			seen.config.shortcuts.sequence_settings = { double_tap_window_ms = 1, leader = "s", show_hints = "yes" }
			local state = session:handle("ready")
			helpers.assert_eq(state.settings.double_tap_window_ms, 300)
			helpers.assert_eq(state.settings.leader, "")
			helpers.assert_eq(state.settings.show_hints, true)
		end)

		helpers.it("(sequence-editor) recording lets the keys through and closing always gives them back", function()
			local session, seen = open({ table = {} })
			session:handle("ready")
			session:handle({ action = "recording", session = session.token, on = true })
			session:handle({ action = "recording", session = session.token, on = true })
			helpers.assert_eq(seen.suspended, { true })
			local _, close = session:handle({ action = "cancel", session = session.token })
			helpers.assert_true(close)
			helpers.assert_eq(seen.suspended, { true, false })
			helpers.assert_nil((session:handle("ready")), "a closed session answers nothing")
		end)

		helpers.it("(sequence-editor) a refused write says so and shows the file as it is", function()
			local session = open({ table = {} }, { write = function() return false end })
			session:handle("ready")
			local state = session:handle({ action = "remove", session = session.token, trigger = "double-shift" })
			helpers.assert_eq(state.notice, "write_refused")
			helpers.assert_eq(state.bindings[1].action, "a1")
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param Editor table The session module.
--- @param fixture table { corpus = table, driver = string, is_null = function(value) }.
return function(helpers, Editor, fixture)
	assert(fixture.corpus.version == 1 and #fixture.corpus.cases >= 12, "the editor corpus must keep its inventory")
	local function open(case, overrides) return world(Editor, fixture, case, overrides) end
	conversations(helpers, fixture, open)
	state_cases(helpers, fixture, open)
end
