--- tests/unit/shortcuts/actions/test_daemon_action_gates.lua

--- ==============================================================================
--- MODULE: Daemon Action Handlers And AI Gate Tests
--- DESCRIPTION:
--- The one handler table the daemon builds (no id answered twice), and which
--- bindings stay unarmed while the AI is switched off.
--- ==============================================================================

local helpers = require("tests.helpers")

local Handlers = require("shortcuts.engine.action_handlers")
local AiActions = require("shortcuts.engine.ai_actions")

local ENGINE = "ai.engine.prediction.engine"

local function provider(handlers)
	return { action_handlers = function() return handlers end }
end

local function with_engine(engine, body)
	local saved = package.loaded[ENGINE]
	package.loaded[ENGINE] = engine
	local ok, err = pcall(body)
	package.loaded[ENGINE] = saved
	if not ok then error(err, 0) end
end

helpers.describe("daemon action handlers", function()

	helpers.it("daemon-handlers: the three providers make one table", function()
		local a, b, c = function() end, function() end, function() end
		local script = { script_quit = a }
		local composed = Handlers.compose(script, provider({ selection_lowercase = b }), provider({ llm_predict = c }))
		helpers.assert_eq(composed.script_quit, a)
		helpers.assert_eq(composed.selection_lowercase, b)
		helpers.assert_eq(composed.llm_predict, c)
		helpers.assert_eq(script, { script_quit = a }, "the script table is not changed")
	end)

	helpers.it("daemon-handlers: a provider that could not load contributes nothing", function()
		local a, b = function() end, function() end
		helpers.assert_eq(Handlers.compose({ one = a }, nil, nil), { one = a })
		helpers.assert_eq(Handlers.compose({ one = a }, nil, provider({ two = b })), { one = a, two = b },
			"an absent shortcuts manager does not hide the prediction engine")
		helpers.assert_eq(Handlers.compose({}, provider({ two = b }), nil), { two = b })
	end)

	helpers.it("daemon-handlers: a wiring error is raised at boot", function()
		local noop = function() end
		local function refusal(...)
			local ok, err = pcall(Handlers.compose, ...)
			helpers.assert_eq(ok, false)
			return err
		end
		helpers.assert_contains(refusal(nil), "need the script-control handler table")
		helpers.assert_contains(refusal({}, {}, nil), "the shortcuts manager does not expose action_handlers()")
		helpers.assert_contains(refusal({}, nil, {}), "the prediction engine does not expose action_handlers()")
		helpers.assert_contains(refusal({ x = noop }, provider({ x = noop }), nil),
			"action 'x' has two daemon handlers")
		helpers.assert_contains(refusal({}, provider({ y = noop }), provider({ y = noop })),
			"action 'y' has two daemon handlers")
	end)

end)

helpers.describe("AI action gate", function()

	helpers.it("ai-gate: only llm_ identifiers are AI actions", function()
		helpers.assert_eq(AiActions.is_ai_action("llm_predict"), true)
		helpers.assert_eq(AiActions.is_ai_action("llm_"), true)
		helpers.assert_eq(AiActions.is_ai_action("open_llm_page"), false)
		helpers.assert_eq(AiActions.is_ai_action("llm"), false)
		helpers.assert_eq(AiActions.is_ai_action(nil), false)
		helpers.assert_eq(AiActions.is_ai_action(7), false)
	end)

	helpers.it("ai-gate: the engine's switch decides, and no engine means off", function()
		with_engine({ is_enabled = function() return true end }, function()
			helpers.assert_eq(AiActions.off(), false)
			helpers.assert_eq(AiActions.blocked("llm_predict"), false)
			helpers.assert_eq(AiActions.blocked("copy"), false)
		end)
		for _, engine in ipairs({
			{ is_enabled = function() return false end },
			{ is_enabled = function() return "yes" end },
			{ is_enabled = function() return nil end },
			{},
			{ is_enabled = true },
			true,
		}) do
			with_engine(engine, function()
				helpers.assert_eq(AiActions.off(), true)
				helpers.assert_eq(AiActions.blocked("llm_predict"), true)
				helpers.assert_eq(AiActions.blocked("copy"), false, "an ordinary action is never held")
			end)
		end
		with_engine(nil, function()
			helpers.assert_eq(AiActions.off(), true)
			helpers.assert_nil(package.loaded[ENGINE], "asking does not load the engine")
		end)
	end)

end)
