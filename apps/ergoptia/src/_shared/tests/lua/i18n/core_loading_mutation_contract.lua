--- _shared/tests/lua/i18n/core_loading_mutation_contract.lua

--- ==============================================================================
--- MODULE: Locale Core Loading Contract
--- DESCRIPTION:
--- Load failures and their reports, product names and the real file reader of
--- the shared locale core.
--- ==============================================================================

local Fixture = require("tests.lua.i18n.core_fixture")

local with_core = Fixture.with_core
local world = Fixture.world
local started = Fixture.started
local of_level = Fixture.of_level
local standard = Fixture.standard





-- ================================
-- ================================
-- ======= 1/ Loading Files =======
-- ================================
-- ================================

local function report_cases(helpers)
	helpers.it("reports a successful load with its code and key count", function()
		with_core(function(Core)
			local w = started(Core, standard())
			Core.set_locale("de")
			Core.get("present")
			helpers.assert_eq(w.logs, { { "debug", "locale", "Locale '%s' loaded (%d key(s)).", "de", 2 } })
		end)
	end)

	for _, answer in ipairs({ "", false, 5 }) do
		helpers.it("reports an unresolved path (" .. tostring(answer) .. ") once, without reading", function()
			with_core(function(Core)
				local w = world(standard())
				w.opts.resolve_locale_path = function() return answer end
				Core.init(w.opts)
				Core.set_locale("de")
				helpers.assert_eq(Core.has("present"), false)
				helpers.assert_eq(Core.has("present"), false)
				helpers.assert_eq(w.reads, {})
				local message = "locale_path('%s'): cannot resolve shared path."
				helpers.assert_eq(w.logs, {
					{ "error", "locale", message, "de" },
					{ "error", "locale", message, "en" },
					{ "error", "locale", message, "fr" },
				})
			end)
		end)
	end

	helpers.it("reports an unreadable file once per outage, whether the reader raises or answers no text", function()
		for _, reader in ipairs({
			function() return nil end,
			function() return 12 end,
			function() error("disk gone") end,
		}) do
			with_core(function(Core)
				local w = world(standard())
				w.opts.read_file = reader
				Core.init(w.opts)
				Core.all()
				Core.all()
				helpers.assert_eq(w.logs, { { "warn", "locale", "Locale file could not be read: %s.", "/locales/fr.json" } })
				helpers.assert_eq(w.decoded, {})
				Core.set_locale("fr")
				Core.all()
				helpers.assert_eq(#w.logs, 2, "a new choice of the locale reports its failure again")
			end)
		end
	end)
end

local function decoding_cases(helpers)
	helpers.it("strips one UTF-8 mark before decoding, and nothing else", function()
		with_core(function(Core)
			local w = started(Core, { x = { a = "1" }, ["{}"] = { a = "2" } })
			w.raws.de = "\239\187\191x"
			w.raws.it = "{}"
			Core.set_locale("de")
			helpers.assert_eq(Core.get("a"), "1")
			Core.set_locale("it")
			helpers.assert_eq(Core.get("a"), "2")
			helpers.assert_eq(w.decoded, { "x", "{}" })
		end)
	end)

	helpers.it("reports text that does not decode to a table", function()
		for _, content in ipairs({ "text", 7, false }) do
			with_core(function(Core)
				local w = started(Core, { de = content })
				Core.set_locale("de")
				helpers.assert_eq(Core.all(), {})
				Core.all()
				helpers.assert_eq(of_level(w, "warn"), { { "warn", "locale", "Failed to decode locale '%s'.", "de" } })
			end)
		end
		with_core(function(Core)
			local w = started(Core, {})
			w.raws.de = "broken"
			Core.set_locale("de")
			helpers.assert_eq(Core.all(), {})
			helpers.assert_eq(w.logs, { { "warn", "locale", "Failed to decode locale '%s'.", "de" } })
		end)
	end)

	helpers.it("fills product names, and fails a catalogue naming an unknown one", function()
		local Names = require("core.text.engine.identifiers").product_names
		with_core(function(Core)
			started(Core, { fr = { title = "{@app} — {1}" } })
			helpers.assert_eq(Core.get("title"), Names.app .. " — {1}")
		end)
		with_core(function(Core)
			local w = started(Core, { de = { title = "{@nope}" }, en = { title = "Title" } })
			Core.set_locale("de")
			helpers.assert_eq(Core.get("title"), "Title")
			helpers.assert_eq(Core.get("title"), "Title")
			local errors = of_level(w, "error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_eq({ errors[1][2], errors[1][3], errors[1][4] },
				{ "locale", "Locale '%s' names an unknown product: %s.", "de" })
			helpers.assert_contains(errors[1][5], "unknown product placeholder {@nope}")
		end)
	end)
end





-- =============================
-- =============================
-- ======= 2/ Real Files =======
-- =============================
-- =============================

--- Runs a case over a core with no injected reader.
local function with_files(path, case)
	with_core(function(Core)
		local w = world({ ["body"] = { a = "from disk" } })
		w.opts.read_file = nil
		w.opts.resolve_locale_path = function() return path end
		Core.init(w.opts)
		case(Core, w)
	end)
end

local function real_file_cases(helpers)
	helpers.it("reads the whole file when no reader is injected", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		assert(file:write("\239\187\191body"))
		assert(file:close())
		with_files(path, function(Core, w)
			helpers.assert_eq(Core.get("a"), "from disk")
			helpers.assert_eq(w.decoded, { "body" })
		end)
		os.remove(path)
	end)

	helpers.it("ignores an injected reader that is not a function", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		assert(file:write("body"))
		assert(file:close())
		with_core(function(Core)
			local w = world({ ["body"] = { a = "from disk" } })
			w.opts.read_file = "body"
			w.opts.resolve_locale_path = function() return path end
			Core.init(w.opts)
			helpers.assert_eq(Core.get("a"), "from disk")
		end)
		os.remove(path)
	end)

	helpers.it("closes the file it read", function()
		local path = "/locales/closed.json"
		local closed, real_open = 0, io.open
		io.open = function(name, mode)
			if name ~= path then return real_open(name, mode) end
			return { read = function() return "body" end, close = function() closed = closed + 1 end }
		end
		local ok, detail = pcall(with_files, path, function(Core)
			helpers.assert_eq(Core.get("a"), "from disk")
			helpers.assert_eq(closed, 1)
		end)
		io.open = real_open
		if not ok then error(detail, 0) end
	end)

	helpers.it("reports a missing file and a directory as unreadable", function()
		local missing = os.tmpname()
		os.remove(missing)
		for _, path in ipairs({ missing, "/" }) do
			with_files(path, function(Core, w)
				helpers.assert_eq(Core.all(), {})
				helpers.assert_eq(w.logs, { { "warn", "locale", "Locale file could not be read: %s.", path } })
				helpers.assert_eq(w.decoded, {})
			end)
		end
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("locale core: loading and its reports", function()
		report_cases(helpers)
		decoding_cases(helpers)
	end)

	helpers.describe("locale core: reading real files", function()
		real_file_cases(helpers)
	end)
end
