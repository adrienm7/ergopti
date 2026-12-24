--- _shared/tests/lua/layouts/layers/layer_fixture.lua

--- ==============================================================================
--- MODULE: Layer Loader Fixture
--- DESCRIPTION:
--- A small physical-key registry and layer vocabulary for the layer contracts.
--- The shipped data declares no restricted source kind, no per-OS repeat count
--- and no handler missing from an OS, so the rules for them need their own.
--- ==============================================================================

local M = {}

--- @return table registry A decoded physical-key registry with every input kind.
function M.registry()
	return { keys = {
		KeyA = { kind = "key" }, KeyB = { kind = "key" }, KeyC = { kind = "key" },
		End = { kind = "key" }, WheelUp = { kind = "wheel" }, MouseBack = { kind = "mouse" },
		Broken = "not a key record",
	} }
end

--- @return table vocabulary A decoded vocabulary using every restriction.
function M.vocabulary()
	return {
		_meta = { layers_schema_version = 7, user_file = "mine.toml",
			platforms = { "windows", "macos", "linux" }, modifier_order = { "ctrl", "shift", "meta", "fn" } },
		primary_modifier = { windows = "ctrl", macos = "meta", linux = "ctrl" },
		modifiers = { fn = { platforms = { "macos" }, reason_key = "why.fn" } },
		call_handlers = { macos = { "other", "zoom" }, windows = { "other" } },
		parameters = { repeat_count = { min = 2, max = 5, platforms = { "windows", "macos" }, reason_key = "why.count" } },
		source_kinds = { wheel = { platforms = { "windows" }, reason_key = "why.wheel" } },
		actions = {
			go_end = { all = "keystroke:primary+End", macos = "keystroke:meta+shift+KeyB,KeyC", repeatable = true },
			once = { all = "keystroke:End" },
			loose = { all = "keystroke:End", repeatable = "yes" },
			nothing = { all = "none", repeatable = true },
			zoom = { macos = "call:zoom", repeatable = true, reason_key = "why.zoom" },
			undeclared = { all = "call:zoom" },
			bad_chord = { all = "keystroke:Nope" },
			bad_form = { all = "press:End" },
			mac_only_chord = { all = "keystroke:fn+End" },
			_hidden = { all = "none" },
			not_a_table = "none",
		},
	}
end

--- @param Layers table The loader.
--- @return table ctx A context over the fixture registry and vocabulary.
function M.context(Layers)
	return Layers.new_context(M.registry(), M.vocabulary())
end

--- @param doc any What the injected TOML decoder answers.
--- @return function decode
function M.decoder(doc)
	return function() return doc end
end

--- Loads one layer named `nav` and returns the whole result.
--- @param Layers table The loader.
--- @param os_name string The OS to resolve for.
--- @param nav any The layer's decoded value.
--- @param ctx table|nil The context, the fixture's by default.
--- @return table result
function M.load_nav(Layers, os_name, nav, ctx)
	return Layers.load("a = 1", os_name, ctx or M.context(Layers),
		M.decoder({ _meta = { schema_version = 7 }, layers = { nav = nav } }))
end

--- Runs a call that must raise, and checks the position its message starts
--- with: a caller's mistake names the caller's file, not the loader's.
--- @param helpers table The driver's test helpers.
--- @param fn function The call; it must not be a tail call, which has no line.
--- @param blamed string The file name the message must start with.
--- @param message string The text after the position.
function M.assert_blames(helpers, fn, blamed, message)
	local err = tostring(helpers.assert_throws(fn, "must raise: " .. message))
	local position, text = err:match("^(.-%.lua:%d+): (.*)$")
	helpers.assert_eq(text, message)
	helpers.assert_true(position ~= nil and position:find(blamed, 1, true) ~= nil,
		"the message must point at " .. blamed .. ", got " .. err)
end

return M
