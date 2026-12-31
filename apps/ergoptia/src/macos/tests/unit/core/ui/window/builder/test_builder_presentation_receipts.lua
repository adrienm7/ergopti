--- tests/unit/core/ui/window/builder/test_builder_presentation_receipts.lua

--- ==============================================================================
--- MODULE: Presentation Receipts and Declared Titles
--- DESCRIPTION:
--- A window named by its app or by a receipt shows the title the shared policy
--- composed, or does not open. The factory trusts that title only while every
--- module it came from is the one it loaded: each of those modules and functions
--- is replaced in turn, and each must end the receipt, because a caption composed
--- by a replaced policy would name another window. Then a declared title is lost
--- at each point of the opening.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.support.core.ui.declared_title_fixture")

local with_builder, prepare, tampers, KINDS = Fixture.with_builder, Fixture.prepare, Fixture.tampers, Fixture.KINDS
local BUILDER, TITLES = "core.ui.ui.builder", "core.ui._generated.window_titles"
local PAGES, I18N, LOCALE = "core.ui.engine.webview.presentation", "core.i18n.engine.i18n", "core.i18n.engine.locale"





-- ===========================
-- ===========================
-- ======= 1/ Receipts =======
-- ===========================
-- ===========================

helpers.describe("presentation receipts", function()
	for _, kind in ipairs(KINDS) do
		helpers.it(kind.api .. " asks the policy with the live modules and answers an opaque receipt", function()
			with_builder({}, function(Builder, record)
				local receipt = prepare(Builder, kind)
				helpers.assert_eq({ type(receipt), next(receipt), getmetatable(receipt) }, { "table", nil, nil })
				helpers.assert_eq(#record.prepared, 1)
				local policy, arguments = record.prepared[1][1], record.prepared[1][2]
				helpers.assert_eq({ policy, arguments.n }, { kind.policy, kind.suffix and 8 or 7 })
				for index, name in ipairs({ TITLES, I18N, LOCALE }) do
					helpers.assert_true(rawequal(arguments[index], package.loaded[name]), name)
				end
				helpers.assert_eq({ arguments[4], arguments[5], arguments[6] }, { "the_app", "the_context", "hs" })
				if kind.suffix then helpers.assert_eq(arguments[7], kind.suffix) end
				helpers.assert_eq(arguments[arguments.n](), true, "the policy can ask whether the modules are current")
				helpers.assert_eq(Builder.presentation_current(receipt), true)
				helpers.assert_eq({ Builder.presentation_fields(receipt) }, { "Title", kind.label })
				local second = prepare(Builder, kind)
				helpers.assert_eq(rawequal(second, receipt), false)
				helpers.assert_eq(Builder.presentation_current(second), true)
			end)
		end)

		helpers.it(kind.api .. " refuses what the policy did not fully prepare", function()
			local function good() return true end
			local cases = {
				function() error("policy", 0) end,
				function() return nil end,
				function() return "title" end,
				function() return setmetatable({ title = "T", caption = "C", current = good }, {}) end,
				function() return { title = "T", caption = "C" } end,
				function() return { title = "T", caption = "C", current = true } end,
				function() return { title = "T", caption = "C", current = function() return false end } end,
				function() return { title = "T", caption = "C", current = function() return 1 end } end,
			}
			with_builder({}, function(Builder, record)
				for index, case in ipairs(cases) do
					record.prepare = case
					local ok, receipt = pcall(prepare, Builder, kind)
					helpers.assert_eq({ ok, receipt }, { true, nil }, "case " .. index)
				end
				record.prepare = function() return { title = "T", label = "L", caption = "C", current = good } end
				helpers.assert_eq(prepare(Builder, kind) ~= nil, kind.label ~= nil,
					"only a page presentation may carry a label")
			end)
		end)
	end
end)

helpers.describe("presentation receipts and their modules", function()
	for _, kind in ipairs(KINDS) do
		helpers.it(kind.api .. " refuses while any module it relies on is not the one it loaded", function()
			with_builder({}, function(Builder, record)
				local api = Builder[kind.api]
				local function ask() return api("the_app", "the_context", kind.suffix) end
				for _, tamper in ipairs(tampers(Builder)) do
					record.prepared = {}
					tamper.apply()
					local receipt = ask()
					tamper.undo()
					helpers.assert_eq({ receipt, #record.prepared }, { nil, 0 }, tamper.name)
					-- The same change made by the policy call itself is caught after it.
					record.prepare = function()
						tamper.apply()
						return { title = "T", caption = "C", current = function() return true end }
					end
					receipt = ask()
					tamper.undo()
					record.prepare = nil
					helpers.assert_eq(receipt, nil, tamper.name .. " during the policy call")
				end
				helpers.assert_eq(ask() ~= nil, true, "restored, it is accepted again")
			end)
		end)

		helpers.it(kind.api .. " is unavailable when the policy lacks its function", function()
			for _, missing in ipairs({ TITLES .. ":presentation_for_app", PAGES .. ":" .. kind.policy }) do
				with_builder({ without = missing }, function(Builder, record)
					local ok, receipt = pcall(prepare, Builder, kind)
					helpers.assert_eq({ ok, receipt, #record.prepared }, { true, nil, 0 }, missing)
				end)
			end
		end)
	end
end)

helpers.describe("presentation receipts afterwards", function()
	helpers.it("accept only the factory's own empty table, while its source is current", function()
		with_builder({}, function(Builder, record)
			local receipt = prepare(Builder, KINDS[1])
			local function refused(candidate, name)
				helpers.assert_eq(Builder.presentation_current(candidate), false, name)
				helpers.assert_eq(select("#", Builder.presentation_fields(candidate)), 1)
				helpers.assert_eq((Builder.presentation_fields(candidate)), nil, name)
			end
			for _, forged in ipairs({ "receipt", 5, false, {}, { title = "T" } }) do refused(forged, tostring(forged)) end
			receipt.title = "Other"
			refused(receipt, "a receipt with a field")
			receipt.title = nil
			setmetatable(receipt, {})
			refused(receipt, "a receipt with a metatable")
			setmetatable(receipt, nil)
			for _, state in ipairs({ false, 1 }) do record.live = state; refused(receipt, "source " .. tostring(state)) end
			record.current = function() error("source", 0) end
			refused(receipt, "a source that raises")
			record.current = function() error(true, 0) end
			refused(receipt, "a source that raises a truth")
			record.live, record.current = true, nil
			helpers.assert_eq(Builder.presentation_current(receipt), true)
			local current = Builder.presentation_current
			for _, tamper in ipairs(tampers(Builder)) do
				tamper.apply()
				local before = current(receipt)
				tamper.undo()
				record.current = function() tamper.apply(); return true end
				local during = current(receipt)
				tamper.undo()
				record.current = nil
				helpers.assert_eq({ before, during }, { false, false }, tamper.name)
			end
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Declared Titles =======
-- ==================================
-- ==================================

local REFUSED = "ui_builder: WebView factory refused its declared app title."
--- The native calls of a declared window, after its title was resolved.
local OPENED = { "new", "windowTitle Brand — text of key.the_app", "windowStyle", "shadow", "level", "hold",
	"allowTextEntry", "allowGestures", "navigationCallback", "html", "show", "track" }
local RESOLVED = { "key", "translate", "compose" }

local function joined(...)
	local all = {}
	for _, list in ipairs({ ... }) do for _, item in ipairs(list) do all[#all + 1] = item end end
	return all
end

--- Options of a window named by its app.
local function named(extra)
	local opts = { app_id = "the_app", frame = {}, html_string = "<p>", focus = false }
	for key, value in pairs(extra or {}) do opts[key] = value end
	return opts
end

helpers.describe("windows named by their app", function()
	helpers.it("show the composed title of that app's own text", function()
		with_builder({}, function(Builder, record)
			local view = Builder.show_webview(named())
			helpers.assert_eq(view ~= nil, true)
			helpers.assert_eq(record.events, joined(RESOLVED, OPENED))
			helpers.assert_eq({ record.logs, record.info }, { {}, "Webview 'text of key.the_app' opened in 0 ms." })
		end)
	end)

	helpers.it("do not open under a name or a title of their own", function()
		local cases = {
			named({ app_id = 5 }), named({ app_id = "" }), named({ app_id = "The_app" }), named({ app_id = "1app" }),
			named({ app_id = "the-app" }), named({ app_id = "the_app " }), named({ app_id = false }),
			named({ title = "Other" }), setmetatable(named(), {}), setmetatable(named({ app_id = false }), { __index = named() }),
		}
		with_builder({}, function(Builder, record)
			for index, opts in ipairs(cases) do
				helpers.assert_eq(Builder.show_webview(opts), nil)
				helpers.assert_eq({ record.events, record.logs }, { {}, { REFUSED } }, "case " .. index)
				record.logs = {}
			end
			helpers.assert_eq(Builder.show_webview(named({ app_id = "a0_z" })) ~= nil, true)
		end)
	end)

	helpers.it("do not open without a key, a translation or a caption", function()
		local cases = {}
		for _, value in ipairs({ "", 5, false }) do
			cases[#cases + 1] = { TITLES, "key_for_app", function() return value end }
			cases[#cases + 1] = { I18N, "get", function() return value end }
			cases[#cases + 1] = { TITLES, "compose", function() return value end }
		end
		for _, port in ipairs({ { TITLES, "key_for_app" }, { I18N, "get" }, { TITLES, "compose" } }) do
			cases[#cases + 1] = { port[1], port[2], function() error("refused", 0) end }
		end
		cases[#cases + 1] = { I18N, "get", function(key) return key end }
		for index, case in ipairs(cases) do
			with_builder({}, function(_, record)
				-- Replaced before another copy loads, so it is that factory's own port.
				package.loaded[case[1]][case[2]] = case[3]
				helpers.with_fresh_modules({ BUILDER }, function()
					local ok, view = pcall(require(BUILDER).show_webview, named())
					helpers.assert_eq({ ok, view, record.logs }, { true, nil, { REFUSED } }, "case " .. index)
					for _, event in ipairs(record.events) do helpers.assert_eq(event == "new", false) end
				end)
			end)
		end
	end)
end)

--- Each change that ends an app's title, given the window's options.
local function changes(opts)
	local titles, strings = package.loaded[TITLES], package.loaded[I18N]
	return {
		function() setmetatable(opts, {}) end, function() opts.app_id = "another" end, function() opts.title = "Other" end,
		function() setmetatable(titles, {}) end, function() setmetatable(strings, {}) end,
		function() package.loaded[TITLES] = {} end, function() package.loaded[I18N] = {} end,
		function() titles.key_for_app = function() end end, function() titles.compose = function() end end,
		function() strings.get = function() end end,
	}
end

helpers.describe("windows named by their app without its modules", function()
	helpers.it("do not open without the strings module or with a missing function", function()
		with_builder({}, function(Builder, record)
			local strings, preload = package.loaded[I18N], package.preload[I18N]
			package.loaded[I18N], package.preload[I18N] = nil, function() error("no strings", 0) end
			local ok, view = pcall(Builder.show_webview, named())
			package.loaded[I18N], package.preload[I18N] = "strings", preload
			local other_ok, other_view = pcall(Builder.show_webview, named())
			package.loaded[I18N] = strings
			helpers.assert_eq({ ok, view, other_ok, other_view }, { true, nil, true, nil })
			helpers.assert_eq({ record.events, record.logs }, { {}, { REFUSED, REFUSED } })
		end)
		for _, missing in ipairs({ TITLES .. ":key_for_app", TITLES .. ":compose", I18N .. ":get" }) do
			with_builder({ without = missing }, function(Builder, record)
				helpers.assert_eq(Builder.show_webview(named()), nil, missing)
				helpers.assert_eq({ record.events, record.logs }, { {}, { REFUSED } }, missing)
			end)
		end
	end)
end)

helpers.describe("windows named by their app whose source changes", function()
	helpers.it("are given up when their source changes at any point before the title is set", function()
		local stages = { "key", "translate", "compose", "new", "windowTitle Brand — text of key.the_app" }
		for stage, stop in ipairs(stages) do
			for change = 1, 10 do
				with_builder({}, function(Builder, record)
					local opts = named()
					record.on = function(event) if event == stop then record.on = nil; changes(opts)[change]() end end
					helpers.assert_eq(Builder.show_webview(opts), nil, stop .. " change " .. change)
					local events = joined(RESOLVED, OPENED)
					local expected = { table.unpack(events, 1, stage) }
					if stage > 3 then expected[#expected + 1] = "delete" end
					helpers.assert_eq(record.events, expected)
					helpers.assert_eq(#record.logs, stage > 3 and 0 or 1)
				end)
			end
		end
	end)

	helpers.it("keep the title they opened with when their source changes later", function()
		with_builder({}, function(Builder, record)
			local opts = named()
			record.on = function(event) if event == "windowStyle" then opts.app_id = "another" end end
			helpers.assert_eq(Builder.show_webview(opts) ~= nil, true)
			helpers.assert_eq(record.events, joined(RESOLVED, OPENED))
		end)
	end)

	helpers.it("lose no window to a title change seen by the caller's own checks", function()
		-- is_current runs between the factory's title checks: the title is checked
		-- again before it is set, so a stale one never reaches the window.
		with_builder({}, function(Builder, record)
			local opts = named()
			opts.is_current = function() opts.app_id = "another"; return true end
			helpers.assert_eq(Builder.show_webview(opts), nil)
			helpers.assert_eq(record.events, joined(RESOLVED, { "new", "delete" }))
		end)
	end)

	helpers.it("are not created when the title ended while the opening was logged", function()
		with_builder({}, function(Builder, record)
			local opts = named()
			package.loaded["core.logger.engine.logger"].debug = function() opts.app_id = "another" end
			helpers.assert_eq(Builder.show_webview(opts), nil)
			helpers.assert_eq(record.events, RESOLVED)
			package.loaded["core.logger.engine.logger"].debug = function() end
			helpers.assert_eq(Builder.show_webview(named()) ~= nil, true)
		end)
	end)
end)

--- Options of a window opened with a fresh receipt.
local function with_receipt(Builder, kind, extra)
	local opts = named({ presentation_id = "the_context", presentation_receipt = prepare(Builder, kind) })
	for key, value in pairs(extra or {}) do opts[key] = value end
	return opts
end
local SHOWN = joined({ "new", "windowTitle Caption" }, { table.unpack(OPENED, 3) })

helpers.describe("windows named by a receipt", function()
	helpers.it("show the caption it carries", function()
		for _, kind in ipairs(KINDS) do
			with_builder({}, function(Builder, record)
				helpers.assert_eq(Builder.show_webview(with_receipt(Builder, kind)) ~= nil, true)
				helpers.assert_eq({ record.events, record.info }, { SHOWN, "Webview 'Title' opened in 0 ms." })
			end)
		end
	end)

	helpers.it("do not open unless the receipt is current and made for them", function()
		for _, kind in ipairs(KINDS) do
			with_builder({}, function(Builder, record)
				local without_receipt = with_receipt(Builder, kind)
				without_receipt.presentation_receipt = nil
				local without_context = with_receipt(Builder, kind)
				without_context.presentation_id = nil
				local without_app = with_receipt(Builder, kind)
				without_app.app_id = nil
				local only_context = { presentation_id = "the_context", frame = {}, focus = false }
				local only_receipt = { presentation_receipt = prepare(Builder, kind), frame = {}, focus = false }
				local cases = { without_receipt, without_context, without_app, only_context, only_receipt,
					with_receipt(Builder, kind, { app_id = "another" }), with_receipt(Builder, kind, { presentation_id = "another" }),
					with_receipt(Builder, kind, { title = "Other" }), with_receipt(Builder, kind, { label = "Other" }),
					with_receipt(Builder, kind, { presentation_receipt = {} }), setmetatable(with_receipt(Builder, kind), {}) }
				for index, opts in ipairs(cases) do
					helpers.assert_eq(Builder.show_webview(opts), nil)
					helpers.assert_eq({ record.events, record.logs }, { {}, { REFUSED } }, "case " .. index)
					record.logs = {}
				end
				record.live = false
				helpers.assert_eq(Builder.show_webview(with_receipt(Builder, kind)), nil)
			end)
		end
	end)
end)

helpers.describe("windows whose receipt ends while they open", function()
	helpers.it("are deleted when the receipt or the request changes during any native call", function()
		local changes = {
			function(opts) setmetatable(opts, {}) end, function(opts) opts.app_id = "another" end,
			function(opts) opts.presentation_id = "another" end, function(opts) opts.presentation_receipt = {} end,
			function(opts) opts.title = "Other" end, function(opts) opts.label = "Other" end,
			function(_, record) record.live = false end,
		}
		for step = 1, 11 do
			for index, change in ipairs(changes) do
				with_builder({}, function(Builder, record)
					local opts = with_receipt(Builder, KINDS[1])
					record.on = function(event) if event == SHOWN[step] then record.on = nil; change(opts, record) end end
					helpers.assert_eq(Builder.show_webview(opts), nil, SHOWN[step] .. " change " .. index)
					helpers.assert_eq(record.events, joined({ table.unpack(SHOWN, 1, step) }, { "delete" }))
				end)
			end
		end
	end)

	helpers.it("receive no native call but the deletion once their source answered that it ended", function()
		local ended_at, opened = 0, false
		while not opened do
			ended_at = ended_at + 1
			assert(ended_at < 200, "the window never opens")
			with_builder({}, function(Builder, record)
				local opts = with_receipt(Builder, KINDS[1])
				local asked, events_then = 0, nil
				record.current = function()
					asked = asked + 1
					if asked < ended_at then return true end
					events_then = events_then or { table.unpack(record.events) }
					return false
				end
				opened = Builder.show_webview(opts) ~= nil
				if not opened then
					local created = events_then[1] == "new"
					helpers.assert_eq(record.events, joined(events_then, created and { "delete" } or {}), "answer " .. ended_at)
				end
			end)
		end
		helpers.assert_eq(ended_at > #SHOWN, true, "it is asked at least once per native call")
	end)

	helpers.it("are deleted when a required native call raises, whoever asked for them", function()
		with_builder({}, function(Builder, record)
			record.on = function(event) if event == "shadow" then error("native", 0) end end
			helpers.assert_eq(Builder.show_webview(with_receipt(Builder, KINDS[1])), nil)
			helpers.assert_eq(record.events, joined({ table.unpack(SHOWN, 1, 4) }, { "delete" }))
		end)
	end)
end)

return true
