--- _shared/tests/lua/shortcuts/sequence_editor_refusals_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Editor Refusals Contract
--- DESCRIPTION:
--- What the double-tap editor shows from a hand-edited file, the exact rows it
--- writes, and the messages it answers nothing to. The shared conversations
--- decide the ordinary ones; macOS and Linux register these edges.
--- ==============================================================================

local DEFAULTS = {
	["shortcuts.sequence_settings.double_tap_window_ms"] = 300,
	["shortcuts.sequence_settings.next_key_timeout_ms"] = 1500,
	["shortcuts.sequence_settings.hint_delay_ms"] = 400,
	["shortcuts.sequence_settings.leader"] = "",
	["shortcuts.sequence_settings.unknown_continuation"] = "pass",
	["shortcuts.sequence_settings.show_hints"] = true,
}

--- A session over a fixed configuration; writes and picks are only recorded.
local function world(Editor, shortcuts, overrides)
	local seen = { writes = {}, picks = {}, suspended = {} }
	local ports = {
		driver = "linux",
		read = function() return { shortcuts = shortcuts } end,
		write = function(updates)
			seen.writes[#seen.writes + 1] = updates
			return true
		end,
		pick = function(trigger, current, on_picked)
			seen.picks[#seen.picks + 1] = { trigger = trigger, current = current, on_picked = on_picked }
			return true
		end,
		label = function(action) return "<" .. tostring(action) .. ">" end,
		slots = function() return { "primary_m" } end,
		claimed = function() return {}, {} end,
		manifest_default = function(key) return DEFAULTS[key] end,
		manifest_rows = function() return { { id = "double-shift", default = "a1" } } end,
		presets = function() return { 200 } end,
		suspend = function(on) seen.suspended[#seen.suspended + 1] = on end,
		layout_switch = function() return { pairs = {}, stopped = false } end,
		push = function(state) seen.pushed = state end,
	}
	for name, port in pairs(overrides or {}) do ports[name] = port end
	local session = Editor.new(ports)
	seen.ports = ports
	--- Sends one message of this page.
	function seen.send(action, fields)
		local message = { action = action, session = session.token }
		for key, value in pairs(fields or {}) do message[key] = value end
		return (session:handle(message))
	end
	seen.state = session:handle("ready")
	return session, seen
end

--- The row of the given trigger in a state.
local function row(state, trigger)
	for _, binding in ipairs(state.bindings) do
		if binding.trigger == trigger then return binding end
	end
	return nil
end

--- What the page shows.
local function state_cases(helpers, Editor)
	helpers.describe("shortcut sequence editor edges: what the page shows", function()
		helpers.it("(sequence-editor-edges) a stored setting it admits is shown", function()
			local _, seen = world(Editor, { sequence_settings = {
				double_tap_window_ms = 250, leader = "alt_space", unknown_continuation = "report", show_hints = false,
			} })
			helpers.assert_eq(seen.state.settings.double_tap_window_ms, 250)
			helpers.assert_eq(seen.state.settings.leader, "alt_space")
			helpers.assert_eq(seen.state.settings.unknown_continuation, "report")
			helpers.assert_eq(seen.state.settings.show_hints, false)
			_, seen = world(Editor, { sequence_settings = { leader = 5, unknown_continuation = "beep" } })
			helpers.assert_eq(seen.state.settings.leader, "")
			helpers.assert_eq(seen.state.settings.unknown_continuation, "pass")
		end)

		helpers.it("(sequence-editor-edges) sections of another type read as empty", function()
			for _, shortcuts in ipairs({ 5, { sequence_settings = 5, sequence_groups = 5 } }) do
				local _, seen = world(Editor, shortcuts)
				helpers.assert_eq(seen.state.settings.double_tap_window_ms, 300)
				helpers.assert_eq(seen.state.groups, {})
				helpers.assert_eq(#seen.state.bindings, 1)
			end
		end)

		helpers.it("(sequence-editor-edges) only named groups are shown", function()
			local _, seen = world(Editor, { sequence_groups = {
				["seq-leader-w"] = "Windows", ["seq-leader-t"] = "", ["seq-leader-v"] = 4,
			} })
			helpers.assert_eq(seen.state.groups, { ["seq-leader-w"] = "Windows" })
		end)

		helpers.it("(sequence-editor-edges) rows without an action have no label, switched-off ones sorted", function()
			local shortcuts = { sequences = { ["double-primary_b"] = { swallow = true } } }
			for _, key in ipairs({ "z", "m", "a", "q", "c", "x" }) do
				shortcuts.sequences["double-primary_" .. key] = "none"
			end
			local _, seen = world(Editor, shortcuts)
			local triggers = {}
			for index, binding in ipairs(seen.state.bindings) do
				triggers[index] = binding.trigger:sub(-1)
				if binding.trigger ~= "double-shift" then
					helpers.assert_eq(binding.label, "", binding.trigger)
				end
			end
			helpers.assert_eq(triggers, { "b", "a", "c", "m", "q", "x", "z", "t" })
			helpers.assert_eq(row(seen.state, "double-primary_b").action, "")
		end)

		helpers.it("(sequence-editor-edges) each window answers its own page only", function()
			local first, seen = world(Editor, {})
			local second = world(Editor, {})
			helpers.assert_true(first.token ~= second.token)
			helpers.assert_nil((second:handle({ action = "cancel", session = first.token })))
			helpers.assert_eq(seen.suspended, {})
			first:close()
			helpers.assert_eq(seen.suspended, {}, "nothing was suspended, nothing is resumed")
		end)

		helpers.it("(sequence-editor-edges) a page is heard only once it said it is ready", function()
			local _, seen = world(Editor, {})
			local late = Editor.new(seen.ports)
			helpers.assert_nil((late:handle({ action = "setting", session = late.token, key = "show_hints", value = false })))
			helpers.assert_eq(#seen.writes, 0)
		end)

		helpers.it("(sequence-editor-edges) a missing port is named", function()
			local ok, message = pcall(Editor.new, { driver = "linux" })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(message, "sequence editor")
		end)
	end)
end

--- Binding through the picker.
local function assign_cases(helpers, Editor)
	helpers.describe("shortcut sequence editor edges: binding a trigger", function()
		helpers.it("(sequence-editor-edges) the picker starts from the binding it replaces", function()
			local _, seen = world(Editor, { sequences = { ["double-primary_m"] = "a2" } })
			seen.send("assign", { trigger = "double-primary_m" })
			seen.send("assign", { trigger = "double-primary_c" })
			helpers.assert_eq(seen.picks[1].current, "a2")
			helpers.assert_eq(seen.picks[2].current, "none")
		end)

		helpers.it("(sequence-editor-edges) no picker opens for what cannot be bound", function()
			local _, seen = world(Editor, { sequences = {
				["double-s"] = "a2",
				["seq-primary_k-s"] = { action = "a3", scope = "only", apps = { "code" } },
			} })
			helpers.assert_nil(seen.send("assign", { trigger = 5 }))
			helpers.assert_nil(seen.send("assign", { trigger = "double-s" }))
			helpers.assert_eq(seen.send("assign", { trigger = "double-primary_k" }).notice, "refused")
			helpers.assert_eq(#seen.picks, 0)
		end)

		helpers.it("(sequence-editor-edges) a binding the driver drops does not refuse another", function()
			local _, seen = world(Editor, { sequences = {
				["double-s"] = "a2",
				["seq-primary_k-s"] = { action = "a3", scope = "only", apps = {} },
			} })
			seen.send("assign", { trigger = "double-primary_k" })
			seen.send("assign", { trigger = "double-primary_c" })
			helpers.assert_eq(#seen.picks, 2)
		end)

		helpers.it("(sequence-editor-edges) a picker answer that is no action writes nothing", function()
			local session, seen = world(Editor, {})
			seen.send("assign", { trigger = "double-primary_c" })
			local pick = seen.picks[1].on_picked
			helpers.assert_eq(pick(5), false)
			helpers.assert_eq(pick(""), false)
			session:close()
			helpers.assert_eq(pick("a2"), false)
			helpers.assert_eq(#seen.writes, 0)
		end)

		helpers.it("(sequence-editor-edges) the picker writes a value or an explicit deletion", function()
			local _, seen = world(Editor, { sequences = { ["double-primary_c"] = "a2" } })
			local function picked(trigger, action)
				seen.send("assign", { trigger = trigger })
				helpers.assert_eq(seen.picks[#seen.picks].on_picked(action), true)
				return seen.writes[#seen.writes]
			end
			local function sequences(key, fields)
				fields.section, fields.key = "shortcuts.sequences", key
				return { fields }
			end
			helpers.assert_eq(picked("double-primary_v", "a1"), sequences("double-primary_v", { value = "a1" }))
			helpers.assert_eq(picked("double-shift", "a1"), sequences("double-shift", { delete = true }))
			helpers.assert_eq(picked("double-shift", "a2"), sequences("double-shift", { value = "a2" }))
			helpers.assert_eq(picked("double-primary_c", "none"), sequences("double-primary_c", { delete = true }))
		end)
	end)
end

--- Every other message.
local function message_cases(helpers, Editor)
	helpers.describe("shortcut sequence editor edges: the other messages", function()
		local BOUND = { sequences = { ["double-primary_c"] = "a2", ["double-primary_v"] = "none" } }

		helpers.it("(sequence-editor-edges) removing and restoring write explicit deletions", function()
			local _, seen = world(Editor, BOUND)
			seen.send("remove", { trigger = "double-primary_c" })
			seen.send("restore", { trigger = "double-shift" })
			helpers.assert_eq(seen.writes[1][1].delete, true)
			helpers.assert_eq(seen.writes[2][1].delete, true)
			helpers.assert_nil(seen.send("restore", { trigger = "double-primary_c" }))
			helpers.assert_nil(seen.send("restore", { trigger = "double-alt" }))
			helpers.assert_nil(seen.send("remove", { trigger = "double-alt" }))
			helpers.assert_eq(#seen.writes, 2)
		end)

		helpers.it("(sequence-editor-edges) options outside their bounds change nothing", function()
			local _, seen = world(Editor, BOUND)
			local function send(trigger, swallow, scope, apps)
				return seen.send("options", { trigger = trigger, swallow = swallow, scope = scope, apps = apps })
			end
			local many = {}
			for index = 1, 51 do many[index] = "app" .. index end
			helpers.assert_nil(send("double-alt", true, "all", {}))
			helpers.assert_nil(send("double-primary_v", true, "all", {}))
			helpers.assert_nil(send("double-primary_c", "yes", "all", {}))
			helpers.assert_nil(send("double-primary_c", true, "all", "code"))
			helpers.assert_nil(send("double-primary_c", true, "only", many))
			helpers.assert_nil(send("double-primary_c", true, "some", { "code" }))
			helpers.assert_nil(send("double-primary_c", true, "only", {}))
			for _, name in ipairs({ "", "a\nb", ("x"):rep(201), 7 }) do
				helpers.assert_nil(send("double-primary_c", true, "only", { name }))
			end
			helpers.assert_eq(#seen.writes, 0)
			many[51] = nil
			send("double-primary_c", false, "only", many)
			helpers.assert_eq(seen.writes[1][1].value, { action = "a2", scope = "only", apps = many })
			send("double-primary_c", true, "all", { "code" })
			helpers.assert_eq(seen.writes[2][1].value, { action = "a2", swallow = true })
			send("double-primary_c", false, "except", { ("x"):rep(200) })
			helpers.assert_eq(seen.writes[3][1].value,
				{ action = "a2", scope = "except", apps = { ("x"):rep(200) } })
		end)

		helpers.it("(sequence-editor-edges) options that say what is shipped delete the row", function()
			local _, seen = world(Editor, {})
			seen.send("options", { trigger = "double-shift", swallow = false, scope = "all", apps = {} })
			helpers.assert_eq(seen.writes[1],
				{ { section = "shortcuts.sequences", key = "double-shift", delete = true } })
		end)

		helpers.it("(sequence-editor-edges) a default setting and a cleared group name delete their rows", function()
			local _, seen = world(Editor, BOUND)
			seen.send("setting", { key = "hint_delay_ms", value = 400 })
			seen.send("group", { prefix = "seq-primary_k-s", label = "" })
			helpers.assert_eq(seen.writes[1], { { section = "shortcuts.sequence_settings", key = "hint_delay_ms",
				delete = true } })
			helpers.assert_eq(seen.writes[2], { { section = "shortcuts.sequence_groups", key = "seq-primary_k-s",
				delete = true } })
			helpers.assert_nil(seen.send("group", { prefix = "seq-primary_k-s", label = "a\tb" }))
			helpers.assert_nil(seen.send("group", { prefix = "seq-primary_k-s", label = 3 }))
			helpers.assert_eq(#seen.writes, 2)
		end)

		helpers.it("(sequence-editor-edges) a recording flag that is no boolean suspends nothing", function()
			local _, seen = world(Editor, {})
			seen.send("recording", { on = "yes" })
			helpers.assert_eq(seen.suspended, {})
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param Editor table The shared editor session module.
return function(helpers, Editor)
	state_cases(helpers, Editor)
	assign_cases(helpers, Editor)
	message_cases(helpers, Editor)
end
