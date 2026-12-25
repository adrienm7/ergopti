--- tests/unit/ai/ui/menu/settings/test_layout_labels_guard.lua

--- ==============================================================================
--- MODULE: LLM Menu Layout, Backend Labels And Configuration Guard
--- DESCRIPTION:
--- Pins the greying policy read and its fallback, the backend label forms and
--- shared brand validation, and the macOS binding of the configuration guard.
--- ==============================================================================

local helpers = require("tests.helpers")

local LAYOUT = { "ai.ui.menu.layout", "menu.engine.manifest_menu", "menu.ui.title_status", "core.logger.engine.logger" }
local LABELS = { "ai.ui.menu.backend_labels", "core.fs.engine.paths", "core.fs.adapters.json_codec",
	"core.i18n.engine.i18n", "ai.engine.selector_caption" }
local ROWS = { "llm_model", "llm_profile", "llm_trigger", "llm_generation_settings", "llm_display",
	"llm_navigation", "llm_ollama_runtime" }

local function logger(logs)
	return { warn = function(module, text) logs[#logs + 1] = module .. " " .. text end }
end

local function with_layout(manifest_menu, body)
	helpers.with_fresh_modules(LAYOUT, function()
		local logs = {}
		package.loaded["core.logger.engine.logger"] = logger(logs)
		package.loaded["menu.engine.manifest_menu"] = manifest_menu
		package.loaded["menu.ui.title_status"] = { dot = function(status) return "dot-" .. status end }
		body(require("ai.ui.menu.layout"), logs)
	end)
end

local function array(rows, asked)
	return { get_array = function(key) if asked then asked[#asked + 1] = key end; return rows end }
end

helpers.describe("LLM menu layout policy", function()
	helpers.it("reads each row's declared flag for this driver only, once", function()
		local asked = {}
		local rows = {
			{ id = "a", disabled_when_off = false },
			{ id = "b", disabled_when_off = true },
			{ id = "c", disabled_when_off = false, platforms = { "ahk" } },
			{ id = "d", disabled_when_off = false, platforms = { "ahk", "hs" } },
			{ id = "e", disabled_when_off = "false" },
			{ id = 5, disabled_when_off = false },
			"separator",
		}
		with_layout(array(rows, asked), function(layout, logs)
			helpers.assert_eq(layout.greys_when_off("a"), false)
			helpers.assert_eq(layout.greys_when_off("b"), true)
			helpers.assert_eq(layout.greys_when_off("c"), true)
			helpers.assert_eq(layout.greys_when_off("d"), false)
			helpers.assert_eq(layout.greys_when_off("e"), true)
			helpers.assert_eq(layout.greys_when_off("unknown"), true)
			helpers.assert_eq(#asked, 1)
			helpers.assert_eq(asked[1], "llm_menu")
			helpers.assert_eq(#logs, 0)
		end)
	end)

	helpers.it("falls back to greying every settings row and says so", function()
		local broken = {
			array(nil), array({}), array({ { id = "x" } }), array("text"), {}, false,
		}
		for i, manifest_menu in ipairs(broken) do
			with_layout(manifest_menu or nil, function(layout, logs)
				if manifest_menu == false then package.loaded["menu.engine.manifest_menu"] = false end
				for _, id in ipairs(ROWS) do helpers.assert_eq(layout.greys_when_off(id), true, i .. " " .. id) end
				helpers.assert_eq(#logs, 1, "case " .. i)
				helpers.assert_eq(logs[1], "LLMMenuLayout menu_manifest.json 'llm_menu' unreadable/empty — "
					.. "using built-in fallback greying policy.")
			end)
		end
	end)

	helpers.it("greys on off-or-pause, or on pause alone", function()
		with_layout(array({ { id = "grey", disabled_when_off = true }, { id = "live", disabled_when_off = false } }),
			function(layout)
				helpers.assert_eq(layout.row_disabled("grey", true, false), true)
				helpers.assert_eq(layout.row_disabled("grey", false, true), nil)
				helpers.assert_eq(layout.row_disabled("grey", false, false), nil)
				helpers.assert_eq(layout.row_disabled("live", true, false), nil)
				helpers.assert_eq(layout.row_disabled("live", false, true), true)
				helpers.assert_eq(layout.row_disabled("live", false, false), nil)
				helpers.assert_eq(layout.title_health_dot("ready"), "dot-ready")
			end)
	end)
end)

--- Loads the labels over an arbitrary shared brand document.
--- @param setup table path, document, decode_error.
local function with_labels(setup, body)
	helpers.with_fresh_modules(LABELS, function()
		local file = os.tmpname()
		local handle = assert(io.open(file, "w"))
		handle:write("raw")
		handle:close()
		local asked = {}
		package.loaded["core.fs.engine.paths"] = {
			shared = function(relative)
				asked[#asked + 1] = relative
				if setup.path ~= nil then return setup.path end
				return file
			end,
		}
		package.loaded["core.fs.adapters.json_codec"] = {
			decode = function(raw) asked.raw = raw; return setup.document, setup.decode_error end,
		}
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
		package.loaded["ai.engine.selector_caption"] = { compose = function(e, t) return e .. "|" .. t end }
		local ok, result = pcall(require, "ai.ui.menu.backend_labels")
		os.remove(file)
		body(ok, result, asked)
	end)
end

local function brands()
	return { backends = {
		mlx = { brand = "M", emoji = "1" }, ollama = { brand = "O", emoji = "2" },
		api = { brand = "A", emoji = "3" }, extra = { brand = "E", emoji = "4" },
	} }
end

helpers.describe("backend labels", function()
	helpers.it("composes every form from the shared brand document", function()
		with_labels({ document = brands() }, function(ok, labels, asked)
			helpers.assert_eq(ok, true, tostring(labels))
			helpers.assert_eq(asked[1], "ai/data/backends.json")
			helpers.assert_eq(asked.raw, "raw")
			helpers.assert_eq(labels.brand("mlx"), "M 1")
			helpers.assert_eq(labels.brand("extra"), nil)
			helpers.assert_eq(labels.name("extra"), "E")
			helpers.assert_eq(labels.emoji("extra"), "4")
			helpers.assert_eq(labels.emoji("zzz"), nil)
			helpers.assert_eq(labels.selector_caption("api", "model"), "3|model")
			helpers.assert_eq(labels.option("mlx"), "M 1 — <menu.llm.backend_mlx_suffix>")
			helpers.assert_eq(labels.option("ollama"), "O 2 — <menu.llm.backend_ollama_suffix>")
			helpers.assert_eq(labels.option("api"), "A 3 — <menu.llm.backend_api_suffix>")
			local function message(fn, ...)
				local fine, err = pcall(fn, ...)
				helpers.assert_eq(fine, false)
				return tostring(err)
			end
			helpers.assert_true(message(labels.name, "zzz"):find(": backend_labels.name: unknown backend zzz", 1, true) ~= nil)
			helpers.assert_true(message(labels.selector_caption, "zzz", "x")
				:find(": backend_labels.selector_caption: unknown backend zzz", 1, true) ~= nil)
			helpers.assert_true(message(labels.option, "extra")
				:find(": backend_labels.option: unknown backend extra", 1, true) ~= nil)
		end)
	end)

	helpers.it("cuts a label at its first em dash and trims it", function()
		with_labels({ document = brands() }, function(_, labels)
			helpers.assert_eq(labels.head("MLX 🚀 — first — second"), "MLX 🚀")
			helpers.assert_eq(labels.head("  plain label  "), "plain label")
			helpers.assert_eq(labels.head("— only"), "")
			helpers.assert_eq(labels.head(12), "12")
		end)
	end)

	helpers.it("refuses a broken shared brand file", function()
		local function missing(id)
			local d = brands()
			d.backends[id] = nil
			return { document = d }
		end
		local function entry(value)
			local d = brands()
			d.backends.extra = value
			return { document = d }
		end
		local unreadable = "shared ai/data/backends.json is unreadable"
		local malformed = "shared ai/data/backends.json is malformed: "
		for i, case in ipairs({
			{ { path = false, document = brands() }, unreadable },
			{ { path = "/nonexistent/brands.json", document = brands() }, unreadable },
			{ { document = brands(), decode_error = "bad token" }, malformed .. "bad token" },
			{ { document = "text" }, malformed .. "nil" },
			{ { document = {} }, malformed .. "nil" },
			{ { document = { backends = "x" } }, malformed },
			{ entry("x"), "backend extra has no brand or emoji" },
			{ entry({ emoji = "e" }), "backend extra has no brand or emoji" },
			{ entry({ brand = "b" }), "backend extra has no brand or emoji" },
			{ entry({ brand = 1, emoji = "e" }), "backend extra has no brand or emoji" },
			{ missing("mlx"), "shared brands lack backend mlx" },
			{ missing("ollama"), "shared brands lack backend ollama" },
			{ missing("api"), "shared brands lack backend api" },
		}) do
			with_labels(case[1], function(ok, err)
				helpers.assert_eq(ok, false, "case " .. i)
				helpers.assert_true(tostring(err):find(": backend_labels: " .. case[2], 1, true) ~= nil, i .. ": " .. tostring(err))
			end)
		end
	end)
end)

helpers.describe("macOS configuration guard binding", function()
	helpers.it("exports the shared causes and logs a refused native click", function()
		helpers.with_fresh_modules({ "ai.ui.menu.config_guard", "core.logger.engine.logger" }, function()
			local logs = {}
			package.loaded["core.logger.engine.logger"] = {
				warn = function(module, fmt, ...) logs[#logs + 1] = module .. " " .. string.format(fmt, ...) end,
			}
			local guard = require("ai.ui.menu.config_guard")
			local shared = require("ai.engine.policy.config_guard")
			helpers.assert_eq(guard.NEWER_REASON_KEY, "menu.read_only.newer_schema")
			helpers.assert_eq(guard.OLDER_REASON_KEY, "menu.read_only.older_schema")
			helpers.assert_eq(guard.GENERIC_REASON_KEY, "menu.llm.save_unavailable")
			helpers.assert_true(guard.reason_key == shared.reason_key)
			local ran = 0
			local tree = { { menu = { { fn = function() ran = ran + 1 end } } } }
			guard.protect(tree, function() return "why" end)
			helpers.assert_eq(tree[1].menu[1].fn(), false)
			helpers.assert_eq(ran, 0)
			helpers.assert_eq(logs[1], "ai.ui.menu.config_guard AI settings click refused: why.")
		end)
	end)
end)
