--- tests/unit/ai/engine/local_servers/test_model_catalogue_mutation.lua

--- ==============================================================================
--- MODULE: Model Catalogue Projection Boundaries
--- DESCRIPTION:
--- Pins the identity rule, runtime names, every row field and the selector
--- payload of ai.engine.local_servers.model_catalogue.
--- ==============================================================================

local helpers = require("tests.helpers")
local Catalogue = require("ai.engine.local_servers.model_catalogue")

--- Wraps models in one provider and family.
--- @param models table
--- @return table
local function presets(models)
	return { { label = "Prov", families = { { label = "Fam", models = models } } } }
end

--- Builds one Ollama model.
--- @param name string
--- @param overrides table|nil
--- @return table
local function model(name, overrides)
	local made = { name = name, urls = { ollama = "https://example.invalid/" .. name } }
	for key, value in pairs(overrides or {}) do made[key] = value end
	return made
end

--- Lists the names of the rows.
--- @param rows table
--- @return table
local function names(rows)
	local out = {}
	for index, row in ipairs(rows) do out[index] = row.name end
	return out
end





-- =====================================
-- =====================================
-- ======= 1/ Identity rules ===========
-- =====================================
-- =====================================

helpers.describe("model catalogue identities", function()
	helpers.it("drops only a trailing latest tag, after folding", function()
		helpers.assert_eq(Catalogue.normalise_name("A B :LATEST"), "ab")
		helpers.assert_eq(Catalogue.normalise_name("a:latest-x"), "a:latest-x")
		helpers.assert_eq(Catalogue.normalise_name("alatest"), "alatest")
	end)

	helpers.it("parses parameter counts", function()
		local cases = { { 7.5, 7.5 }, { "8.03B", 8.03 }, { "750M", 0.75 }, { "750m", 0.75 }, { "12", 12 },
			{ "2MB", 2 }, { "1.2.3B", 0 }, { "abc", 0 }, { "M", 0 }, { true, 0 } }
		for index, case in ipairs(cases) do
			helpers.assert_eq(Catalogue.parse_billions(case[1]), case[2], "case " .. index)
		end
	end)

	helpers.it("resolves the backend identity of a model", function()
		local function name_of(url, backend, fields)
			local made = { urls = { [backend] = url } }
			for key, value in pairs(fields or { name = "N" }) do made[key] = value end
			return Catalogue.runtime_name(made, backend)
		end
		helpers.assert_eq(name_of("https://ollama.com/library/qwen3:4b/tags?x", "ollama"), "qwen3:4b")
		helpers.assert_eq(name_of("https://ollama.com/library/q?x", "ollama"), "q")
		helpers.assert_eq(name_of("https://ollama.com/library/q#x", "ollama"), "q")
		helpers.assert_eq(name_of("https://ollama.com/other/q", "ollama"), "N")
		helpers.assert_eq(name_of("https://ollama.com/library/q", "mlx"), "N")
		helpers.assert_eq(name_of("u", "mlx", { repo = "R" }), "R")
		helpers.assert_eq(name_of("u", "mlx", { name = "N", repo = "R" }), "N")
		helpers.assert_eq(name_of("u", "mlx", { name = "" }), nil)
		helpers.assert_eq(name_of("u", "mlx", { name = 4 }), nil)
		helpers.assert_eq(name_of("", "mlx"), nil)
		helpers.assert_eq(name_of(5, "mlx"), nil)
		helpers.assert_eq(name_of("https://huggingface.co/a.b_c/d-e", "mtplx"), "a.b_c/d-e")
		helpers.assert_eq(name_of("https://huggingface.co/o/r/", "mtplx"), "o/r")
		helpers.assert_eq(name_of("https://huggingface.co/o/r/tree", "mtplx"), nil)
		helpers.assert_eq(name_of("https://huggingface.co/o", "mtplx"), nil)
		helpers.assert_eq(name_of("https://example.invalid/o/r", "mtplx"), nil)
		helpers.assert_eq(Catalogue.runtime_name("x", "mlx"), nil)
		helpers.assert_eq(Catalogue.runtime_name({ name = "N" }, "mlx"), nil)
		helpers.assert_eq(Catalogue.runtime_name({ name = "N", urls = "u" }, "mlx"), nil)
	end)

	helpers.it("lists the runtimes in the requested order", function()
		local made = { name = "N", urls = { mlx = "m", ollama = "o" } }
		helpers.assert_eq(Catalogue.runtimes(made, { "ollama", "mtplx", "mlx" }),
			{ { backend = "ollama", runtime_name = "N" }, { backend = "mlx", runtime_name = "N" } })
		helpers.assert_eq(Catalogue.runtimes(made, nil), {})
		helpers.assert_eq(Catalogue.runtimes(made, "mlx"), {})
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Rows =====================
-- =====================================
-- =====================================

helpers.describe("model catalogue rows", function()
	helpers.it("projects every field of a complete model", function()
		local payload = Catalogue.build(presets({ {
			name = "Full", type = "vision", parameters = { total = "5B", active = "2B" },
			capabilities = { speed_tok_s = "30" },
			hardware_requirements = { mlx = { ram_gb = "4.5", download_gb = "2.5" }, ollama = { ram_gb = 9 } },
			urls = { mlx = "mlx-url", hf = "hf-url" },
		} }), "mlx")
		helpers.assert_eq(payload, { backend = "mlx", active = "", models = { {
			name = "Full", runtime_name = "Full", family = "Fam", provider = "Prov", params_b = 5, active_b = 2,
			is_moe = true, ram_gb = 4.5, disk_gb = 2.5, backend = "mlx", speed_tok_s = 30, type = "vision",
			installed = false, url = "hf-url",
		} } })
	end)

	helpers.it("fills the defaults of a bare model", function()
		local payload = Catalogue.build({ { families = { { models = { {
			repo = "Bare", parameters = "x", capabilities = "x", hardware_requirements = "x", type = 3,
			urls = { mlx = "mlx-url" },
		} } } } } }, "mlx")
		helpers.assert_eq(payload.models, { {
			name = "Bare", runtime_name = "Bare", family = "", provider = "", params_b = 0, active_b = 0,
			is_moe = false, ram_gb = 0, disk_gb = 0, backend = "mlx", speed_tok_s = 0, type = "chat",
			installed = false, url = "mlx-url",
		} })
	end)

	helpers.it("marks a model sparse only when fewer parameters are active", function()
		local rows = Catalogue.build(presets({
			model("dense", { parameters = { total = "3B", active = "3B" } }),
			model("noactive", { parameters = { total = "3B" } }),
			model("bigger", { parameters = { total = "3B", active = "4B" } }),
			model("noreq", { hardware_requirements = { mlx = { ram_gb = 3 } } }),
		}), "ollama").models
		helpers.assert_eq({ rows[1].is_moe, rows[2].is_moe, rows[3].is_moe }, { false, false, false })
		helpers.assert_eq({ rows[2].active_b, rows[3].active_b }, { 3, 4 })
		helpers.assert_eq(rows[4].ram_gb, 0)
	end)

	helpers.it("skips models without a display name or a runtime", function()
		local rows = Catalogue.build(presets({
			model("keep"), { name = 5, urls = { ollama = "https://ollama.com/library/x" } },
			{ name = "", urls = { ollama = "https://ollama.com/library/x" } },
			{ urls = { ollama = "https://ollama.com/library/x" } }, { name = "nourl" },
		}), "ollama").models
		helpers.assert_eq(names(rows), { "keep" })
	end)

	helpers.it("counts only a true installed answer and survives a raising lookup", function()
		local seen = {}
		local answers = { yes = true, one = 1, boom = "boom" }
		local rows = Catalogue.build(presets({
			{ name = "yes", urls = { ollama = "https://ollama.com/library/tag" } }, model("one"), model("boom"),
		}), "ollama", nil, function(display, runtime)
			seen[#seen + 1] = { display, runtime }
			if answers[display] == "boom" then error("lookup") end
			return answers[display]
		end).models
		helpers.assert_eq({ rows[1].installed, rows[2].installed, rows[3].installed }, { true, false, false })
		helpers.assert_eq(seen[1], { "yes", "tag" })
	end)

	helpers.it("defaults the backend to ollama and tolerates a malformed catalogue", function()
		for _, backend in ipairs({ "", false }) do
			local payload = Catalogue.build(presets({ model("a") }), backend or nil)
			helpers.assert_eq({ payload.backend, #payload.models }, { "ollama", 1 })
		end
		helpers.assert_eq(Catalogue.build(nil, "mlx"), { backend = "mlx", active = "", models = {} })
		local payload = Catalogue.build({ { families = "x" }, { families = { { models = "x" } } } }, "mlx")
		helpers.assert_eq(payload.models, {})
	end)
end)

helpers.describe("model catalogue active identity", function()
	helpers.it("resolves the active identity to the display name", function()
		local models = { { name = "Display One", urls = { ollama = "https://ollama.com/library/tag1" } }, model("two") }
		local function active(value) return Catalogue.build(presets(models), "ollama", value).active end
		helpers.assert_eq(active("tag1:latest"), "Display One")
		helpers.assert_eq(active("displayone"), "Display One")
		helpers.assert_eq(active("unlisted"), "unlisted")
		helpers.assert_eq(active(nil), "")
		helpers.assert_eq(active(5), "")
		helpers.assert_eq(Catalogue.build(presets({ model(" ") }), "ollama", "").active, "")
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Selector payload =========
-- =====================================
-- =====================================

helpers.describe("model catalogue selector", function()
	local catalogue = presets({ model("Alpha"), model("Beta", { urls = { ollama = "https://ollama.com/library/b" } }) })

	helpers.it("refuses a missing backend list or id", function()
		for _, spec in ipairs({ "x", {}, { backends = "x" } }) do
			local err = helpers.assert_throws(function() Catalogue.build_selector(catalogue, spec) end)
			helpers.assert_contains(tostring(err), "spec.backends is required")
		end
		for _, backend in ipairs({ {}, { id = "" }, { id = 5 } }) do
			local err = helpers.assert_throws(function()
				Catalogue.build_selector(catalogue, { backends = { backend } })
			end)
			helpers.assert_contains(tostring(err), "a backend has no id")
		end
	end)

	helpers.it("publishes backends, concatenated rows and the active display name", function()
		local payload = Catalogue.build_selector(catalogue, {
			active_backend = "ollama", active_model = "alpha", capabilities = { x = 1 },
			backends = {
				{ id = "ollama", brand = "B", emoji = "E", kind = "local", available = true, reason_key = "r",
					is_installed = function(name) return name == "Alpha" end, default_model = "b" },
				{ id = "api", kind = "remote", available = 1, extra_rows = { { name = "Remote" } } },
			},
		})
		helpers.assert_eq(payload.backend, "ollama")
		helpers.assert_eq(payload.active, "Alpha")
		helpers.assert_eq(payload.capabilities, { x = 1 })
		helpers.assert_eq(payload.backends, {
			{ id = "ollama", brand = "B", emoji = "E", kind = "local", available = true, reason_key = "r" },
			{ id = "api", kind = "remote", available = false },
		})
		helpers.assert_eq(names(payload.models), { "Alpha", "Beta", "Remote" })
		helpers.assert_eq({ payload.models[1].installed, payload.models[2].installed }, { true, false })
		helpers.assert_eq({ payload.models[1].is_default, payload.models[2].is_default }, { nil, true })
		helpers.assert_eq(payload.models[3], { name = "Remote", backend = "api" })
	end)

	helpers.it("matches the default model by display name and ignores an empty one", function()
		local function defaults(value)
			local payload = Catalogue.build_selector(catalogue,
				{ backends = { { id = "ollama", kind = "local", default_model = value } } })
			return { payload.models[1].is_default, payload.models[2].is_default }
		end
		helpers.assert_eq(defaults("ALPHA"), { true })
		helpers.assert_eq(defaults(""), {})
		helpers.assert_eq(defaults(nil), {})
		local blank = Catalogue.build_selector(presets({ model(" ") }),
			{ backends = { { id = "ollama", kind = "local" } } })
		helpers.assert_eq(blank.models[1].is_default, nil)
	end)

	helpers.it("takes the active name from the active backend only", function()
		local function payload(active_backend, active_model)
			return Catalogue.build_selector(catalogue, { active_backend = active_backend, active_model = active_model,
				backends = {
					{ id = "api", extra_rows = { { name = "My Model" } } },
					{ id = "other", extra_rows = { { name = "MYMODEL " } } },
					{ id = "ollama", kind = "local" },
				} })
		end
		helpers.assert_eq(payload("api", "mymodel").active, "My Model")
		helpers.assert_eq(payload("other", "mymodel").active, "MYMODEL ")
		helpers.assert_eq(payload("none", "mymodel").active, "mymodel")
		helpers.assert_eq(payload("api", "zzz").active, "zzz")
		helpers.assert_eq(payload("api", nil).active, "")
		helpers.assert_eq(payload("api", nil).capabilities, {})
		local blank = Catalogue.build_selector(catalogue, { active_backend = "api", active_model = "",
			backends = { { id = "api", extra_rows = { { name = " " } } } } })
		helpers.assert_eq(blank.active, "")
	end)

	helpers.it("lists no catalogue row for a non-local backend", function()
		local payload = Catalogue.build_selector(catalogue, { backends = { { id = "ollama", kind = "remote" } } })
		helpers.assert_eq(payload.models, {})
	end)
end)
