--- tests/unit/hotstrings/engine/preview/test_preview_settings_refusals.lua

--- ==============================================================================
--- MODULE: Preview Settings Answers and Refusals — Unit Tests (Linux)
--- DESCRIPTION:
--- What the preview toggles answer, store, push into the preview window and
--- log: unknown names, values that are not booleans, a write that fails, a
--- preview module without its entry point and the start-up count.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")

local MODULE = "hotstrings.engine.preview_settings"
local NAMES = { "star", "autocorrect", "ai", "colored", "glyphs", "announce" }

--- Runs `body` with a fresh owner over in-memory preferences.
--- @param options table|nil { default, refuse }.
--- @param body function body(subject, store): store.values, store.writes.
local function with_owner(options, body)
	options = options or {}
	local store = { values = {}, writes = {} }
	local function default_for()
		if options.default ~= nil then return options.default end
		return true
	end
	local function write(path, value, notice)
		store.writes[#store.writes + 1] = { path = path, value = value }
		if options.refuse then return false end
		store.values[path] = value
		if notice then notice() end
		return true
	end
	local previous = package.loaded[MODULE]
	local ok, problem = pcall(Seams.with_modules, {
		["hotstrings.engine.matcher.preferences"] = {
			get = function(path)
				if store.values[path] == nil then return default_for() end
				return store.values[path]
			end,
			is_explicit = function(path) return store.values[path] ~= nil end,
			set = write,
			set_with_notice = write,
		},
		["menu.engine.manifest_reader"] = { default_for = default_for },
	}, function()
		package.loaded[MODULE] = nil
		body(require(MODULE), store)
	end)
	package.loaded[MODULE] = previous
	if not ok then error(problem, 0) end
end

helpers.describe("preview settings refusals: names and values", function()
	helpers.it("preview settings refusals, labels every toggle with its own translated text", function()
		local i18n = require("core.i18n.engine.i18n")
		with_owner(nil, function(subject)
			local seen = {}
			for index, toggle in ipairs(subject.toggles()) do
				helpers.assert_eq(toggle.name, NAMES[index])
				local text = i18n.get(toggle.label)
				helpers.assert_true(text ~= "" and text ~= toggle.label, toggle.name .. " has a translation")
				helpers.assert_nil(seen[text], toggle.name .. " shares no label")
				seen[text] = true
			end
			helpers.assert_eq(#subject.toggles(), #NAMES)
		end)
	end)

	for _, call in ipairs({ "default", "get", "set" }) do
		helpers.it("preview settings refusals, answers false and names the unknown toggle in " .. call, function()
			with_owner(nil, function(subject, store)
				local answer
				local lines = Seams.logs(function() answer = subject[call]("nothing", true) end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(lines, { "error|" .. call .. "(): 'nothing' is not a preview toggle." })
				helpers.assert_eq(#store.writes, 0)
			end)
		end)
	end

	helpers.it("preview settings refusals, never calls an unknown toggle customised", function()
		with_owner(nil, function(subject) helpers.assert_eq(subject.is_customised("nothing"), false) end)
	end)

	helpers.it("preview settings refusals, answers false for a default that is no boolean", function()
		with_owner({ default = "yes" }, function(subject)
			local answer
			local lines = Seams.logs(function() answer = subject.default("star") end)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(lines, { "error|The manifest declares no boolean default for '"
				.. subject.toggles()[1].manifest .. "'." })
		end)
	end)

	helpers.it("preview settings refusals, is customised only by a choice that differs from the default", function()
		with_owner(nil, function(subject, store)
			local path = subject.toggles()[1].manifest
			helpers.assert_eq(subject.is_customised("star"), false)
			store.values[path] = true
			helpers.assert_eq(subject.is_customised("star"), false)
			store.values[path] = false
			helpers.assert_eq(subject.is_customised("star"), true)
		end)
	end)

	helpers.it("preview settings refusals, stores no value that is not a boolean", function()
		with_owner(nil, function(subject, store)
			local answer
			local lines = Seams.logs(function() answer = subject.set("star", "yes") end)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(lines, { "error|set(): 'star' requires a boolean." })
			helpers.assert_eq(#store.writes, 0)
		end)
	end)

	helpers.it("preview settings refusals, announces only a change that was persisted", function()
		for _, refuse in ipairs({ false, true }) do
			with_owner({ refuse = refuse }, function(subject)
				local path, told = subject.toggles()[1].manifest, {}
				subject.init(function(name, value) told[#told + 1] = name .. "=" .. tostring(value) end)
				local answer
				local lines = Seams.logs(function() answer = subject.set("star", false) end)
				helpers.assert_eq(answer, not refuse)
				helpers.assert_eq(told, refuse and {} or { "star=false" })
				helpers.assert_eq(lines, { refuse
					and "error|Could not persist '" .. path .. "' — the change would be lost at restart."
					or "debug|Preview toggle star: false." })
			end)
		end
	end)
end)

helpers.describe("preview settings refusals: the preview window and start-up", function()
	for name, preview in pairs({ ["no module"] = false, ["a module without the entry point"] = {},
		["an entry point that is no function"] = { set_enabled = true } }) do
		helpers.it("preview settings refusals, applies nothing to " .. name, function()
			with_owner(nil, function(subject)
				local applied
				local lines = Seams.logs(function() applied = subject.apply(preview or nil) end)
				helpers.assert_eq(applied, 0)
				helpers.assert_eq(lines, { "error|apply(): the preview module has no set_enabled — toggles not applied." })
			end)
		end)
	end

	helpers.it("preview settings refusals, pushes every toggle and says how many", function()
		with_owner(nil, function(subject)
			local pushed, applied = {}, nil
			local lines = Seams.logs(function()
				applied = subject.apply({ set_enabled = function(name) pushed[#pushed + 1] = name end })
			end)
			helpers.assert_eq(applied, #NAMES)
			helpers.assert_eq(pushed, NAMES)
			helpers.assert_eq(lines, { "debug|Applied 6 preview toggle(s)." })
		end)
	end)

	helpers.it("preview settings refusals, counts the toggles the user chose at start-up", function()
		with_owner(nil, function(subject, store)
			store.values[subject.toggles()[1].manifest] = false
			store.values[subject.toggles()[2].manifest] = false
			local lines = Seams.logs(function() subject.init() end)
			helpers.assert_eq(lines, { "start|Initializing…", "success|Initialized (6 toggle(s), 2 user-chosen)." })
			helpers.assert_eq(Seams.tags(function() subject.init() end), { "hotstrings.preview_settings" })
		end)
	end)

	helpers.it("preview settings refusals, drops a change listener that is no function", function()
		with_owner(nil, function(subject)
			local lines = Seams.logs(function() subject.init("listener") end)
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "M.init(): on_change must be a function — change notifications disabled." })
			helpers.assert_true(subject.set("star", false))
		end)
	end)
end)

return helpers
