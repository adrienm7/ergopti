--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_models_manager_catalogue.lua

--- ==============================================================================
--- MODULE: Models Manager Catalogue Behavior
--- DESCRIPTION:
--- Behavior of the models manager: catalogue. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.manager_fixture")
local Kit = require("tests.support.ai.models_mutation.manager_kit")

local eq, catalogue_of, raises, name_catalogue, info_of, ram_catalogue = Kit.eq, Kit.catalogue_of, Kit.raises, Kit.name_catalogue, Kit.info_of, Kit.ram_catalogue





helpers.describe("models manager: catalogue load", function()
	helpers.it("reads the shared models.json once, whole, closes it and reports the provider count", function()
		local catalogue = { { families = {} }, { families = {} } }
		Fixture.with({ catalogue = catalogue }, function(f)
			eq(f.path_name, "models.json")
			eq(f.open_mode, "r")
			eq(f.reads, { "*a" })
			eq(f.closed, 1)
			eq(f.decoded_raw, "RAW-CATALOGUE")
			helpers.assert_true(f.manager.get_all_presets() == catalogue)
			eq(Fixture.lines(f, "done"), { "Loaded models catalogue (2 providers) from /virtual/mutation/models.json." })
		end)
	end)

	helpers.it("fails fast on a missing, unreadable or invalid catalogue", function()
		local function failing(opts, fragment)
			opts.no_new = true
			Fixture.with(opts, function(f)
				raises(function() f.Manager.new({}) end, fragment)
				eq(Fixture.lines(f, "done"), {})
			end)
		end
		failing({ path = false }, "[menu_llm.models] ")
		failing({ path = false }, "models.json not found")
		failing({ open_fails = true }, "[menu_llm.models] cannot open models.json: /virtual/mutation/models.json")
		local invalid = "[menu_llm.models] models.json invalid or empty: /virtual/mutation/models.json"
		failing({ decode = function() return { {} }, "bad byte" end }, invalid)
		failing({ decode = function() return "a string", nil end }, invalid)
		failing({ decode = function() return {}, nil end }, invalid)
		failing({ decode = function() return nil, nil end }, invalid)
	end)

	helpers.it("hands both backends the same catalogue and dependencies, and Ollama the RAM estimator", function()
		Fixture.with({}, function(f)
			eq(f.ollama.new_args.n, 3)
			helpers.assert_true(f.ollama.new_args[1] == f.deps)
			helpers.assert_true(f.ollama.new_args[2] == f.catalogue)
			eq(f.ollama.new_args[3]("big:8b", f.catalogue, true), 7)
			eq(f.mlx.new_args.n, 2)
			helpers.assert_true(f.mlx.new_args[1] == f.deps)
			helpers.assert_true(f.mlx.new_args[2] == f.catalogue)
		end)
		Fixture.with({}, function(f)
			eq(f.ollama.new_args[3]("big:8b", f.catalogue, false), 6)
		end)
	end)
end)

helpers.describe("models manager: backend model names", function()
	helpers.it("resolves each backend's own URL, else keeps the display name", function()
		Fixture.with({ catalogue = name_catalogue }, function(f)
			local name = f.manager.backend_actual_model_name
			eq(name("ollama", "Both"), "both:2b")
			eq(name("mlx", "Both"), "Both-4bit")
			eq(name("ollama", "Plain"), "plain-tag")
			eq(name("mlx", "Plain"), "Plain")
			eq(name("ollama", "Empty"), "Empty")
			eq(name("mlx", "Empty"), "Empty")
			eq(name("ollama", "Numbers"), "Numbers")
			eq(name("mlx", "Numbers"), "Numbers")
			eq(name("ollama", "Trailing"), "Trailing")
			eq(name("mlx", "Trailing"), "Trailing")
			eq(name("ollama", "Bare"), "Bare")
			eq(name("mlx", "Bare"), "Bare")
			eq(name("ollama", "Unknown"), "Unknown")
			eq(name("ollama", ""), "")
			eq(name("ollama", nil), nil)
			eq(name("ollama", 42), 42)
		end)
	end)

	helpers.it("follows the active backend for the display name", function()
		Fixture.with({ catalogue = name_catalogue }, function(f)
			eq(f.manager.get_actual_model_name("Both"), "both:2b")
			f.backend = "mlx"
			eq(f.manager.get_actual_model_name("Both"), "Both-4bit")
			f.backend = "api"
			eq(f.manager.get_actual_model_name("Both"), "both:2b")
		end)
	end)
end)

helpers.describe("models manager: model metadata", function()
	helpers.it("defaults to an unsized chat model for an unknown or unnamed model", function()
		local expected = { type = "chat", params = 0, params_total = 0, params_active = 0, is_moe = false,
			emojis = "", tags = {} }
		eq(info_of({ name = "m" }, "other"), expected)
		eq(info_of({ name = "m" }, false), expected)
		eq(info_of({ name = "m" }), expected)
	end)

	helpers.it("reads type, parameter counts and MoE shape, under the name or its latest tag", function()
		local model = { name = "moe", type = "completion", parameters = { total = "30.5B", active = "3B" },
			capabilities = { tags = {} } }
		local expected = { type = "completion", params = 30.5, params_total = 30.5, params_active = 3,
			is_moe = true, emojis = "", tags = {} }
		eq(info_of(model), expected)
		eq(info_of(model, "moe:latest"), expected)
		eq(info_of(model, "moe:other").params, 0)
	end)

	helpers.it("treats a missing or unreadable active count as the total, and a number as billions", function()
		for index, active in ipairs({ false, "", "none", ".", "0B" }) do
			local out = info_of({ name = "m", parameters = { total = "8B", active = active or nil } })
			eq(out.params_active, 8, index)
			eq(out.is_moe, false, index)
		end
		eq(info_of({ name = "m", parameters = { total = "8B", active = 3 } }).params_active, 3)
		eq(info_of({ name = "m", parameters = { total = "8B", active = "8B" } }).is_moe, false)
		eq(info_of({ name = "m", parameters = { total = "8B", active = "9B" } }).is_moe, false)
		eq(info_of({ name = "m", parameters = { total = 8, active = "2B" } }).is_moe, true)
		for index, total in ipairs({ "none", "." }) do
			local out = info_of({ name = "m", parameters = { total = total, active = "2B" } })
			eq(out.params_total, 0, index)
			eq(out.params_active, 2, index)
			eq(out.is_moe, false, index)
		end
	end)

	helpers.it("draws one emoji per capability tag", function()
		local expected = { best = "⭐", reasoning = "🧠", math = "🧠", code = "💻", completion = "💻",
			fast = "⚡", tiny = "⚡", ["ultra-tiny"] = "⚡", edge = "⚡", multilingual = "🌐", chinese = "🌐",
			korean = "🌐", multimodal = "🖼️", ["high-quality"] = "🏆", quality = "🏆" }
		for tag, emoji in pairs(expected) do
			local out = info_of({ name = "m", capabilities = { tags = { tag } } })
			eq(out.emojis, " " .. emoji, tag)
			eq(out.tags, { tag }, tag)
		end
		eq(info_of({ name = "m", capabilities = { tags = { "unheard-of" } } }).emojis, "")
		eq(info_of({ name = "m", capabilities = { tags = "fast" } }).tags, {})
		eq(info_of({ name = "m", capabilities = {} }).emojis, "")
	end)

	helpers.it("orders the emojis by the shared row order and lists each once", function()
		local tags = { "best", "korean", "multilingual", "quality", "reasoning", "math", "code", "fast", "multimodal" }
		local out = info_of({ name = "m", capabilities = { tags = tags } })
		eq(out.emojis, " 🏆⚡🧠💻🌐🖼️⭐")
	end)

	helpers.it("marks a thinking model by its name and drops the plain reasoning brain", function()
		for _, name in ipairs({ "Qwen-R1", "x-THINKING", "Reasoning-x" }) do
			eq(info_of({ name = name }).emojis, " 🧠💭", name)
			eq(info_of({ name = name, capabilities = { tags = { "reasoning", "math", "fast" } } }).emojis,
				" ⚡🧠💭", name)
		end
		eq(info_of({ name = "r1-plain" }).emojis, "")
	end)

	helpers.it("takes the first of two same-named entries of a family", function()
		Fixture.with({ catalogue = catalogue_of({ { name = "d", type = "first" }, { name = "d", type = "second" } }) },
			function(f) eq(f.manager.get_model_info("d").type, "first") end)
	end)
end)

helpers.describe("models manager: model metadata", function()
	helpers.it("searches every provider and family", function()
		local catalogue = { {}, { families = { {}, { models = { { name = "other" } } } } },
			{ families = { { models = { { name = "deep", type = "found", capabilities = { tags = { "fast" } } } } } } } }
		Fixture.with({ catalogue = catalogue }, function(f)
			eq(f.manager.get_model_info("deep").type, "found")
			eq(f.manager.get_model_emojis("deep"), " ⚡")
		end)
	end)
end)

helpers.describe("models manager: RAM estimate", function()
	helpers.it("answers each model's own figure per engine, its family's for the bare name, else 8", function()
		Fixture.with({ catalogue = ram_catalogue }, function(f)
			local ram = f.manager.get_model_ram
			eq(ram("fam:4b:q"), 3)
			eq(ram("fam:8b"), 5)
			eq(ram("fam"), 3)
			eq(ram("fam:4b"), 8)
			eq(ram("own"), 4)
			eq(ram("own:2b"), 2)
			eq(ram("no-mlx"), 21)
			eq(ram("no-ollama"), 8)
			eq(ram("text-ram"), 8)
			eq(ram("bare"), 8)
			eq(ram("unknown"), 8)
			eq(ram(""), 8)
			eq(ram(nil), 8)
			eq(ram(5), 8)
			f.backend = "mlx"
			eq(ram("fam:4b:q"), 13)
			eq(ram("fam"), 13)
			eq(ram("no-mlx"), 8)
			eq(ram("no-ollama"), 22)
			eq(ram("fam:8b"), 8)
		end)
	end)

	helpers.it("computes each engine's table once", function()
		local model = { name = "once", hardware_requirements = { ollama = { ram_gb = 3 }, mlx = { ram_gb = 4 } } }
		Fixture.with({ catalogue = catalogue_of({ model }) }, function(f)
			eq(f.manager.get_model_ram("once"), 3)
			model.hardware_requirements.ollama.ram_gb = 30
			eq(f.manager.get_model_ram("once"), 3)
			f.backend = "mlx"
			eq(f.manager.get_model_ram("once"), 4, "the MLX table is its own")
			model.hardware_requirements.mlx.ram_gb = 40
			eq(f.manager.get_model_ram("once"), 4)
		end)
	end)
end)

helpers.describe("models manager: df output", function()
	helpers.it("reads the fourth column of the second non-empty line only", function()
		Fixture.with({ no_new = true }, function(f)
			local parse = f.Manager.parse_df_available_gb
			eq(parse("h a b c d\r\n\r\nfs 1 2 42 9\r\nfs 1 2 77 9\n"), 42)
			eq(parse("h 1 2 3 4\nfs 1 2 3\n"), 3)
			eq(parse("h\nfs 1 2 x 9"), 0)
			eq(parse("h\nfs 1 2\n"), 0)
			eq(parse("fs 1 2 3 4"), 0)
			eq(parse(""), 0)
			eq(parse(12), 0)
			eq(parse(nil), 0)
		end)
	end)
end)

-- Names nothing forbids in a catalogue, the empty one included.
local odd_catalogue = catalogue_of({
	{ name = "", urls = { ollama = "https://ollama.com/library/empty:1b" }, type = "completion",
		hardware_requirements = { ollama = { ram_gb = 40, download_gb = 30 } } },
	{ name = "mutated", urls = { ollama = "https://ollama.com/library/mutated:2b" }, type = "completion",
		hardware_requirements = { ollama = { ram_gb = 30, download_gb = 20 } } },
})

helpers.describe("models manager: queries that name no model", function()
	helpers.it("resolves no backend name from an entry for an empty or absent display name", function()
		local nameless = catalogue_of({ { urls = { ollama = "https://ollama.com/library/nameless:1b" } } })
		Fixture.with({ catalogue = nameless }, function(f)
			eq(f.manager.backend_actual_model_name("ollama", nil), nil)
		end)
		Fixture.with({ catalogue = odd_catalogue }, function(f)
			local name = f.manager.backend_actual_model_name
			eq(name("ollama", ""), "")
			eq(name("ollama", "mutated"), "mutated:2b")
		end)
	end)

	helpers.it("takes an Ollama address that is a bare name as that name", function()
		local bare = catalogue_of({ { name = "Bare", urls = { ollama = "mutated" } } })
		Fixture.with({ catalogue = bare }, function(f)
			eq(f.manager.backend_actual_model_name("ollama", "Bare"), "mutated")
		end)
	end)

	helpers.it("answers the default information and RAM for them", function()
		Fixture.with({ catalogue = odd_catalogue }, function(f)
			eq(f.manager.get_model_info(nil).type, "completion", "an absent name reads as the empty one")
			eq(f.manager.get_model_info("mutated").type, "completion")
			eq(f.manager.get_model_ram(""), 8)
			eq(f.manager.get_model_ram("mutated"), 30)
		end)
	end)

	helpers.it("sizes the download of a check that names no model from the default RAM", function()
		local function message(target)
			local out
			Fixture.with({ catalogue = odd_catalogue }, function(f)
				f.start(target)
				f.finish_probes(nil, "h\nfs 1 2 100\n")
				f.settle_timer()
				f.fire()
				out = f.dialogs[1][2]
			end)
			return out
		end
		helpers.assert_true(message("mutated"):find("DISKOK 20.0 100", 1, true) ~= nil, message("mutated"))
		helpers.assert_true(message(""):find("DISKOK 3.2 100", 1, true) ~= nil, message(""))
	end)
end)
