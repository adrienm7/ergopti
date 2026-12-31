--- tests/unit/ai/engine/remote_api/test_remote_refusal_line_names_reason.lua

--- ==============================================================================
--- MODULE: Refusal Lines Name Their Reason (macOS)
--- DESCRIPTION:
--- A warmup started from inside the cancellation of an earlier one shares its
--- key read, so two answers may confirm the same backend. The backend is ready,
--- and no log line about a models answer leaves its reason empty.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")

helpers.describe("remote warmup: two answers of one backend", function()
	for _, case in ipairs({
		{ provider = "openai", body = { data = { { id = "m" } } } },
		{ provider = "backboard", body = { assistant_id = "one" } },
	}) do
		helpers.it("leaves no reason empty for " .. case.provider, function()
			World.with(nil, function(world)
				local entry = { id = "a", provider = case.provider, token = "keychain:old", model = "openai/m" }
				world.select(entry)
				world.clients.warmup.immediate = { ok = true, status = 200, body = world.encode(case.body), headers = {} }
				world.remote.warmup("m", "p")
				world.reads[1].on_cancel = function()
					entry.token = "keychain:new"
					world.remote.warmup("m", "p")
				end
				helpers.assert_eq(world.remote.warmup("m", "p"), true)
				helpers.assert_eq(#world.reads, 2, "both warmups wait for one read")
				world.reads[2].done(true, "clear")
				helpers.assert_eq(world.remote.is_ready(), true)
				for _, line in ipairs(world.logs) do
					helpers.assert_nil(line.text:find("reason=)", 1, true), line.text)
				end
			end)
		end)
	end
end)

return true
