--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_rules_prefixes.lua

--- ==============================================================================
--- MODULE: Dynamic Rules Personal Prefixes
--- DESCRIPTION:
--- Which hotstrings each personal value registers, with which flags, at every
--- length threshold, what the menu counts and how a refresh of the personal
--- data commits or rolls back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Defaults = require("hotstrings.engine.personal_info.defaults")

local STAR = "\u{2605}"

local FAMILIES = {
	{ section = "datefr", id = "date_fr", date_field = true },
	{ section = "datelongfr", id = "date_long_fr", date_field = true },
	{ section = "date", id = "date", date_field = true },
	{ separator = true },
	{ section = "phoneprefixes", id = "phone", i18n = "menu.phone" },
	{ section = "ssnprefixes", id = "ssn", i18n = "menu.ssn" },
	{ section = "ibanprefixes", id = "iban", i18n = "menu.iban" },
	{ section = "module", id = "module", is_module_placeholder = true, i18n = "menu.module" },
}

local function world(options)
	options = options or {}
	local w = { adds = {}, log = {}, errors = {}, off = {}, locale = options.locale or {}, enabled = true }
	local logger = helpers.make_logger_stub()
	logger.error = function(_, format, ...) w.errors[#w.errors + 1] = string.format(format, ...) end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.locale"] = { get = function(key) return w.locale[key] or "" end }
	package.loaded["menu.engine.manifest_menu"] = {
		get_dynamic_hotstring_families = function() return FAMILIES end }
	package.loaded["diagnostics.engine.hid_diagnostic_mailbox"] = { report_resolver_failure = function() return true end }
	package.loaded["hotstrings.engine.dynamic.core"] = nil
	package.loaded["hotstrings.engine.dynamic.rules_engine"] = nil
	package.loaded["hotstrings.engine.dynamic.resolution_owner"] = nil
	w.shared = require("hotstrings.engine.dynamic.core")
	w.engine = require("hotstrings.engine.dynamic.rules_engine")
	local function note(text) w.log[#w.log + 1] = text end
	w.keymap = {
		invalidate_hotstring_preview = function() return w.fence ~= false end,
		registry_transaction = function(label, fn) note("tx:" .. label) return fn() end,
		register_lua_group = function(name, label, sections) w.group = { name = name, label = label, sections = sections } end,
		set_group_context = function(name) note("context:" .. tostring(name)) end,
		add = function(trigger, replacement, opts)
			w.adds[#w.adds + 1] = { trigger = trigger, replacement = replacement, opts = opts }
			return w.add_answer
		end,
		sort_mappings = function() note("sort") return w.sort_answer end,
		set_post_load_hook = function(group, hook) w.hook_group, w.hook = group, hook end,
		register_interceptor = function(fn) w.intercept = fn end,
		register_preview_provider = function(fn) w.preview = fn end,
		is_group_enabled = function() return w.enabled end,
		is_section_enabled = function(_, section) return not w.off[section] end,
		disable_group = function() note("disable") return w.disable_answer ~= false end,
		enable_group = function()
			note("enable")
			if w.enable_answer == false then return false end
			w.adds = {}
			w.hook()
			return true
		end,
	}
	function w.triggers()
		local out = {}
		for index, add in ipairs(w.adds) do out[index] = add.trigger .. ">" .. add.replacement end
		return table.concat(out, ",")
	end
	function w.counts()
		local out = {}
		for _, section in ipairs(w.group.sections) do out[section.name] = section.count end
		return out.phoneprefixes .. " " .. out.ssnprefixes .. " " .. out.ibanprefixes
	end
	return w
end

local function started(data, options, trigger)
	local w = world(options)
	if data ~= nil then assert(w.engine.inject_data(data, trigger) == true) end
	assert(w.engine.start(w.keymap) == true)
	return w
end

helpers.describe("dynamic prefixes: the phone numbers (dynamic-prefixes-phone)", function()
	helpers.it("registers every phone trigger with its value and flags (dynamic-prefixes-phone)", function()
		local w = started({ phone_number = "0612345678", phone_number_clean = "06 12 34 56 78" })
		helpers.assert_eq(w.triggers(), table.concat({ "06" .. STAR .. ">0612345678", "+3306>+33612345678",
			"0612>0612345678", "+33612>+33612345678", "6123>0612345678", "06 12>06 12 34 56 78" }, ","))
		local fields = { "phone_number", "phone_number", "phone_number", "phone_number", "phone_number",
			"phone_number_clean" }
		for index, add in ipairs(w.adds) do
			local opts = add.opts
			helpers.assert_eq(opts.field, fields[index], add.trigger)
			helpers.assert_eq(opts.is_magic_trigger, index == 1 and true or nil, add.trigger)
			for _, flag in ipairs({ "is_word", "auto_expand", "is_case_sensitive", "is_private", "literal_output" }) do
				helpers.assert_eq(opts[flag], true, add.trigger .. " " .. flag)
			end
		end
		helpers.assert_eq(w.counts(), "6 0 0")
		helpers.assert_eq(table.concat(w.log, ","), "tx:dynamic_rules_start,context:dynamichotstrings,sort,context:nil")
	end)

	helpers.it("needs two, four and six characters for its thresholds (dynamic-prefixes-phone)", function()
		local cases = {
			{ "0", "" },
			{ "07", "07" .. STAR .. ",+3307" },
			{ "071", "07" .. STAR .. ",+3307" },
			{ "0712", "07" .. STAR .. ",+3307,0712,+33712" },
			{ "07123", "07" .. STAR .. ",+3307,0712,+33712" },
			{ "071234", "07" .. STAR .. ",+3307,0712,+33712,7123" },
		}
		for _, case in ipairs(cases) do
			local w = started({ phone_number = case[1] })
			local got = {}
			for index, add in ipairs(w.adds) do got[index] = add.trigger end
			helpers.assert_eq(table.concat(got, ","), case[2], case[1])
		end
		helpers.assert_eq(started({ phone_number_clean = "06 1" }).triggers(), "", "four characters are too few")
		helpers.assert_eq(started({ phone_number_clean = "06 12" }).triggers(), "06 12>06 12")
	end)

	helpers.it("completes nothing from the example numbers but the magic trigger (dynamic-prefixes-phone)", function()
		local w = started({ phone_number = Defaults.info.phone_number,
			phone_number_clean = Defaults.info.phone_number_clean })
		helpers.assert_eq(w.triggers(), "06" .. STAR .. ">0600000000")
	end)

	helpers.it("types a number stored as a number as text (dynamic-prefixes-phone)", function()
		local w = started({ phone_number = 612345678, phone_number_clean = 61234 })
		helpers.assert_eq(w.adds[1].replacement, "612345678")
		helpers.assert_eq(w.adds[#w.adds].replacement, "61234")
		helpers.assert_eq(w.adds[#w.adds].trigger, "61234")
	end)

	helpers.it("uses the magic key given with the data (dynamic-prefixes-phone)", function()
		helpers.assert_eq(started({ phone_number = "07" }, nil, "!").adds[1].trigger, "07!")
		helpers.assert_eq(started({ phone_number = "07" }, nil, "").adds[1].trigger, "07" .. STAR)
		helpers.assert_eq(started({ phone_number = "07" }, nil, 5).adds[1].trigger, "07" .. STAR)
	end)

	helpers.it("registers nothing without data or with every section off (dynamic-prefixes-phone)", function()
		helpers.assert_eq(#started().adds, 0)
		helpers.assert_eq(#started("text").adds, 0)
		local w = world()
		w.off = { phoneprefixes = true, ssnprefixes = true, ibanprefixes = true }
		w.engine.inject_data({ phone_number = "0712345678", social_security_number = "123456",
			iban = "FR7612345" })
		assert(w.engine.start(w.keymap))
		helpers.assert_eq(#w.adds, 0)
		local blind = world()
		blind.keymap.is_section_enabled = nil
		blind.engine.inject_data({ phone_number = "0712345678" })
		assert(blind.engine.start(blind.keymap))
		helpers.assert_eq(#blind.adds, 0)
	end)
end)

helpers.describe("dynamic prefixes: the number identifiers (dynamic-prefixes-ids)", function()
	helpers.it("registers the plain and spaced social security prefixes from five characters (dynamic-prefixes-ids)", function()
		local w = started({ social_security_number = "1 85 06 75 123" })
		helpers.assert_eq(w.triggers(), "18506>1850675123,1 85 06>1 85 06 75 123")
		for _, add in ipairs(w.adds) do
			helpers.assert_eq(add.opts.field, "social_security_number")
			helpers.assert_eq(add.opts.is_case_sensitive, true)
			helpers.assert_eq(add.opts.is_private, true)
		end
		helpers.assert_eq(w.counts(), "0 2 0")
		helpers.assert_eq(started({ social_security_number = "18506" }).triggers(), "18506>18506")
		helpers.assert_eq(started({ social_security_number = "1850" }).triggers(), "")
		helpers.assert_eq(started({ social_security_number = 1850675 }).triggers(), "18506>1850675")
	end)

	helpers.it("registers the plain and spaced IBAN prefixes from six characters, any case (dynamic-prefixes-ids)", function()
		local w = started({ iban = "FR76 3000 6000" })
		helpers.assert_eq(w.triggers(), "FR7630>FR7630006000,FR76 30>FR76 3000 6000")
		for _, add in ipairs(w.adds) do
			helpers.assert_eq(add.opts.field, "iban")
			helpers.assert_eq(add.opts.is_case_sensitive, false)
			helpers.assert_eq(add.opts.is_private, true)
			helpers.assert_eq(add.opts.literal_output, true)
		end
		helpers.assert_eq(w.counts(), "0 0 2")
		helpers.assert_eq(started({ iban = "FR7630" }).triggers(), "FR7630>FR7630")
		helpers.assert_eq(started({ iban = "FR763" }).triggers(), "")
	end)
end)

helpers.describe("dynamic prefixes: the menu sections (dynamic-prefixes-menu)", function()
	helpers.it("publishes the group with its families and date descriptions (dynamic-prefixes-menu)", function()
		local today = os.date("*t")
		local iso = string.format("%04d_%02d_%02d", today.year, today.month, today.day)
		local fr = string.format("%02d/%02d/%04d", today.day, today.month, today.year)
		local w = started(nil, { locale = { ["dynamichotstrings.group_label"] = "Dynamic", ["menu.phone"] = "Phones" } })
		helpers.assert_eq(w.group.name, "dynamichotstrings")
		helpers.assert_eq(w.group.label, "Dynamic")
		local s = w.group.sections
		helpers.assert_eq(#s, #FAMILIES)
		helpers.assert_eq(s[1].description, "dt" .. STAR .. " inserts current date (" .. fr .. ")")
		helpers.assert_true(s[2].description:find("^date" .. STAR .. " inserts long date %(.+ " .. today.year .. "%)$") ~= nil)
		helpers.assert_eq(s[3].description, "td" .. STAR .. " inserts current date (" .. iso .. ")")
		helpers.assert_eq(s[4].name, "-")
		helpers.assert_eq(s[5].description, "Phones")
		helpers.assert_eq(s[1].count, 1)
		helpers.assert_eq(s[5].count, 0)
		helpers.assert_eq(s[8].description, nil)
		helpers.assert_eq(s[8].is_module_placeholder, true)
		helpers.assert_eq(s[8].name, "module")
	end)

	helpers.it("fills the date into translated descriptions (dynamic-prefixes-menu)", function()
		local today = os.date("*t")
		local w = started(nil, { locale = { ["dynamichotstrings.datefr"] = "A {date}",
			["dynamichotstrings.datelongfr"] = "B {date}", ["dynamichotstrings.date"] = "C {date}" } })
		local s = w.group.sections
		helpers.assert_eq(s[1].description, "A " .. string.format("%02d/%02d/%04d", today.day, today.month, today.year))
		helpers.assert_true(s[2].description:match("^B %a+ " .. today.day .. " ") ~= nil, s[2].description)
		helpers.assert_eq(s[3].description, "C " .. string.format("%04d_%02d_%02d", today.year, today.month, today.day))
	end)

	helpers.it("registers again after a reload, and only while it is started (dynamic-prefixes-menu)", function()
		local w = started({ phone_number = "07" })
		helpers.assert_eq(w.hook_group, "dynamichotstrings")
		w.adds = {}
		helpers.assert_eq(w.hook(), true)
		helpers.assert_eq(#w.adds, 2)
		w.engine.stop()
		w.adds = {}
		helpers.assert_eq(w.hook(), true)
		helpers.assert_eq(#w.adds, 0)
	end)

	helpers.it("resets the group context and fails when a mapping or the sort is refused (dynamic-prefixes-menu)", function()
		for _, field in ipairs({ "add_answer", "sort_answer" }) do
			local w = started()
			w[field] = false
			w.log = {}
			helpers.assert_eq(w.engine.inject_data({ phone_number = "07" }), false, field)
			helpers.assert_eq(w.log[#w.log], "context:nil", field)
			helpers.assert_true(w.errors[#w.errors]:find("prefix registration failed", 1, true) ~= nil)
		end
		local w = started()
		w.keymap.set_group_context = function(name) if name == nil then return false end end
		helpers.assert_eq(w.engine.inject_data({ phone_number = "07" }), false, "the context must be released")
		w.keymap.add = nil
		w.keymap.set_group_context = function() end
		helpers.assert_eq(w.engine.inject_data({ phone_number = "07" }), false, "a missing capability is refused")
	end)
end)

local OLD = { phone_number = "07" }
local NEW = { phone_number = "0912" }
local function old_again(w)
	w.adds = {}
	w.hook()
	return w.adds[1].replacement
end

helpers.describe("dynamic prefixes: a change of the personal data (dynamic-prefixes-refresh)", function()
	helpers.it("re-registers the group inside one transaction, then publishes (dynamic-prefixes-refresh)", function()
		local w = started(OLD)
		w.log = {}
		local published = 0
		helpers.assert_eq(w.engine.refresh_personal_data(NEW, function()
			published = published + 1
			w.log[#w.log + 1] = "publish"
			return true
		end), true)
		helpers.assert_eq(published, 1)
		helpers.assert_eq(w.log[1], "tx:dynamic_personal_data_refresh")
		helpers.assert_eq(w.log[2], "disable")
		helpers.assert_eq(w.log[3], "enable")
		helpers.assert_eq(w.log[#w.log], "publish")
		helpers.assert_eq(w.counts(), "4 0 0")
		helpers.assert_eq(old_again(w), "0912")
	end)

	helpers.it("only updates the counts of a switched-off group (dynamic-prefixes-refresh)", function()
		local w = started(OLD)
		w.enabled = false
		w.log = {}
		helpers.assert_eq(w.engine.refresh_personal_data(NEW, function() return true end), true)
		helpers.assert_eq(table.concat(w.log, ","), "tx:dynamic_personal_data_refresh")
		helpers.assert_eq(w.counts(), "4 0 0")
	end)

	helpers.it("restores the data and the counts when any step refuses (dynamic-prefixes-refresh)", function()
		local cases = {
			function(w) w.disable_answer = false end,
			function(w) w.enable_answer = false end,
			function() return function() return false end end,
			function() return function() return "yes" end end,
			function() return function() error("secret") end end,
			function(w) w.keymap.registry_transaction = function(_, fn) fn() return false end end,
			function(w) w.keymap.registry_transaction = function() error("secret") end end,
			function(w) w.keymap.registry_transaction = function(_, fn) w.engine.stop() return fn() end end,
		}
		for index, case in ipairs(cases) do
			local w = started(OLD)
			local hook = w.hook
			local publisher = case(w) or function() return true end
			helpers.assert_eq(w.engine.refresh_personal_data(NEW, publisher), false, "case " .. index)
			helpers.assert_eq(w.counts(), "2 0 0", "case " .. index)
			helpers.assert_true(w.errors[#w.errors]:find("rolled back", 1, true) ~= nil, "case " .. index)
			if index < 8 then
				w.adds, w.hook = {}, hook
				w.hook()
				helpers.assert_eq(w.adds[1].replacement, "07", "case " .. index)
			end
		end
	end)

	helpers.it("does not publish once the engine was stopped by a reload (dynamic-prefixes-refresh)", function()
		local w = started(OLD)
		w.keymap.enable_group = function() w.engine.stop() return true end
		local published = false
		helpers.assert_eq(w.engine.refresh_personal_data(NEW, function() published = true return true end), false)
		helpers.assert_eq(published, false)
	end)
end)

helpers.describe("dynamic prefixes: a change of the personal data, part 2 (dynamic-prefixes-refresh)", function()
	helpers.it("refuses a malformed call, a stopped engine and a keymap missing a step (dynamic-prefixes-refresh)", function()
		local w = started(OLD)
		local function never() error("must not publish") end
		local published = 0
		local function count() published = published + 1 return true end
		w.log = {}
		helpers.assert_eq(w.engine.refresh_personal_data("x", count), false)
		helpers.assert_eq(w.engine.refresh_personal_data(NEW, "x"), false)
		helpers.assert_eq(published, 0, "a malformed table is never published")
		helpers.assert_eq(#w.log, 0, "a malformed call reaches no registry step")
		for _, capability in ipairs({ "disable_group", "enable_group", "is_group_enabled", "registry_transaction" }) do
			local kept = w.keymap[capability]
			w.keymap[capability] = nil
			w.log = {}
			helpers.assert_eq(w.engine.refresh_personal_data(NEW, never), false, capability)
			helpers.assert_eq(#w.log, 0, capability)
			helpers.assert_true(w.errors[#w.errors]:find("keymap." .. capability, 1, true) ~= nil)
			w.keymap[capability] = kept
		end
		w.fence = false
		w.log = {}
		helpers.assert_eq(w.engine.refresh_personal_data(NEW, never), false, "a visible preview cannot be revoked")
		helpers.assert_eq(#w.log, 0)
		local stopped = world()
		helpers.assert_eq(stopped.engine.refresh_personal_data(NEW, never), false)
		helpers.assert_true(stopped.errors[1]:find("before RulesEngine start", 1, true) ~= nil)
	end)
end)
