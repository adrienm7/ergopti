--- _shared/tests/lua/keyboard/caps_word_auto_off_contract.lua

--- ==============================================================================
--- MODULE: CapsWord Auto-Off Policy Contract
--- DESCRIPTION:
--- Replays the hand-written CapsWord auto-off vectors against the shared
--- policy, so the macOS and Linux suites hold the same rule as the AHK port.
--- Native detection, timers and the deactivation remain adapter-owned.
--- ==============================================================================

local M = {}
local Policy = require("keyboard.engine.caps_word_auto_off")
local Json = require("core.text.engine.json")

-- The delimiters checked by default: what an event row without its own list uses.
local SHIPPED_TERMINATORS = { "space", "nbsp", "nnbsp", "tab", "enter", "comma", "semicolon", "period" }
local EVENT_COUNT = 145

--- The set form of a JSON list of names.
--- @param names table Dense array of names.
--- @return table set name -> true.
local function set_of(names)
	local set = {}
	for _, name in ipairs(names) do set[name] = true end
	return set
end

--- Registers the compile, delimiter, key, pointer, delay and menu vectors.
--- @param helpers table Driver assertions and case registration.
--- @param corpus_path string Canonical shared corpus path.
function M.run(helpers, corpus_path)
	local file = assert(io.open(corpus_path, "rb"))
	local content = file:read("*a")
	assert(file:close())
	local corpus = Json.decode(content)
	local kinds = corpus.pointer_kinds

	local function compile(idle, terminators, pointer_set)
		return Policy.compile({
			idle_timeout_seconds = idle,
			terminators = terminators,
			pointer = corpus.pointer_sets[pointer_set],
		}, kinds)
	end

	-- The policy of one event row: the shipped settings, but for the key kinds
	-- the row checks (`on`) or unchecks (`off`) and its own delimiters.
	local function with_keys(row)
		local key_kinds = {}
		for kind, on in pairs(corpus.key_kinds) do key_kinds[kind] = on end
		for _, kind in ipairs(row.on or {}) do key_kinds[kind] = true end
		for _, kind in ipairs(row.off or {}) do key_kinds[kind] = false end
		return assert(Policy.compile({ idle_timeout_seconds = 0, terminators = row.terminators or SHIPPED_TERMINATORS,
			pointer = corpus.pointer_sets.all_true, key_kinds = key_kinds }, kinds))
	end

	helpers.describe("Shared CapsWord auto-off policy", function()
		helpers.it("compiles valid settings and refuses each malformed one by name", function()
			helpers.assert_eq(#corpus.compile, 18, "complete compile vectors")
			for _, row in ipairs(corpus.compile) do
				local policy, reason = compile(row.idle, row.terminators, row.pointer)
				if row.valid then
					helpers.assert_type(policy, "table", row.name)
					-- 0 in the corpus: the policy never times out.
					local expected_ms = row.idle_ms > 0 and row.idle_ms or nil
					helpers.assert_eq(Policy.idle_delay_ms(policy), expected_ms, row.name .. " delay")
				else
					helpers.assert_nil(policy, row.name)
					helpers.assert_eq(reason, row.reason, row.name .. " reason")
				end
			end
			helpers.assert_nil(Policy.compile({ idle_timeout_seconds = 0, terminators = {},
				pointer = corpus.pointer_sets.all_true }, {}), "no declared pointer kind")
			helpers.assert_nil(Policy.compile(nil, kinds), "no settings")
		end)

		helpers.it("ends CapsWord on a typed payload only through a checked delimiter", function()
			helpers.assert_eq(#corpus.text, 40, "complete text vectors")
			for _, row in ipairs(corpus.text) do
				local policy = assert(compile(0, row.terminators, "all_true"))
				helpers.assert_eq(Policy.ends_on_text(policy, row.text), row.expected,
					string.format("%q with %s", row.text, table.concat(row.terminators, ",")))
			end
		end)

		helpers.it("answers native key bindings by delimiter key and refuses unknown keys", function()
			for _, row in ipairs(corpus.keys) do
				local policy = assert(compile(0, row.terminators, "all_true"))
				helpers.assert_eq(Policy.ends_on_key(policy, row.key), row.expected, row.key)
			end
			local policy = assert(compile(0, { "space" }, "all_true"))
			for _, key in ipairs(corpus.unknown_keys) do
				helpers.assert_eq(pcall(Policy.ends_on_key, policy, key), false, "unknown key " .. key)
			end
		end)

		helpers.it("answers pointer kinds and refuses undeclared ones", function()
			for _, row in ipairs(corpus.pointer) do
				local policy = assert(compile(0, {}, row.pointer))
				helpers.assert_eq(Policy.ends_on_pointer(policy, row.kind), row.expected,
					row.pointer .. ":" .. row.kind)
			end
			local policy = assert(compile(0, {}, "all_true"))
			for _, kind in ipairs(corpus.unknown_kinds) do
				helpers.assert_eq(pcall(Policy.ends_on_pointer, policy, kind), false, "unknown kind " .. kind)
			end
		end)

		-- One list of (event, ends or not) for the three drivers: each native
		-- observer replays the same rows through its own ports.
		helpers.it("ends on every event that does not continue the word, and on no other", function()
			helpers.assert_eq(#corpus.events, EVENT_COUNT, "complete event vectors")
			for _, row in ipairs(corpus.events) do
				local policy = with_keys(row)
				local ends
				if row.type == "text" then ends = Policy.ends_on_text(policy, row.text)
				elseif row.type == "key" then ends = Policy.ends_on_keystroke(policy, row.key, set_of(row.mods))
				elseif row.type == "chord" then ends = Policy.ends_on_chord(policy, set_of(row.mods))
				elseif row.type == "action" then ends = Policy.ends_on_action(policy, row.action)
				elseif row.type == "pointer" then ends = Policy.ends_on_pointer(policy, row.kind)
				else error("unknown event type " .. tostring(row.type)) end
				helpers.assert_eq(ends, row.ends, row.name)
			end
		end)

		helpers.it("refuses an unnamed key, action, modifier or key setting instead of guessing", function()
			local policy = with_keys({})
			-- An absent function would refuse everything: prove each one answers first.
			helpers.assert_eq(Policy.ends_on_keystroke(policy, "left", {}), true)
			helpers.assert_eq(Policy.ends_on_action(policy, "copy"), true)
			helpers.assert_eq(Policy.ends_on_chord(policy, { ctrl = true }), true)
			helpers.assert_eq(pcall(Policy.ends_on_keystroke, policy, "", {}), false, "empty key")
			helpers.assert_eq(pcall(Policy.ends_on_keystroke, policy, "left", nil), false, "no modifiers")
			helpers.assert_eq(pcall(Policy.ends_on_action, policy, nil), false, "no action")
			helpers.assert_eq(pcall(Policy.ends_on_chord, policy, { cmd = true }), false, "unspelled modifier")
			local without = assert(compile(0, { "space" }, "all_true"))
			helpers.assert_eq(pcall(Policy.ends_on_keystroke, without, "left", {}), false, "no key settings")
			for _, bad in ipairs({ {}, { navigation = true }, "yes" }) do
				local refused, reason = Policy.compile({ idle_timeout_seconds = 0, terminators = {},
					pointer = corpus.pointer_sets.all_true, key_kinds = bad }, kinds)
				helpers.assert_nil(refused)
				helpers.assert_eq(reason, "invalid_key_kinds")
			end
			local extra = { surprise = true }
			for kind, on in pairs(corpus.key_kinds) do extra[kind] = on end
			local refused, reason = Policy.compile({ idle_timeout_seconds = 0, terminators = {},
				pointer = corpus.pointer_sets.all_true, key_kinds = extra }, kinds)
			helpers.assert_nil(refused)
			helpers.assert_eq(reason, "unknown_key_kind")
		end)

		helpers.it("tells a new contact from a resting finger and a palm", function()
			helpers.assert_eq(#corpus.contacts, 10, "complete contact vectors")
			for _, row in ipairs(corpus.contacts) do
				local watch = Policy.new_contact_watch(row.armed_at, row.resting_ms)
				for index, frame in ipairs(row.frames) do
					helpers.assert_eq(watch.observe(frame.source, frame.contacts, frame.at), frame.new,
						row.name .. ", frame " .. index)
				end
			end
		end)

		helpers.it("expires only after the whole delay and never at 0", function()
			for _, row in ipairs(corpus.idle) do
				local policy = assert(compile(row.idle, {}, "all_true"))
				helpers.assert_eq(Policy.idle_expired(policy, row.last, row.now), row.expected,
					string.format("%s s from %d to %d", tostring(row.idle), row.last, row.now))
			end
		end)

		helpers.it("stores a checkbox change in catalogue order and refuses invalid ones", function()
			for _, row in ipairs(corpus.with_terminator) do
				local out = Policy.with_terminator(row.list, row.key, row.checked)
				helpers.assert_eq(table.concat(out, ","), table.concat(row.expected, ","), row.key)
			end
			for _, row in ipairs(corpus.with_terminator_refusals) do
				local out, reason = Policy.with_terminator(row.list, row.key, row.checked)
				helpers.assert_nil(out, row.reason)
				helpers.assert_eq(reason, row.reason, row.reason)
			end
		end)

		helpers.it("draws the delimiter rows from the catalogue, separators included", function()
			local drawn = {}
			for _, row in ipairs(Policy.terminator_rows()) do
				drawn[#drawn + 1] = row.separator and "-" or row.key
				if not row.separator then
					helpers.assert_eq(row.label_key, "terminators.label_" .. row.key, row.key .. " label")
				end
			end
			helpers.assert_eq(table.concat(drawn, ","), table.concat(corpus.terminator_rows, ","),
				"catalogue order")
		end)

		-- keymap.terminators appends a user's custom delimiter to this same
		-- catalogue table at run time. It has a label, no label_key, and the
		-- CapsWord rows offer the built-in delimiters only: drawing it raised
		-- in the Linux menu once a custom delimiter existed.
		helpers.it("draws and stores no custom delimiter appended to the catalogue at run time", function()
			local Catalogue = require("layouts.engine.layers.terminators_catalogue")
			local before = #Policy.terminator_rows()
			Catalogue[#Catalogue + 1] = { key = "custom_µ", chars = { "µ" }, label = "µ", consume = false,
				default_enabled = true, custom = true }
			local ok, failure = pcall(function()
				local rows = Policy.terminator_rows()
				helpers.assert_eq(#rows, before, "no custom row is drawn")
				for _, row in ipairs(rows) do
					helpers.assert_true(row.separator or type(row.label_key) == "string", tostring(row.key))
				end
				local out, reason = Policy.with_terminator({ "space" }, "custom_µ", true)
				helpers.assert_nil(out, "a custom delimiter is not a CapsWord delimiter")
				helpers.assert_eq(reason, "unknown_terminator")
			end)
			Catalogue[#Catalogue] = nil
			if not ok then error(failure, 0) end
		end)
	end)
end

return M
