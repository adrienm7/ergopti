--- tests/unit/ai/engine/bridge/test_bridge_init.lua

--- ==============================================================================
--- MODULE: Bridge Initialisation Tests
--- DESCRIPTION:
--- The bridge is started once with the keymap's shared state. A refused start
--- must leave it unstarted and retryable, a repeated start must not replace the
--- live state, and a successful one must hand the runtime guard, the context
--- limit and the preview toggles to their owners.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_world = require("tests.support.ai.bridge_interaction_fixture").with_world

local UNSTARTED = { init = false }

--- Whether the bridge accepts calls that need its state.
local function started(world)
	world.clear()
	world.bridge.check_nav_reset()
	return #world.logged("error") == 0
end

helpers.describe("AI bridge: starting", function()
	helpers.it("starts the engine on the shared state and reports what it holds", function()
		with_world(function(world)
			world.state.mappings = { {}, {} }
			helpers.assert_eq(world.bridge.init(world.state, world.defaults), true)
			helpers.assert_eq(world.count("engine.init"), 1)
			helpers.assert_true(world.calls_of("engine.init")[1][1] == world.state)
			helpers.assert_eq(world.logged("start"), { "Initializing LLM bridge…" })
			helpers.assert_eq(world.logged("success"), { "LLM bridge initialized (buffer: 'text ', 2 mapping(s))." })
			helpers.assert_eq(started(world), true)
		end, UNSTARTED)
	end)

	helpers.it("accepts a state whose buffer and mappings do not exist yet", function()
		with_world(function(world)
			world.state.buffer, world.state.mappings = nil, nil
			helpers.assert_eq(world.bridge.init(world.state, world.defaults), true)
			helpers.assert_eq(world.logged("success"), { "LLM bridge initialized (buffer: '', 0 mapping(s))." })
		end, UNSTARTED)
	end)

	local refusals = {
		{ name = "without a state table", arrange = function(world) return "state", world.defaults end,
			reason = "M.init(): core_state must be a table (got string) — bridge non-functional." },
		{ name = "without the independent AI context", arrange = function(world)
			world.state.llm_context_text = nil
			return world.state, world.defaults
		end, reason = "M.init(): independent AI context is unavailable." },
		{ name = "without the context's private mark", arrange = function(world)
			world.state.llm_context_mark = nil
			return world.state, world.defaults
		end, reason = "M.init(): independent AI context is unavailable." },
		{ name = "with defaults of another type", arrange = function(world) return world.state, 12 end,
			reason = "M.init(): keymap_defaults must be a table (got number) — bridge non-functional." },
		{ name = "without the keymap defaults", arrange = function(world) return world.state, nil end,
			reason = "M.init(): keymap_defaults must be a table (got nil) — bridge non-functional." },
	}
	for _, case in ipairs(refusals) do
		helpers.it("is refused " .. case.name, function()
			with_world(function(world)
				helpers.assert_eq(world.bridge.init(case.arrange(world)), false)
				helpers.assert_eq(world.logged("error"), { case.reason })
				helpers.assert_eq(world.count("engine.init"), 0)
				helpers.assert_eq(started(world), false)
			end, UNSTARTED)
		end)
	end

	for name, answer in pairs({ ["false"] = false, ["a truthy value"] = "ready" }) do
		helpers.it("an engine answering " .. name .. " leaves the bridge unstarted and retryable", function()
			with_world(function(world)
				world.on["engine.init"] = function() return answer end
				helpers.assert_eq(world.bridge.init(world.state, world.defaults), false)
				helpers.assert_eq(world.logged("error"),
					{ "M.init(): prediction-engine dependency initialization refused." })
				helpers.assert_eq(started(world), false)
				world.on["engine.init"] = nil
				helpers.assert_eq(world.bridge.init(world.state, world.defaults), true)
			end, UNSTARTED)
		end)
	end
end)

helpers.describe("AI bridge: starting twice", function()
	helpers.it("the same dependencies are a harmless repeat", function()
		with_world(function(world)
			helpers.assert_eq(world.bridge.init(world.state, world.defaults), true)
			helpers.assert_eq(world.count("engine.init"), 0)
			helpers.assert_eq(world.logged("warn"),
				{ "M.init() called more than once with the active dependencies — ignoring duplicate call." })
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	for name, arrange in pairs({
		["another state"] = function(world)
			return { buffer = "", llm_context_text = "", llm_context_mark = "" }, world.defaults
		end,
		["other defaults"] = function(world) return world.state, {} end,
	}) do
		helpers.it(name .. " is refused and the first one stays", function()
			with_world(function(world)
				helpers.assert_eq(world.bridge.init(arrange(world)), false)
				helpers.assert_eq(world.logged("error"),
					{ "M.init(): different dependencies are already active — replacement refused." })
				helpers.assert_eq(world.count("engine.init"), 0)
				helpers.assert_eq(world.bridge.init(world.state, world.defaults), true)
			end)
		end)
	end
end)

helpers.describe("AI bridge: what a start hands over", function()
	helpers.it("the configured context length limits the AI context", function()
		with_world(function(world)
			world.on["engine.get_llm_runtime_setting"] = function(key)
				if key == "llm_context_length" then return true, 3000 end
				return false, nil
			end
			helpers.assert_eq(world.bridge.init(world.state, world.defaults), true)
			helpers.assert_eq(world.state.llm_context_capacity, 3000)
		end, UNSTARTED)
	end)

	helpers.it("a length the engine does not own, or cannot read, limits nothing", function()
		for _, answer in ipairs({ function() return false, 3000 end, function() error("settings broke") end }) do
			with_world(function(world)
				world.on["engine.get_llm_runtime_setting"] = answer
				helpers.assert_eq(world.bridge.init(world.state, world.defaults), true)
				helpers.assert_nil(world.state.llm_context_capacity)
			end, UNSTARTED)
		end
	end)

	helpers.it("the engine and the tooltip follow the live runtime guard", function()
		with_world(function(world)
			world.bridge.init(world.state, world.defaults)
			for _, port in ipairs({ "engine.set_runtime_guard", "tooltip.set_runtime_guard" }) do
				local calls = world.calls_of(port)
				helpers.assert_eq(#calls, 1, port)
				helpers.assert_eq(calls[1][1](), true)
				local safe = world.epoch
				world.quarantine()
				helpers.assert_eq(calls[1][1](), false, port .. " must see the action in flight")
				world.epoch = safe
			end
		end, UNSTARTED)
	end)

	helpers.it("an engine and a tooltip without the optional hooks still start", function()
		with_world(function(world)
			helpers.assert_eq(world.bridge.init(world.state, world.defaults), true)
			helpers.assert_eq(world.bridge.stop(), true)
		end, { init = false, without = {
			engine = { "set_runtime_guard", "get_llm_runtime_setting" },
			tooltip = { "set_runtime_guard", "set_accept_callback", "set_cancel_callback", "set_on_show_callback" },
		} })
	end)

	--- Whether a started bridge draws a row of the given kind.
	local function draws(defaults, kind)
		return with_world(function(world)
			helpers.assert_eq(world.bridge.init(world.state, defaults), true)
			world.on["expander.resolve_magic_action"] = function()
				local action = { kind = kind, typed = "btw", eff_repl = "by the way", eff_plain = "by the way",
					mapping = { star_base = "btw" } }
				return { winner = action, candidates = { action } }
			end
			world.state.buffer = "btw"
			world.bridge.update_preview("btw")
			world.turn()
			return world.count("tooltip.show_stacked") == 1
		end, UNSTARTED)
	end

	helpers.it("each preview toggle comes from its own default, and is on when unset", function()
		helpers.assert_eq(draws({}, "star"), true)
		helpers.assert_eq(draws({}, "autocorrect"), true)
		local star_off = { preview_star_enabled = false, preview_autocorrect_enabled = true }
		helpers.assert_eq(draws(star_off, "star"), false)
		helpers.assert_eq(draws(star_off, "autocorrect"), true)
		local autocorrect_off = { preview_star_enabled = true, preview_autocorrect_enabled = false }
		helpers.assert_eq(draws(autocorrect_off, "star"), true)
		helpers.assert_eq(draws(autocorrect_off, "autocorrect"), false)
	end)
end)
