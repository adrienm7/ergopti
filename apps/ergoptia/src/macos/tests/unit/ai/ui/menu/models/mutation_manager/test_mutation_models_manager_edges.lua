--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_models_manager_edges.lua

--- ==============================================================================
--- MODULE: Models Manager Edge Behaviour
--- DESCRIPTION:
--- Boundaries of the models router the mutation campaign showed unpinned:
--- malformed catalogue entries, small parameter counts, exact error texts,
--- repeated native deliveries and early settlement notices.
---
--- FEATURES & RATIONALE:
--- 1. Each case names the wrong outcome it excludes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.manager_fixture")
local Kit = require("tests.support.ai.models_mutation.manager_kit")

local eq, has_error, warnings, df, bytes = Kit.eq, Kit.has_error, Kit.warnings, Kit.df, Kit.bytes
local catalogue_of, with_owners, with_registry = Kit.catalogue_of, Kit.with_owners, Kit.with_registry





helpers.describe("models manager: malformed catalogue entries", function()
	helpers.it("skips an entry that is not a table in every lookup", function()
		local catalogue = catalogue_of({ 7, { name = "m", type = "found",
			hardware_requirements = { ollama = { ram_gb = 5 } } } })
		Fixture.with({ catalogue = catalogue }, function(f)
			eq(f.manager.get_model_info("m").type, "found")
			eq(f.manager.get_model_info(5).type, "chat")
			eq(f.manager.get_model_ram("m"), 5)
			eq(f.manager.backend_actual_model_name("ollama", "m"), "m")
		end)
		eq(warnings("m", nil, bytes(16), df(100), catalogue).message, "MODEL m\n\nRAMOK 5 16\nDISKOK 2.0 100")
	end)

	helpers.it("reads sub-billion parameter counts", function()
		Fixture.with({ catalogue = catalogue_of({ { name = "m", parameters = { total = "0.9B", active = "0.5B" } } }) },
			function(f)
				local info = f.manager.get_model_info("m")
				eq(info.params_active, 0.5)
				eq(info.is_moe, true)
			end)
	end)

	helpers.it("sizes a latest tag from its model, the first entry winning, and ignores a text size", function()
		local catalogue = catalogue_of({
			{ name = "m", hardware_requirements = { ollama = { download_gb = 1 } } },
			{ name = "m", hardware_requirements = { ollama = { download_gb = 9 } } },
			{ name = "t", hardware_requirements = { ollama = { download_gb = "big" } } },
		})
		local function message(model) return warnings(model, nil, bytes(16), df(100), catalogue).message end
		eq(message("m:latest"), "MODEL m:latest\n\nRAMOK 8 16\nDISKOK 1.0 100")
		eq(message("m"), "MODEL m\n\nRAMOK 8 16\nDISKOK 1.0 100")
		eq(message("t"), "MODEL t\n\nRAMOK 8 16\nDISKOK 3.2 100")
	end)

	helpers.it("keeps no line from an earlier disk report", function()
		Fixture.with({ no_new = true }, function(f)
			eq(f.Manager.parse_df_available_gb("h\nfs 1 2 42"), 42)
			eq(f.Manager.parse_df_available_gb("h"), 0)
		end)
	end)

	helpers.it("ends each refusal message exactly", function()
		local function ends(fn, suffix)
			local ok, err = pcall(fn)
			eq(ok, false)
			local first = tostring(err):match("^[^\n]*")
			eq(first:sub(-#suffix), suffix)
		end
		Fixture.with({ no_new = true, path = false }, function(f)
			ends(function() f.Manager.new({}) end, "models.json not found")
		end)
		Fixture.with({}, function(f)
			ends(function() f.manager.pull_ollama_model("") end, "a model name is required")
		end)
	end)
end)

helpers.describe("models manager: failure lines", function()
	local function punctuated(f, prefix)
		eq(has_error(f, prefix):sub(-1), ".", prefix)
	end

	helpers.it("ends each continuation failure line with its full stop", function()
		Fixture.with({}, function(f)
			f.on_i18n = function(key) if key == "menu.llm.req_ram_ok" then error("boom") end end
			f.start()
			f.finish_probes()
			punctuated(f, "Model system-check preparation raised: ")
		end)
		Fixture.with({}, function(f)
			f.on_app = function() error("boom") end
			f.run_check()
			punctuated(f, "Model system-check application lookup raised: ")
		end)
		Fixture.with({}, function(f)
			f.on_i18n = function(key) if key == "menu.llm.not_installed_body" then error("boom") end end
			f.run_check()
			punctuated(f, "Model system-check continuation raised: ")
		end)
		Fixture.with({}, function(f)
			f.after_mode = "throw"
			f.start()
			f.finish_probes()
			punctuated(f, "Model system-check timer could not be armed: ")
		end)
		Fixture.with({}, function(f)
			f.Manager.parse_df_available_gb = function() error("boom") end
			f.start()
			f.finish_probes()
			punctuated(f, "Model system-check continuation after probes raised: ")
			f.mlx.stop_server_if_needed = function() error("boom") end
			f.manager.stop_mlx_server_if_needed()
			punctuated(f, "MLX server stop raised before signal acceptance: ")
		end)
	end)
end)

helpers.describe("models manager: repeated native deliveries", function()
	helpers.it("cancels once when a probe reports twice on a stale check", function()
		Fixture.with({}, function(f)
			f.current_hook = function(n) return n < 2 end
			f.settle_mode = false
			f.start()
			f.finish_probes()
			eq(#f.cancels, 1)
			f.runs[2].on_done(true, "h\nfs 1 2 100")
			eq(#f.cancels, 1, "the caller is told once")
		end)
	end)

	helpers.it("neither logs nor settles again after a released owner", function()
		Fixture.with({}, function(f)
			f.stale_at = 2
			f.start()
			f.finish_probes()
			eq(f.settles, 1)
			f.runs[2].on_done(true, "h\nfs 1 2 100")
			eq(f.settles, 1)
			eq(Fixture.lines(f, "error"), {})
		end)
	end)

	helpers.it("reads no freshness once paused during the probes", function()
		Fixture.with({}, function(f)
			f.start()
			f.pause_join()
			f.finish_probes()
			eq(f.freshness, 1)
		end)
	end)

	helpers.it("tolerates a probe handle of any kind", function()
		Fixture.with({}, function(f)
			f.task_handle = function() return 5 end
			f.start()
			eq(f.pause_join(), false)
		end)
	end)
end)

helpers.describe("models manager: owners and early notices", function()
	helpers.it("hands the Ollama check the Ollama owner", function()
		with_owners(function(f)
			local public = f.manager.create_requirement_owner("job")
			f.manager.check_requirements("m", nil, nil, { requirement_owner = public })
			eq(f.ollama.calls[1][5].requirement_owner, { backend = "ollama" })
			eq(f.mlx.calls, {})
		end)
	end)

	helpers.it("waits for MLX even when Ollama settles first", function()
		with_registry(function(_, entry) return entry.lease, true end, function(f, token, watched)
			local calls = 0
			f.manager.when_requirements_settled(token, function() calls = calls + 1 end)
			watched[2].callback()
			eq(calls, 0)
			watched[1].callback()
			eq(calls, 1)
		end)
	end)

	helpers.it("delivers nothing when a settled registration is then refused", function()
		with_registry(function(n, entry)
			entry.callback()
			if n == 2 then return nil, false end
			return entry.lease, true
		end, function(f, token)
			local calls = 0
			local lease = f.manager.when_requirements_settled(token, function() calls = calls + 1 end)
			eq(lease, nil)
			eq(calls, 0)
		end)
	end)
end)
