--- tests/unit/ai/ui/menu/root/test_creation_identity.lua

--- ==============================================================================
--- MODULE: AI Menu Creation Identity
--- DESCRIPTION:
--- Creating the menu commits the backend, then the model, then the profiles. A
--- refusal at any step gives back the identities it had taken, unless a
--- successor already replaced them, and leaves no menu behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

local NO_BACKEND_COMMIT = "LLM menu creation refused: backend identity did not commit (%s)."

--- Raises a plain message, without a source position.
local function raising(message)
	return function() error(message, 0) end
end

--- Asserts that nothing was created and what the menu said about it.
--- @param world table
--- @param errors string[] Exact error lines.
local function assert_refused(world, errors)
	helpers.assert_eq(world.handler, {})
	helpers.assert_eq(world.logged("error"), errors)
	helpers.assert_eq(world.menu.active_models_manager(), nil)
	helpers.assert_eq(world.count("startup.new"), 0)
end

--- Creates a menu that must refuse.
--- @param options table with_root options.
--- @param errors string[] Exact error lines.
--- @param identity table { backend, model } left live.
--- @param check function|nil Further assertions on the world.
local function refuses(options, errors, identity, check)
	with_root(options, function(world)
		assert_refused(world, errors)
		helpers.assert_eq({ world.runtime.backend, world.runtime.model }, identity)
		if check then check(world) end
	end)
end





-- ===================================
-- ===================================
-- ======= 1/ Backend Identity =======
-- ===================================
-- ===================================

helpers.describe("AI menu creation: backend identity", function()
	helpers.it("needs the driver's owners", function()
		with_root({ create = false }, function(world)
			helpers.assert_eq(world.menu.create(nil), {})
			helpers.assert_eq(world.count("engine.set_backend"), 0)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	for _, case in ipairs({ { true, "mlx" }, { false, "ollama" } }) do
		helpers.it("migrates the old llm_use_mlx = " .. tostring(case[1]), function()
			with_root({ state = { llm_use_mlx = case[1], llm_backend = "stale" } }, function(world)
				helpers.assert_eq(world.state.llm_backend, case[2])
				helpers.assert_eq(world.state.llm_use_mlx, nil)
				helpers.assert_eq(world.runtime.backend, case[2])
				helpers.assert_eq(world.count("engine.set_llm_model_" .. case[2]), 1)
			end)
		end)
	end

	helpers.it("falls back to the default backend", function()
		with_root({ create = false }, function(world)
			world.state.llm_backend = nil
			world.menu.DEFAULT_STATE.llm_backend = "default-backend"
			world.create()
			helpers.assert_eq(world.state.llm_backend, "default-backend")
			helpers.assert_eq(world.runtime.backend, "default-backend")
		end)
	end)

	helpers.it("takes no identity it could not give back", function()
		refuses({ prepare = function(world) world.engine.get_backend = nil end },
			{ "LLM menu creation refused: current backend identity getter is unavailable." },
			{ "previous-backend", "previous-model" },
			function(world) helpers.assert_eq(world.count("engine.set_backend"), 0) end)
		for _, answer in ipairs({ raising("lost"), 12 }) do
			refuses({ answers = { ["engine.get_backend"] = answer } },
				{ "LLM menu creation refused: current backend identity could not be captured." },
				{ "previous-backend", "previous-model" },
				function(world) helpers.assert_eq(world.count("engine.set_backend"), 0) end)
		end
	end)
end)

helpers.describe("AI menu creation: refused backend", function()
	helpers.it("gives the backend back when its setter commits then refuses", function()
		for _, case in ipairs({ { false, "false" }, { "no", "no" } }) do
			refuses({ answers = { ["engine.set_backend"] = nil }, prepare = function(world)
				world.answers["engine.set_backend"] = function(value)
					world.runtime.backend = value
					return value == "previous-backend" or case[1]
				end
			end }, { NO_BACKEND_COMMIT:format(case[2]) }, { "previous-backend", "previous-model" }, function(world)
				helpers.assert_eq({ world.calls("engine.set_backend")[1][1], world.calls("engine.set_backend")[2][1] },
					{ "ollama", "previous-backend" })
				helpers.assert_eq(world.count("models.new"), 0)
				helpers.assert_eq(world.logged("debug"), {}, "the health is reset only for a committed backend")
			end)
		end
	end)

	helpers.it("writes nothing back when the refused setter changed nothing", function()
		refuses({ answers = { ["engine.set_backend"] = raising("busy") } },
			{ "LLM menu creation refused: backend identity did not commit (busy <traceback>" },
			{ "previous-backend", "previous-model" },
			function(world) helpers.assert_eq(world.count("engine.set_backend"), 1) end)
	end)

	helpers.it("yields to a backend another owner set meanwhile", function()
		refuses({ prepare = function(world)
			world.answers["engine.set_backend"] = function() world.runtime.backend = "successor"; return false end
		end }, { NO_BACKEND_COMMIT:format("false") }, { "successor", "previous-model" }, function(world)
			helpers.assert_eq(world.count("engine.set_backend"), 1)
			helpers.assert_eq(world.logged("warn"),
				{ "LLM backend startup compensation yielded to direct successor 'successor'." })
		end)
	end)

	helpers.it("says when the backend could not be given back", function()
		refuses({ prepare = function(world)
			world.answers["engine.set_backend"] = function(value)
				if value == "ollama" then world.runtime.backend = value end
				return "stuck"
			end
		end }, { "LLM backend startup compensation did not commit: stuck.", NO_BACKEND_COMMIT:format("stuck"),
			"LLM backend startup rollback did not commit." }, { "ollama", "previous-model" })
	end)

	helpers.it("says when the setter raises while giving the backend back", function()
		refuses({ prepare = function(world)
			world.answers["engine.set_backend"] = function(value)
				if value ~= "ollama" then error("gone", 0) end
				world.runtime.backend = value
				return false
			end
		end }, { "LLM backend startup compensation did not commit: gone <traceback>", NO_BACKEND_COMMIT:format("false"),
			"LLM backend startup rollback did not commit." }, { "ollama", "previous-model" })
	end)
end)

helpers.describe("AI menu creation: unreadable backend", function()
	helpers.it("says when the live backend can no longer be read", function()
		for _, second in ipairs({ raising("unreadable"), function() return nil end }) do
			local reads = 0
			refuses({ answers = { ["engine.set_backend"] = false, ["engine.get_backend"] = function()
				reads = reads + 1
				if reads == 1 then return "previous-backend" end
				return second()
			end } }, { "LLM backend startup compensation could not observe its live identity.",
				NO_BACKEND_COMMIT:format("false"), "LLM backend startup rollback did not commit." },
				{ "previous-backend", "previous-model" })
		end
	end)

	for _, missing in ipairs({ "get_backend", "set_backend" }) do
		helpers.it("says when " .. missing .. " disappeared before the backend is given back", function()
			refuses({ prepare = function(world)
				world.answers["engine.set_backend"] = function(value)
					world.runtime.backend = value
					world.engine[missing] = nil
					return false
				end
			end }, { "LLM backend startup compensation is unavailable.", NO_BACKEND_COMMIT:format("false"),
				"LLM backend startup rollback did not commit." }, { "ollama", "previous-model" })
		end)
	end
end)





-- =================================
-- =================================
-- ======= 2/ Model Identity =======
-- =================================
-- =================================

local PRESETS = {
	{ families = {
		{ models = { { name = "Other" }, { repo = "Gemma 3" }, { name = 5 }, {} } },
		{ models = { { name = "gemma" } } },
		{},
	} },
	{},
}

helpers.describe("AI menu creation: model identity", function()
	helpers.it("reads the current model before taking a new one", function()
		refuses({ prepare = function(world) world.engine.get_current_model = nil end },
			{ "LLM menu creation refused: current model identity getter is unavailable." },
			{ "previous-backend", "previous-model" },
			function(world) helpers.assert_eq(world.count("models.new"), 0) end)
		for _, answer in ipairs({ raising("lost"), 12 }) do
			refuses({ answers = { ["engine.get_current_model"] = answer } },
				{ "LLM menu creation refused: current model identity could not be captured." },
				{ "previous-backend", "previous-model" },
				function(world) helpers.assert_eq(world.count("models.new"), 0) end)
		end
	end)

	helpers.it("shows the preset whose backend name is the stored one", function()
		for _, backend in ipairs({ "ollama", "mlx" }) do
			with_root({ state = { llm_backend = backend }, answers = {
				["models.get_presets"] = function() return PRESETS end,
				["models.get_actual_model_name"] = function(name) return name == "Gemma 3" and "gemma" or name end,
			} }, function(world)
				helpers.assert_eq(world.runtime.model, "gemma")
				helpers.assert_eq(world.calls("engine.set_llm_model_" .. backend)[1][1], "gemma")
				helpers.assert_eq(world.count("engine.set_llm_model_" .. (backend == "mlx" and "ollama" or "mlx")), 0)
				helpers.assert_eq(world.state.llm_model, "Gemma 3")
				helpers.assert_eq(world.state["llm_model_" .. backend], "Gemma 3")
				helpers.assert_eq(world.state["llm_model_" .. (backend == "mlx" and "ollama" or "mlx")], nil)
				helpers.assert_eq(world.last("keymap.set_llm_display_model_name")[1], "Gemma 3")
				helpers.assert_eq(world.last("switcher.get_model_power_level")[1], "Gemma 3")
				helpers.assert_eq(world.state.llm_model_power, 7)
				helpers.assert_eq(world.logged("debug"), { "Invalidated LLM health status.",
					"Correcting model name on startup (backend->display): 'gemma' -> 'Gemma 3'.",
					"Resolving model name on startup: 'Gemma 3' -> 'gemma'.", "Model power on startup: 7." })
			end)
		end
	end)

	helpers.it("keeps the stored name when no preset resolves to it", function()
		for _, presets in ipairs({ PRESETS, "unreadable" }) do
			with_root({ answers = { ["models.get_presets"] = function() return presets end } }, function(world)
				helpers.assert_eq(world.state.llm_model, "gemma")
				helpers.assert_eq(world.logged("debug")[2], "Resolving model name on startup: 'gemma' -> 'gemma'.")
			end)
		end
	end)

	helpers.it("refuses a missing model setter and gives the backend back", function()
		refuses({ prepare = function(world) world.engine.set_llm_model_ollama = nil end },
			{ "LLM menu creation refused: model identity setter is unavailable." },
			{ "previous-backend", "previous-model" })
	end)
end)

helpers.describe("AI menu creation: refused model", function()
	helpers.it("gives both identities back when the model setter refuses", function()
		refuses({ prepare = function(world)
			world.answers["engine.set_llm_model_ollama"] = function(value)
				world.runtime.model = value
				return value == "previous-model" or 1
			end
		end }, { "LLM menu creation refused: model identity did not commit (1); rollback=true." },
			{ "previous-backend", "previous-model" },
			function(world) helpers.assert_eq(world.count("settings.new"), 0) end)
	end)

	helpers.it("gives the backend back when the model setter raises", function()
		refuses({ answers = { ["engine.set_llm_model_ollama"] = raising("no model") } },
			{ "LLM menu creation refused: model identity did not commit (no model <traceback>" },
			{ "previous-backend", "previous-model" })
	end)

	helpers.it("keeps the backend for a model another owner set meanwhile", function()
		refuses({ prepare = function(world)
			world.answers["engine.set_llm_model_ollama"] = function() world.runtime.model = "successor"; return false end
		end }, { "LLM menu creation refused: model identity did not commit (false); rollback=true." },
			{ "ollama", "successor" }, function(world)
				helpers.assert_eq(world.logged("warn"),
					{ "LLM model startup compensation yielded to direct successor 'successor'." })
			end)
	end)

	helpers.it("still gives the backend back when the live model cannot be read again", function()
		local cases = {
			{ function(world) world.engine.get_current_model = nil end, "is unavailable." },
			{ function(world) world.answers["engine.get_current_model"] = raising("unreadable") end,
				"could not observe its live identity." },
		}
		for _, case in ipairs(cases) do
			refuses({ prepare = function(world)
				world.answers["engine.set_llm_model_ollama"] = function() case[1](world); return false end
			end }, { "LLM model startup compensation " .. case[2],
				"LLM menu creation refused: model identity did not commit (false); rollback=false." },
				{ "previous-backend", "previous-model" })
		end
	end)

	helpers.it("reports a model that could not be given back, and still gives the backend back", function()
		refuses({ prepare = function(world)
			world.answers["engine.set_llm_model_ollama"] = function(value)
				if value == "gemma" then world.runtime.model = value end
				return false
			end
		end }, { "LLM model startup compensation did not commit: false.",
			"LLM menu creation refused: model identity did not commit (false); rollback=false." },
			{ "previous-backend", "gemma" })
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ No Model And Names =======
-- =====================================
-- =====================================

helpers.describe("AI menu creation: no model", function()
	helpers.it("clears the live model, its name and its power", function()
		with_root({ state = { llm_model = "", llm_model_power = 4 } }, function(world)
			helpers.assert_eq(world.calls("keymap.set_llm_model")[1][1], "")
			helpers.assert_eq(world.runtime.model, "")
			helpers.assert_eq(world.last("keymap.set_llm_display_model_name")[1], "")
			helpers.assert_eq(world.state.llm_model_power, nil)
			helpers.assert_eq(world.count("models.get_presets"), 0)
		end)
	end)

	helpers.it("logs a refused empty name without losing the menu", function()
		with_root({ state = { llm_model = "" }, answers = {
			["keymap.set_llm_display_model_name"] = raising("no label") } }, function(world)
			helpers.assert_type(world.handler.build_item, "function")
			helpers.assert_eq(world.logged("error"),
				{ "pcall 'keymap.set_llm_display_model_name(No Model)' failed: no label" })
		end)
	end)

	helpers.it("needs its setter", function()
		for _, remove in ipairs({ function(world) world.keymap.set_llm_model = nil end,
			function(world) world.deps.keymap = nil end }) do
			refuses({ state = { llm_model = "" }, prepare = remove },
				{ "LLM menu creation refused: No Model setter is unavailable." }, { "previous-backend", "previous-model" })
		end
	end)

	helpers.it("gives both identities back when its setter refuses", function()
		refuses({ state = { llm_model = "" }, prepare = function(world)
			world.answers["keymap.set_llm_model"] = function(value)
				world.runtime.model = value
				return value == "previous-model"
			end
		end }, { "LLM menu creation refused: No Model identity did not commit (false); rollback=true." },
			{ "previous-backend", "previous-model" })
		refuses({ state = { llm_model = "" }, answers = { ["keymap.set_llm_model"] = raising("locked") } },
			{ "LLM menu creation refused: No Model identity did not commit (locked <traceback>" },
			{ "previous-backend", "previous-model" })
	end)

	helpers.it("keeps the backend for a model another owner set meanwhile", function()
		refuses({ state = { llm_model = "" }, prepare = function(world)
			world.answers["keymap.set_llm_model"] = function() world.runtime.model = "successor"; return false end
		end }, { "LLM menu creation refused: No Model identity did not commit (false); rollback=true." },
			{ "ollama", "successor" }, function(world)
				helpers.assert_eq(world.logged("warn"),
					{ "No Model startup compensation yielded to direct successor 'successor'." })
			end)
	end)

	helpers.it("names no model at all when none was ever stored", function()
		with_root({ prepare = function(world)
			world.state.llm_model = nil
			world.engine.get_current_model = nil
		end }, function(world)
			helpers.assert_type(world.handler.build_item, "function")
			helpers.assert_eq(world.runtime.model, "previous-model")
			helpers.assert_eq(world.count("keymap.set_llm_display_model_name"), 0)
			helpers.assert_eq(world.count("switcher.get_model_power_level"), 0)
		end)
	end)

	helpers.it("creates the menu without a name publisher", function()
		for _, model in ipairs({ "gemma", "" }) do
			with_root({ state = { llm_model = model },
				prepare = function(world) world.keymap.set_llm_display_model_name = nil end }, function(world)
				helpers.assert_type(world.handler.build_item, "function")
				helpers.assert_eq(world.logged("error"), {})
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 4/ Profiles Identity =======
-- ====================================
-- ====================================

local NO_PROFILES = "LLM menu creation refused: initial profile identities did not commit."

helpers.describe("AI menu creation: profiles", function()
	helpers.it("gives both identities back when the profiles do not commit", function()
		for _, answer in ipairs({ raising("bad profile"), "refused", function() return {} end }) do
			refuses({ answers = { ["profiles.new"] = answer } }, { NO_PROFILES },
				{ "previous-backend", "previous-model" }, function(world)
					helpers.assert_eq(world.count("keymap.set_llm_display_model_name"), 0,
						"a refused menu publishes no model name")
				end)
		end
	end)

	helpers.it("gives a cleared model back through the setter that cleared it", function()
		refuses({ state = { llm_model = "" }, answers = { ["profiles.new"] = false } }, { NO_PROFILES },
			{ "previous-backend", "previous-model" })
	end)

	helpers.it("gives the backend back when no model was taken", function()
		refuses({ prepare = function(world) world.state.llm_model = nil end, answers = { ["profiles.new"] = false } },
			{ NO_PROFILES }, { "previous-backend", "previous-model" }, function(world)
				helpers.assert_eq(world.count("engine.set_llm_model_ollama"), 0)
			end)
	end)

	helpers.it("keeps the backend for a model another owner set meanwhile", function()
		refuses({ prepare = function(world)
			world.answers["profiles.new"] = function() world.runtime.model = "successor"; return nil end
		end }, { NO_PROFILES }, { "ollama", "successor" }, function(world)
			helpers.assert_eq(world.logged("warn"),
				{ "LLM model startup compensation yielded to direct successor 'successor'." })
		end)
	end)

	helpers.it("receives the shortcut and setting owners of this menu", function()
		with_root({}, function(world)
			local call = world.last("profiles.new")
			helpers.assert_true(call[1] == world.deps and call[2] == world.models)
			helpers.assert_eq(world.deps.apply_llm_profile_shortcut, world.trigger.apply_llm_profile_shortcut)
			helpers.assert_eq(world.deps.apply_setting_transaction, world.settings.apply_setting_transaction)
			helpers.assert_eq(world.order({ "trigger.new", "profiles.new", "keymap.set_llm_display_model_name" }),
				{ "trigger.new", "profiles.new", "keymap.set_llm_display_model_name" })
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 5/ Reentrant Menu =======
-- =================================
-- =================================

helpers.describe("AI menu creation: one at a time", function()
	helpers.it("refuses a menu created inside another one's creation", function()
		local nested
		with_root({ prepare = function(world)
			world.answers["models.new"] = function()
				nested = nested or world.menu.create(world.deps)
				return world.models
			end
		end }, function(world)
			helpers.assert_eq(nested, {})
			helpers.assert_eq(world.logged("warn"),
				{ "LLM menu creation refused inside an active startup identity boundary." })
			helpers.assert_type(world.handler.build_item, "function")
			helpers.assert_eq(world.count("engine.set_backend"), 1)
			helpers.assert_type(world.create().build_item, "function", "the boundary is open again")
		end)
	end)

	helpers.it("contains a creation that raises and opens the boundary again", function()
		with_root({ answers = { ["settings.new"] = raising("settings broke") } }, function(world)
			assert_refused(world,
				{ "LLM menu creation failed inside its identity boundary: settings broke <traceback>" })
			world.answers["settings.new"] = nil
			helpers.assert_type(world.create().build_item, "function")
			helpers.assert_eq(world.logged("warn"), {})
		end)
	end)

	helpers.it("keeps the last committed models manager after a refusal", function()
		with_root({}, function(world)
			local first = world.models
			world.answers["models.new"] = function() return setmetatable({}, { __index = first }) end
			world.answers["profiles.new"] = false
			helpers.assert_eq(world.create(), {})
			helpers.assert_true(world.menu.active_models_manager() == first)
		end)
	end)
end)
