--- tests/hardware/ai/run_ollama_live.lua

--- ==============================================================================
--- MODULE: AI Predictions Against A Real Ollama
--- DESCRIPTION:
--- Every other AI test scripts the server. This one asks a running Ollama with
--- a real model, through the production modules and the real curl transport:
---   1. the installed-model list the menu shows (/api/tags);
---   2. a model download through the model browser's path (/api/pull), which
---      had never worked on Linux;
---   3. model presence before inference, including a genuinely absent tag;
---   4. predictions from the engine, streamed, parsed and offered, as typing
---      would ask for them;
---   5. the remote-API backend and its "Test" probe, pointed at Ollama's own
---      OpenAI-compatible endpoint, which speaks the dialect Cerebras does.
---
--- Usage (from the driver root, with lua-luv installed and Ergopti's own Ollama
--- serving on llm_ollama_owned_port; a user's Ollama on the stock port is never used):
---   luajit tests/hardware/ai/run_ollama_live.lua <model-tag>
--- Exit 0 = all five verified; 1 = a failure; 2 = no environment.
--- ==============================================================================

local MODEL = arg[1]
if not MODEL or MODEL == "" then
	io.stderr:write("usage: run_ollama_live.lua <model-tag>\n")
	os.exit(2)
end

local ok_luv, luv = pcall(require, "luv")
if not ok_luv then
	io.stderr:write("ENVIRONMENT: lua-luv is missing\n")
	os.exit(2)
end

-- The privacy gate needs a desktop; this test is about the backend, so the
-- focused field is declared an ordinary one.
package.loaded["platform.focus.secure_field_detector"] = {
	isSecureField = function() return false end,
	isSecureApp = function() return false end,
	isUrlBar = function() return false end,
}

local failures = {}
local function check(condition, message)
	print(string.format("  %s %s", condition and "ok  " or "FAIL", message))
	if not condition then failures[#failures + 1] = message end
end

--- Runs the event loop until done() is true or the deadline passes.
--- @param seconds number
--- @param done function
--- @return boolean
local function run_until(seconds, done)
	local deadline = luv.now() + seconds * 1000
	local timer = luv.new_timer()
	luv.timer_start(timer, 50, 50, function()
		if done() or luv.now() > deadline then luv.stop() end
	end)
	luv.run()
	luv.timer_stop(timer)
	luv.close(timer)
	luv.run("nowait")
	return done() == true
end




-- =========================================
-- =========================================
-- ======= 1/ Installed models =============
-- =========================================
-- =========================================

print("=== 1/ the models Ollama reports ===")
require("tests.support.live_preferences").ensure_directory()
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local Profiles = require("ai.engine.settings.profiles")
Profiles.init({})
assert(Profiles.enable() == true, "the live prediction fixture must explicitly grant AI consent")
-- The inventory is acquired off the event loop: a refresh only reserves the
-- request, so the listing is read once that owned request has settled.
Profiles.refresh_models()
check(Profiles.model_inventory_pending(), "the inventory request is dispatched")
check(run_until(10, function() return not Profiles.model_inventory_pending() end),
	"the inventory request settles asynchronously")
local models = Profiles.get_cached_models()
local listed = false
for _, name in ipairs(models) do if name == MODEL then listed = true end end
check(listed, string.format("the model list holds %s (%d model(s))", MODEL, #models))
check(Profiles.set_model(MODEL) == true, "the model can be selected")




-- =========================================
-- =========================================
-- ======= 2/ Model download ===============
-- =========================================
-- =========================================

print("=== 2/ a download through the model browser's path ===")
local window = { updates = 0 }
package.loaded["updater.ui.download_window.bridge"] = {
	show = function() return 1 end,
	update = function() window.updates = window.updates + 1; return true end,
	complete = function(_, succeeded) window.completed = succeeded; return true end,
	focus = function() return true end,
	close = function() return true end,
}
local Download = require("ai.engine.local_servers.model_download")
local pulled = nil
local started = Download.start(Profiles.get_base_url(), MODEL, MODEL, function(succeeded) pulled = succeeded end)
check(started == true, "the pull request is dispatched")
run_until(120, function() return pulled ~= nil end)
check(pulled == true, "Ollama confirms the model through /api/pull")





-- ===========================================
-- ===========================================
-- ======= 3/ Model presence admission =======
-- ===========================================
-- ===========================================

print("=== 3/ local model admission before inference ===")
local Ollama = require("ai.engine.api.api_ollama")
local Http = require("core.network.adapters.http_client")
local native_post = Http.postStream
local inference_posts = 0
Http.postStream = function(...)
	inference_posts = inference_posts + 1
	return native_post(...)
end
local verified, verify_err, verified_done = nil, nil, 0
Ollama.chat(Profiles.get_base_url(), MODEL, { { role = "user", content = "Say ready." } },
	{ stream = false, max_tokens = 24, verify_local_model = true }, nil, function(text, err)
		verified, verify_err = text, err
		verified_done = verified_done + 1
	end)
check(run_until(120, function() return verified ~= nil end), "the acknowledged-model request settles asynchronously")
check(verify_err == nil and type(verified) == "string" and verified ~= "", "the installed model actually answers")
check(verified_done == 1, "the installed-model request completes exactly once")
check(inference_posts == 1, "only the acknowledged model reaches the inference transport")
local MISSING_MODEL = "ergopti-test-missing-model:never-pulled"
local missing_listed = false
for _, name in ipairs(models) do if name == MISSING_MODEL then missing_listed = true end end
check(not missing_listed, "the missing-model fixture is independently absent from the native listing")
local missing_err, missing_done = nil, 0
Ollama.chat(Profiles.get_base_url(), MISSING_MODEL, { { role = "user", content = "private request" } },
	{ verify_local_model = true }, nil, function(_, err)
		missing_err = err
		missing_done = missing_done + 1
	end)
check(run_until(10, function() return missing_done > 0 end), "the absent-model preflight completes asynchronously")
check(missing_done == 1, "the absent-model request completes exactly once")
check(type(missing_err) == "table" and missing_err.reason == "model_missing"
	and missing_err.model == MISSING_MODEL, "the native tags receipt names the missing model")
check(inference_posts == 1, "an absent model never transmits the private inference body")
Http.postStream = native_post





-- =========================================
-- =========================================
-- ======= 4/ Predictions ==================
-- =========================================
-- =========================================

print("=== 4/ predictions from the engine ===")
local offered, final = {}, nil
local Engine = require("ai.engine.prediction.engine")
Engine.init({ focus_id = function() return "owned-ollama-target" end,
	overlay = {
		show = function(candidates, meta)
			offered = candidates
			if meta and meta.loading == false then final = candidates end
			return true
		end,
		hide = function() return true end,
	},
})
assert(Engine.set_backend("ollama") == true, "the live backend must be selected durably")
local context = "Bonjour à tous, je voulais vous dire que"
Engine.predict(context, { app_id = "live-test", input_chars = 0 })
run_until(180, function() return final ~= nil end)
check(final ~= nil, "the request completes")
check(#offered > 0, string.format("%d prediction(s) offered", #offered))
for index, candidate in ipairs(offered) do
	print(string.format("       %d. %q (deletes %d)", index, candidate.to_type, candidate.deletes or 0))
end




-- =========================================
-- =========================================
-- ======= 5/ The remote backend ===========
-- =========================================
-- =========================================

print("=== 5/ the remote-API backend on Ollama's OpenAI endpoint ===")
local Remote = require("ai.engine.api.api_remote")
local entry = {
	id = "ollama-openai", provider = "openai_compat", label = "Ollama (OpenAI)",
	token = "ollama", model = MODEL, base_url = Profiles.get_base_url() .. "/v1",
}
local tested = nil
Remote.test(entry, function(succeeded, detail, elapsed_ms)
	tested = { ok = succeeded, detail = detail, ms = elapsed_ms }
end)
run_until(120, function() return tested ~= nil end)
check(tested ~= nil and tested.ok, string.format("the connectivity probe is answered (%s)",
	tested and tostring(tested.detail):sub(1, 80) or "no answer"))

local remote_text, remote_err = nil, nil
Remote.chat(entry, nil, {
	{ role = "system", content = "Continue the user's sentence with a few words." },
	{ role = "user", content = context },
}, { temperature = 0.2, max_tokens = 30 }, nil, function(text, err) remote_text, remote_err = text, err end)
run_until(120, function() return remote_text ~= nil end)
check(remote_err == nil and type(remote_text) == "string" and remote_text ~= "",
	string.format("a completion comes back: %q", tostring(remote_text or remote_err)))

if #failures > 0 then
	print(string.format("FAIL %d check(s) failed", #failures))
	os.exit(1)
end
print("ok   Ollama answered every path")
os.exit(0)
