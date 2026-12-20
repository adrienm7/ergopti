--- tests/unit/diagnostics/engine/field_check/test_step_labels.lua

--- ==============================================================================
--- MODULE: Field Check Step Labels in Every Locale
--- DESCRIPTION:
--- The field report reads each check's steps as localized labels, with the
--- real catalogues of all 21 locales:
--- 1. a step id a check builds at run time from its subject (host_<key>,
---    server_<id>, tap_<name>, idle_timer_<n>, memory_region_<n>,
---    menu_slowest_<n>, app_crash_<n>) reads as its family's label with the
---    subject, never as its raw id or a missing key (TODO.md, field report
---    follow-ups, 2026-12-12);
--- 2. no family shadows a literal step that shares its prefix (tap_watchdog);
--- 3. hotstring_roundtrip's refusals read as plain words: the keymap gate's
---    refusal (selftest_gate) and the empty field (field_empty), each token the
---    gate can give included, never as their codes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Report = require("diagnostics.engine.field_check.report")
local FieldReport = require("diagnostics.engine.field_check.field_report")

local LOCALES = { "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no",
	"pl", "pt", "ru", "sv", "tr", "uk", "zh" }

--- Reads a file.
local function read(path)
	local handle = assert(io.open(path, "rb"), "cannot open " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Each locale's catalogue with a translate function that records its misses.
local function catalogues()
	local list = {}
	for _, code in ipairs(LOCALES) do
		local catalogue = require("core.i18n.engine.product_names").fill_catalogue(Json.decode(read(helpers.shared("core/i18n/data/locales/" .. code .. ".json"))))
		local entry = { code = code, catalogue = catalogue, missing = {} }
		entry.translate = function(key)
			if catalogue[key] == nil then
				entry.missing[#entry.missing + 1] = key
				return key
			end
			return catalogue[key]
		end
		list[#list + 1] = entry
	end
	return list
end

-- One id of each family, as the macOS checks build them
local RUNTIME_IDS = {
	host_github = "github", server_ollama = "ollama", tap_keyDown = "keyDown", tap_mouse = "mouse",
	idle_timer_1 = "1", memory_region_2 = "2", menu_slowest_3 = "3", app_crash_1 = "1",
}

helpers.describe("field check step labels: run-time ids", function()
	helpers.it("read as their family's label with the subject in every locale", function()
		for _, locale in ipairs(catalogues()) do
			for id, subject in pairs(RUNTIME_IDS) do
				local label = Report.step_label(id, locale.translate)
				helpers.assert_true(label ~= id and not label:find("field_check.", 1, true),
					locale.code .. ": " .. id .. " reads as " .. label)
				helpers.assert_true(label:find(subject, 1, true) ~= nil, locale.code .. ": " .. id .. " names its subject")
			end
			helpers.assert_eq(#locale.missing, 0, locale.code .. " misses " .. table.concat(locale.missing, ", "))
		end
	end)

	helpers.it("never shadow a literal step that shares their prefix", function()
		local en = require("core.i18n.engine.product_names").fill_catalogue(Json.decode(read(helpers.shared("core/i18n/data/locales/en.json"))))
		local translate = function(key) return en[key] or key end
		local literals = 0
		for key, text in pairs(en) do
			local id = key:match("^field_check%.step%.(.+)$")
			if id then
				literals = literals + 1
				helpers.assert_eq(Report.step_label(id, translate), text, "the literal step " .. id .. " is shadowed")
			end
		end
		helpers.assert_true(literals > 100, "the catalogue lists the literal steps")
	end)
end)

--- The keymap gate's refusal tokens, read from its source.
local function gate_refusals()
	local source = assert(helpers.read_driver_source("local function report_refusal(reason)"),
		"the keymap gate's source must be found")
	local tokens = {}
	for token in source:gmatch('false, "([%w_]+)"') do tokens[token] = true end
	return tokens
end

helpers.describe("field check step labels: hotstring_roundtrip refusals", function()
	helpers.it("name every refusal of the keymap gate in every locale", function()
		local tokens = gate_refusals()
		for _, token in ipairs({ "duplicate", "no_field_run", "no_active_step", "other_window", "gate_error" }) do
			helpers.assert_true(tokens[token], "the gate gives " .. token)
		end
		for _, locale in ipairs(catalogues()) do
			for token in pairs(tokens) do
				local text, known = Report.display_token(token, locale.translate)
				helpers.assert_true(known and text ~= token, locale.code .. ": the refusal " .. token .. " has no words")
			end
		end
	end)

	helpers.it("reads the gate's refusal and the empty field as plain words in the report", function()
		local report = Report.new_report("hotstring_roundtrip")
		report.step("selftest_gate", Report.STATE_FAIL, "other_window")
		report.step("hotstring_expanded", Report.STATE_FAIL, "field_empty")
		for _, locale in ipairs(catalogues()) do
			local summary = FieldReport.summary({
				results = { { step = "hotstring_roundtrip", verdict = "fail", codes = { "fail_hotstring_expanded" },
					report = report.result() } },
				not_run = {}, coverage = nil, done = { request_id = "app-1", interrupted = false }, dir = "/tmp/r",
			})
			local text = FieldReport.format_text(summary, locale.translate, function(step)
				return locale.translate("field_report.step_title." .. step)
			end)
			local c = locale.catalogue
			for _, words in ipairs({ c["field_check.step.selftest_gate"], c["field_check.value.other_window"],
				c["field_check.step.hotstring_expanded"], c["field_check.value.field_empty"] }) do
				helpers.assert_true(text:find(words, 1, true) ~= nil, locale.code .. " lacks « " .. words .. " »")
			end
			for _, code in ipairs({ "selftest_gate", "other_window", "field_empty", "hotstring_expanded" }) do
				helpers.assert_nil(text:find(code, 1, true), locale.code .. " shows the code " .. code)
			end
			helpers.assert_eq(#locale.missing, 0, locale.code .. " misses " .. table.concat(locale.missing, ", "))
		end
	end)
end)

-- Field report 2026-12-19: the tap-copy counts read as « code past_3 », and every open code a probe reads from the
-- system (a memory region such as __TEXT) logged a « No translation for field_check.value.… » warning.
helpers.describe("field check values: counts and open codes", function()
	helpers.it("spell the tap-copy counts in every locale", function()
		for _, locale in ipairs(catalogues()) do
			local text = Report.display_value("past_3:within_2:held_120+130", locale.translate)
			for _, code in ipairs({ "past_", "within_", "held_" }) do
				helpers.assert_nil(text:find(code, 1, true), locale.code .. " shows " .. code .. " in " .. text)
			end
			helpers.assert_true(text:find("3", 1, true) and text:find("120", 1, true) ~= nil, locale.code .. ": " .. text)
			helpers.assert_eq(Report.display_value("held_none", locale.translate), locale.catalogue["field_check.value.held_none"])
			helpers.assert_eq(#locale.missing, 0, locale.code .. " misses " .. table.concat(locale.missing, ", "))
		end
	end)

	helpers.it("probes an open code without asking for its missing translation", function()
		local en = catalogues()[5]
		helpers.assert_eq(en.code, "en")
		local asked = {}
		local translate = Report.translator(function(key)
			asked[#asked + 1] = key
			return en.catalogue[key] or key
		end, function(key) return en.catalogue[key] ~= nil end)
		local text = Report.display_value("__TEXT:42", translate)
		helpers.assert_true(text:find("__TEXT", 1, true) ~= nil, "the open code is still shown: " .. text)
		for _, key in ipairs(asked) do
			helpers.assert_true(en.catalogue[key] ~= nil, "a missing key was asked for: " .. key)
		end
		helpers.assert_eq(translate("field_check.step.no_such_step"), "field_check.step.no_such_step",
			"a missing step label still goes through get, which logs it")
		helpers.assert_eq(asked[#asked], "field_check.step.no_such_step")
	end)
end)
