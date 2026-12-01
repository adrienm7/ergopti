--- tests/unit/hotstrings/engine/template/test_template_providers.lua

--- ==============================================================================
--- MODULE: Template Providers and Keys (macOS)
--- DESCRIPTION:
--- The providers of the hotstring output templates over a fake desktop: the
--- personal-folder file reader (size cap, a link that leaves the folder), the
--- Accessibility address walk and its bounds, the locale tag, and the key table
--- that must name every key of the shared registry or refuse it at load.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local function providers_over(overrides)
	local fixture = Fixture.build(helpers, { desktop = overrides })
	return fixture.Providers, fixture
end

--- Fetches one value synchronously from a fixture.
local function fetch(fixture, name, argument)
	local got
	fixture.executor = nil
	local providers = fixture.Providers.new(fixture.desktop, fixture.engine.limits)
	providers.fetch(name, argument, function(value, reason) got = { value = value, reason = reason } end)
	return got
end

helpers.describe("macOS template providers: the personal folder file (template-providers)", function()
	helpers.it("reads a file below the personal folder (template-providers)", function()
		local fixture = select(2, providers_over({ read_file = function(path, max)
			helpers.assert_eq(path, "/personal/notes/a.txt")
			helpers.assert_eq(max, 65536, "the size cap is the registry's")
			return "bonjour", "ok"
		end }))
		helpers.assert_eq(fetch(fixture, "file", "notes/a.txt").value, "bonjour")
	end)

	helpers.it("refuses a link that leaves the folder (template-providers)", function()
		local fixture = select(2, providers_over({
			real_path = function(path) if path == "/personal/evil.txt" then return "/etc/passwd" end return path end,
			read_file = function() error("the file outside the folder must not be read") end,
		}))
		helpers.assert_eq(fetch(fixture, "file", "evil.txt").reason, "unavailable")
	end)

	helpers.it("refuses a sibling folder that shares the folder's name prefix (template-providers)", function()
		local fixture = select(2, providers_over({
			real_path = function(path) if path == "/personal/x.txt" then return "/personal-other/x.txt" end return path end,
			read_file = function() error("must not be read") end,
		}))
		helpers.assert_eq(fetch(fixture, "file", "x.txt").reason, "unavailable")
	end)

	helpers.it("answers not_found for a missing file and unavailable for a file over the cap or not UTF-8 (template-providers)", function()
		local missing = select(2, providers_over({ real_path = function(path) if path ~= "/personal" then return nil end return path end }))
		helpers.assert_eq(fetch(missing, "file", "gone.txt").reason, "not_found")
		local absent = select(2, providers_over({ read_file = function() return nil, "absent" end }))
		helpers.assert_eq(fetch(absent, "file", "a.txt").reason, "not_found")
		local large = select(2, providers_over({ read_file = function() return nil, "too_large" end }))
		helpers.assert_eq(fetch(large, "file", "a.txt").reason, "unavailable")
		local binary = select(2, providers_over({ read_file = function() return "\255\254", "ok" end }))
		helpers.assert_eq(fetch(binary, "file", "a.txt").reason, "unavailable")
		local nofolder = select(2, providers_over({ personal_folder = function() return nil end }))
		helpers.assert_eq(fetch(nofolder, "file", "a.txt").reason, "unavailable")
	end)

	helpers.it("the template loader already refuses a path that climbs out (template-providers)", function()
		local fixture = select(2, providers_over())
		for _, path in ipairs({ "../secret", "/etc/passwd", "a/../../b", "C:x", "a\\b" }) do
			local compiled = fixture.engine.compile("{file:" .. path .. "}", { os = "macos" })
			helpers.assert_eq(compiled.ok, false, path)
		end
	end)
end)

helpers.describe("macOS template providers: address walk and small readers (template-providers)", function()
	helpers.it("stops the Accessibility walk at its node and depth bounds (template-providers)", function()
		local Providers = require("hotstrings.engine.template.providers")
		local visited = 0
		local function wide()
			local root = { role = "AXGroup", kids = {} }
			for index = 1, 1000 do root.kids[index] = { role = "AXGroup", kids = {} } end
			return root
		end
		local tree = { children = function(node) return node.kids end,
			role = function(node) visited = visited + 1 return node.role end, value = function() return nil end }
		helpers.assert_eq(Providers.find_address(wide(), tree), nil)
		helpers.assert_true(visited <= Providers.AX_WALK_MAX_NODES + 1, "the walk is bounded: " .. visited)
		local deep = { role = "AXGroup", kids = {} }
		local cursor = deep
		for _ = 1, Providers.AX_WALK_MAX_DEPTH + 3 do
			local child = { role = "AXGroup", kids = {} }
			cursor.kids[1], cursor = child, child
		end
		cursor.kids[1] = { role = "AXTextField", value = "https://deep.example/", kids = {} }
		helpers.assert_eq(Providers.find_address(deep, tree), nil, "an address deeper than the bound is not found")
	end)

	helpers.it("normalizes the system locale to a BCP 47 tag (template-providers)", function()
		local Providers = require("hotstrings.engine.template.providers")
		helpers.assert_eq(Providers.bcp47("fr_FR"), "fr-FR")
		helpers.assert_eq(Providers.bcp47("en_US@rg=gbzzzz"), "en-US")
		helpers.assert_eq(Providers.bcp47("de_DE.UTF-8"), "de-DE")
	end)

	helpers.it("rounds the battery and refuses the clipboard history (template-providers)", function()
		local fixture = select(2, providers_over({ battery_percent = function() return 86.6 end }))
		helpers.assert_eq(fetch(fixture, "battery").value, "87")
		helpers.assert_eq(fetch(fixture, "clipboard_history", "2").reason, "not_supported")
	end)

	helpers.it("an empty clipboard is an empty value, not a refusal (template-providers)", function()
		local fixture = select(2, providers_over({ clipboard_text = function() return nil end }))
		helpers.assert_eq(fetch(fixture, "clipboard").value, "")
	end)

	helpers.it("classifies every provider as immediate or deferred and refuses an unknown one (template-providers)", function()
		local fixture = select(2, providers_over())
		local providers = fixture.Providers.new(fixture.desktop, fixture.engine.limits)
		for _, name in ipairs({ "clipboard", "app", "user", "host", "locale", "lang", "battery", "pi", "clipboard_history" }) do
			helpers.assert_eq(providers.is_deferred(name), false, name)
		end
		for _, name in ipairs({ "selection", "url", "title", "file" }) do
			helpers.assert_eq(providers.is_deferred(name), true, name)
		end
		helpers.assert_eq((pcall(providers.is_deferred, "weather")), false, "an unknown provider is a programming error")
	end)

	helpers.it("every provider the registry gives macOS has a macOS provider (template-providers)", function()
		local fixture = select(2, providers_over())
		local providers = fixture.Providers.new(fixture.desktop, fixture.engine.limits)
		local engine_providers = { "clipboard", "selection", "url", "title", "app", "clipboard_history", "user", "host",
			"locale", "lang", "battery", "pi", "file" }
		for _, name in ipairs(engine_providers) do
			local known, deferred = pcall(providers.is_deferred, name)
			helpers.assert_eq(known and type(deferred), "boolean", "no macOS provider for " .. name)
		end
	end)
end)

helpers.describe("macOS template keys (template-keys)", function()
	helpers.it("names or refuses every key of the shared registry (template-keys)", function()
		local fixture = select(2, providers_over())
		local registry = Fixture.load_json(helpers.shared("hotstrings/data/template_variables.json"))
		local unsupported = {}
		for _, key in ipairs(registry.keys) do
			if not fixture.keys.supported(key) then unsupported[#unsupported + 1] = key end
		end
		table.sort(unsupported)
		helpers.assert_eq(table.concat(unsupported, ","), "f21,f22,f23,f24",
			"only the keys macOS has no name for are refused when the entry loads")
	end)

	helpers.it("resolves a chord and rejects an unknown part (template-keys)", function()
		local fixture = select(2, providers_over())
		local resolved = fixture.keys.resolve("ctrl+alt+shift+cmd+page_down")
		helpers.assert_eq(table.concat(resolved.modifiers, "+"), "ctrl+alt+shift+cmd")
		helpers.assert_eq(resolved.key, "pagedown")
		helpers.assert_eq(fixture.keys.resolve("hyper+a"), nil)
		helpers.assert_eq(fixture.keys.resolve("ctrl+f21"), nil)
		helpers.assert_eq(fixture.keys.resolve("backspace").key, "delete")
		helpers.assert_eq(fixture.keys.resolve("delete").key, "forwarddelete")
	end)

	helpers.it("the executor refuses a template whose key macOS cannot press when it loads (template-keys)", function()
		local fixture = select(2, providers_over())
		local ok, refusal = fixture.Executor.admit(fixture.compile("a{key:f21}"), fixture.keys)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(refusal.reason, "unsupported_key")
		helpers.assert_eq(refusal.name, "f21")
		local nested = fixture.compile("{repeat:2}{if:clipboard}{key:cmd+f22}{/if}{/repeat}")
		helpers.assert_eq((fixture.Executor.admit(nested, fixture.keys)), false, "a key inside a block is found too")
		helpers.assert_eq((fixture.Executor.admit(fixture.compile("{key:f20}{enter}"), fixture.keys)), true)
	end)
end)

helpers.describe("macOS template names (template-names)", function()
	helpers.it("the desktop adapter reads the month and weekday names from keys every locale carries (template-names)", function()
		local requested = {}
		local previous = package.loaded["core.i18n.engine.i18n"]
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) requested[#requested + 1] = key return "<" .. key .. ">" end }
		package.loaded["hotstrings.adapters.template_desktop"] = nil
		local ok, names = pcall(function() return require("hotstrings.adapters.template_desktop").names() end)
		package.loaded["core.i18n.engine.i18n"] = previous
		package.loaded["hotstrings.adapters.template_desktop"] = nil
		helpers.assert_true(ok, "names() raised: " .. tostring(names))
		helpers.assert_eq(#names.months, 12)
		helpers.assert_eq(#names.months_short, 12)
		helpers.assert_eq(#names.weekdays, 7)
		helpers.assert_eq(names.weekdays[1], "<ui_typing.day_0>", "Sunday comes first, as the renderer expects")
		helpers.assert_eq(names.months[12], "<hotstring_template.month_11>")
		local locales = { "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no", "pl", "pt", "ru",
			"sv", "tr", "uk", "zh" }
		for _, code in ipairs(locales) do
			local catalogue = Fixture.load_json(helpers.shared("core/i18n/data/locales/" .. code .. ".json"))
			for _, key in ipairs(requested) do
				helpers.assert_true(type(catalogue[key]) == "string" and catalogue[key] ~= "", code .. " lacks " .. key)
			end
		end
	end)
end)
