--- tests/unit/ai/ui/menu/api_panel/test_local_server_apply.lua

--- ==============================================================================
--- MODULE: API Panel Local Server Settings
--- DESCRIPTION:
--- apply_local_server: what waits before an entry exists, how a model choice
--- creates or updates the server's one entry, which runtime parts follow it,
--- and what a refused or superseded save leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry
local logged = world_lib.logged

local DEFAULT = "http://127.0.0.1:1234/v1"

local function descriptor()
	return { id = "lmstudio", label = "LM Studio", base_url = DEFAULT, auth = "optional" }
end

local function options(extra)
	local o = { servers = { lmstudio = descriptor() }, server_entry_ids = { lmstudio = "local-lmstudio" },
		entries = { E("cloud", "openai", "c") }, active = "cloud" }
	for k, v in pairs(extra or {}) do o[k] = v end
	return o
end

local function run(extra, scenario)
	world_lib.run(options(extra), function(w)
		w.servers_module = require("ai.engine.local_servers.local_servers")
		w.done = {}
		function w.apply(fields, admission)
			return w.panel.apply_local_server(w.ctx, "lmstudio", fields,
				function(ok) w.done[#w.done + 1] = ok end, admission)
		end
		scenario(w)
	end)
end

local function stored(w) return { entries = { E("cloud"), E("local-lmstudio", "lmstudio", "m1", "tk", "") },
	active = "cloud" } end

helpers.describe("API panel local server settings", function()
	helpers.it("rejects a foreign server or missing fields", function()
		run({}, function(w)
			for _, args in ipairs({ { "nope", {} }, { "lmstudio", "x" } }) do
				local ok, err = pcall(w.panel.apply_local_server, w.ctx, args[1], args[2])
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("a local server id and fields are required", 1, true) ~= nil)
			end
		end)
	end)

	helpers.it("holds the address and key until a model creates the entry", function()
		run({}, function(w)
			helpers.assert_eq(w.apply({ base_url = "http://localhost:99/v1", token = "t" }), true)
			helpers.assert_eq(w.done, { true })
			helpers.assert_eq(#w.persists, 0)
			helpers.assert_eq(w.servers_module.pending("lmstudio"), { base_url = "http://localhost:99/v1", token = "t" })
			helpers.assert_eq(w.apply({ model = "m1" }), true)
			helpers.assert_eq(w.entries[2], { id = "local-lmstudio", provider = "lmstudio",
				base_url = "http://localhost:99/v1", token = "t", model = "m1" })
			helpers.assert_eq(w.entries[1].id, "cloud")
			helpers.assert_eq(w.servers_module.pending("lmstudio"), {}, "forgotten once stored")
			helpers.assert_eq(w.done, { true, true })
		end)
	end)

	helpers.it("stores the default address as empty", function()
		run({}, function(w)
			w.apply({ base_url = DEFAULT })
			helpers.assert_eq(w.servers_module.pending("lmstudio").base_url, "")
		end)
		run(stored(), function(w)
			w.apply({ base_url = DEFAULT })
			helpers.assert_eq(w.entries[2].base_url, "")
		end)
		run({ entries = { E("local-lmstudio", "openai_compat", "m", "k", DEFAULT) }, active = "" }, function(w)
			w.apply({ base_url = DEFAULT })
			helpers.assert_eq(w.entries[1].base_url, DEFAULT, "a generic entry keeps its explicit address")
		end)
	end)

	helpers.it("creates the entry, makes it active, warms it up and redraws", function()
		run({}, function(w)
			helpers.assert_eq(w.apply({ model = "m1" }), true)
			helpers.assert_eq(w.events, { "reset", "set_entries", "set_active:local-lmstudio", "persist",
				"warmup:local_server", "update" })
			helpers.assert_eq(w.ctx.state.llm_model, "m1")
			helpers.assert_eq(w.persists[1].options, nil)
			helpers.assert_eq(w.done, { true })
			helpers.assert_true(logged(w, "info"):find("'lmstudio' entry stored (model m1)", 1, true) ~= nil)
			helpers.assert_eq(logged(w, "error"), "")
		end)
	end)

	helpers.it("leaves the runtime to the backend switch when another backend serves", function()
		run({}, function(w)
			w.ctx.state.llm_backend = "ollama"
			w.apply({ model = "m1" })
			helpers.assert_eq(w.resets, 0)
			helpers.assert_eq(w.ctx.state.llm_model, "old-model")
			helpers.assert_eq(w.warmups, {})
			helpers.assert_eq(w.active, "local-lmstudio")
			helpers.assert_eq(w.done, { true })
		end)
	end)
end)

helpers.describe("API panel local server settings (2)", function()
	helpers.it("updates the existing entry in place and keeps its other fields", function()
		local o = stored()
		o.entries[2].extra = "kept"
		run(o, function(w)
			helpers.assert_eq(w.apply({ model = "m2" }), true)
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(w.entries[2], { id = "local-lmstudio", provider = "lmstudio", model = "m2", token = "tk",
				base_url = "", extra = "kept" })
			helpers.assert_eq(o.entries[2].model, "m1")
		end)
	end)

	helpers.it("changes only the key or address of an inactive entry without selecting it", function()
		run(stored(), function(w)
			helpers.assert_eq(w.apply({ token = "t2" }), true)
			helpers.assert_eq(w.active, "cloud")
			helpers.assert_eq(w.ctx.state.llm_model, "old-model")
			helpers.assert_eq(w.entries[2].token, "t2")
			helpers.assert_eq(w.persists[1].options, nil)
		end)
		local o = stored()
		o.active = "local-lmstudio"
		run(o, function(w)
			w.apply({ token = "t2" })
			helpers.assert_eq(w.active, "local-lmstudio")
			helpers.assert_eq(w.ctx.state.llm_model, "m1", "the active entry keeps the model slot")
		end)
	end)

	helpers.it("deletes the Keychain item of a removed key", function()
		run(stored(), function(w)
			w.apply({ token = "" })
			helpers.assert_eq(w.persists[1].options, { delete_entry_ids = { "local-lmstudio" } })
		end)
		run({ entries = { E("local-lmstudio", "lmstudio", "m1", "", "") }, active = "" }, function(w)
			w.apply({ token = "" })
			helpers.assert_eq(w.persists[1].options, nil, "there was no key to remove")
		end)
		run({}, function(w)
			w.apply({ model = "m", token = "" })
			helpers.assert_eq(w.persists[1].options, nil)
		end)
	end)

	helpers.it("refuses an address outside the server's affinity", function()
		run({ entries = { E("local-lmstudio", "openai", "m", "k", "http://127.0.0.1:9/v1") }, active = "" }, function(w)
			helpers.assert_eq(w.apply({ model = "x" }), false)
			helpers.assert_eq(w.done, { false })
			helpers.assert_eq(#w.persists, 0)
			helpers.assert_true(logged(w, "warn"):find("affinity changed", 1, true) ~= nil)
		end)
	end)

	helpers.it("accepts a configured view over a loopback address only", function()
		for _, case in ipairs({ { "http://127.0.0.1:9/v1", true }, { "https://cloud.test/v1", false } }) do
			world_lib.run({ servers = { ["configured:x"] = descriptor() }, server_entry_ids = { ["configured:x"] = "x" },
				entries = { E("x", "openai", "m", "", case[1]) }, active = "" }, function(w)
				local result = w.panel.apply_local_server(w.ctx, "configured:x", { model = "n" })
				helpers.assert_eq(result, case[2])
				helpers.assert_eq(#w.persists, case[2] and 1 or 0)
			end)
		end
	end)
end)

helpers.describe("API panel local server settings (3)", function()
	helpers.it("admits only an unpaused owner and a true admission", function()
		local faults = {
			function(w) w.ctx.is_paused = nil end,
			function(w) w.ctx.paused = true end,
			function(w) w.paused = true end,
			function(w) w.ctx.is_paused = function() error("x") end end,
			function(w) w.ctx.is_paused = function() return nil end end,
			function(w) w.admission = true end,
			function(w) w.admission = function() error("x") end end,
			function(w) w.admission = function() return "yes" end end,
			function(w) w.admission = function() return false end end,
		}
		for _, fault in ipairs(faults) do
			run({}, function(w)
				fault(w)
				helpers.assert_eq(w.apply({ model = "m" }, w.admission), false)
				helpers.assert_eq(#w.persists, 0)
				helpers.assert_eq(w.done, {})
			end)
		end
		run({}, function(w)
			helpers.assert_eq(w.apply({ model = "m" }, function() return true end), true)
		end)
	end)

	helpers.it("aborts when the reset is refused, or a pause or identity change lands during it", function()
		run({}, function(w)
			w.reset_result = false
			helpers.assert_eq(w.apply({ model = "m" }), false)
			helpers.assert_eq(#w.persists, 0)
		end)
		for _, change in ipairs({ "identity", "paused" }) do
			run({}, function(w)
				w.ctx.keymap.reset_predictions_for_configuration = function()
					if change == "identity" then w.identity = w.identity + 1 else w.paused = true end
					return true
				end
				helpers.assert_eq(w.apply({ model = "m" }), false)
				helpers.assert_eq(#w.persists, 0)
				helpers.assert_eq(#w.entries, 1)
			end)
		end
	end)

	helpers.it("restores the previous entries, selection and model on a refused save", function()
		run({}, function(w)
			w.persist_mode = "fail"
			helpers.assert_eq(w.apply({ model = "m" }), true)
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(w.active, "cloud")
			helpers.assert_eq(w.ctx.state.llm_model, "old-model")
			helpers.assert_eq(w.done, { false })
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.warmups, {})
			helpers.assert_eq(w.notices[1].body, "dialog.bulk_toggle.save_failed")
			helpers.assert_true(logged(w, "error"):find("Local server entry", 1, true) ~= nil)
		end)
	end)

	helpers.it("keeps a durable save with a debt", function()
		run({}, function(w)
			w.persist_mode = "debt"
			w.apply({ model = "m" })
			helpers.assert_eq(w.done, { true })
			helpers.assert_true(logged(w, "error"):find("committed with cleanup debt: cleanup", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("API panel local server settings (4)", function()
	helpers.it("discards a completion whose native identity changed", function()
		run({}, function(w)
			w.persist_mode = "hold"
			w.apply({ model = "m" })
			w.identity = w.identity + 1
			w.persists[1].done(true, nil, true)
			helpers.assert_eq(w.done, { false })
			helpers.assert_eq(w.updates, 0)
			helpers.assert_eq(w.warmups, {})
			helpers.assert_true(logged(w, "warn"):find("native identity changed", 1, true) ~= nil)
		end)
	end)

	helpers.it("serialises settings and ignores a late answer", function()
		run({}, function(w)
			w.persist_mode = "hold"
			helpers.assert_eq(w.apply({ model = "m" }), true)
			helpers.assert_eq(w.apply({ model = "n" }), false)
			w.persists[1].done(true, nil, true)
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(w.done, { true })
			helpers.assert_eq(#w.entries, 2)
		end)
	end)

	helpers.it("survives a completion listener or a missing warmup owner", function()
		run({}, function(w)
			w.ctx.WarmupCtrl = nil
			helpers.assert_eq(w.panel.apply_local_server(w.ctx, "lmstudio", { model = "m" },
				function() error("listener boom") end), true)
			helpers.assert_eq(w.updates, 1)
			helpers.assert_true(logged(w, "error"):find("apply_local_server(on_done)", 1, true) ~= nil)
		end)
	end)
end)
