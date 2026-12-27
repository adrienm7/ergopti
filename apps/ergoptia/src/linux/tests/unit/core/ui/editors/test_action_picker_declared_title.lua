--- tests/unit/core/ui/editors/test_action_picker_declared_title.lua

--- ==============================================================================
--- MODULE: Action Picker Declared Title (Linux)
--- DESCRIPTION:
--- A picker opened with a declared title shows it only while the declaration,
--- its options and the window manager are the ones it was prepared with. Any of
--- them replaced on the way refuses the picker, and the binding already open
--- keeps its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.unit.core.ui.editors.action_picker_window").with_picker

local MANAGER = "core.ui.ui.webview_manager"

--- @return table opts A declared title's options.
local function declared()
	return { presentation_id = "tap_hold_action", presentation_suffix = "K1", items = {}, current = "copy" }
end

-- What can change under a title being prepared: each entry replaces one thing.
local CHANGES = {
	["its options gain a metatable"] = function(_, opts) setmetatable(opts, {}) end,
	["its options name another title"] = function(_, opts) opts.presentation_id = "other" end,
	["its options name another suffix"] = function(_, opts) opts.presentation_suffix = "K2" end,
	["its options gain a title"] = function(_, opts) opts.title = "Forged" end,
	["its options gain a label"] = function(_, opts) opts.label = "Forged" end,
	["the window manager gains a metatable"] = function(fixture) setmetatable(fixture.manager, {}) end,
	["another window manager is loaded"] = function() package.loaded[MANAGER] = {} end,
	["the preparation is replaced"] = function(fixture) fixture.manager.prepare_app_contextual_title = function() end end,
	["the title reader is replaced"] = function(fixture) fixture.manager.contextual_title_fields = function() end end,
	["the title check is replaced"] = function(fixture) fixture.manager.contextual_title_current = function() return true end end,
	["the show is replaced"] = function(fixture) fixture.manager.show = function() return true end end,
	["the script evaluation is replaced"] = function(fixture) fixture.manager.eval_js = function() return true end end,
	["the title is withdrawn"] = function(fixture) fixture.title_withdrawn = true end,
}

--- Runs a change while one function of the manager answers.
local function during(fixture, name, change)
	local original = fixture.manager[name]
	fixture.manager[name] = function(...)
		local answers = { original(...) }
		change()
		return unpack(answers)
	end
end

helpers.describe("action picker with a declared title (Linux)", function()
	helpers.it("shows the title under its receipt, and leaves the options as they were", function()
		with_picker(function(bridge, fixture)
			local opts = declared()
			helpers.assert_eq(fixture.open("Left tap", opts), true)
			helpers.assert_eq({ fixture.prepared.id, fixture.prepared.suffix, fixture.prepared.opts == opts },
				{ "tap_hold_action", "K1", true })
			helpers.assert_eq({ fixture.shows[1].app, fixture.shows[1].locale }, { "action_picker" })
			helpers.assert_true(fixture.shows[1].receipt == fixture.prepared)
			helpers.assert_eq({ bridge.pending_opts.title, bridge.pending_opts.current }, { "Title tap_hold_action K1", "copy" })
			helpers.assert_eq(opts, declared())
			fixture.post({ action = "ready" })
			helpers.assert_eq(fixture.pushed().title, "Title tap_hold_action K1")
			fixture.post({ action = "confirm", id = "copy" })
			helpers.assert_eq(fixture.picks[1].id, "copy")
		end)
	end)

	for name, spoil in pairs({
		["options with a metatable"] = function(opts) setmetatable(opts, {}) end,
		["a suffix without its title"] = function(opts) opts.presentation_id = nil end,
		["a title without its suffix"] = function(opts) opts.presentation_suffix = nil end,
		["a title of its own"] = function(opts) opts.title = "Forged" end,
		["a label of its own"] = function(opts) opts.label = "Forged" end,
	}) do
		helpers.it("refuses " .. name .. " before preparing anything", function()
			with_picker(function(bridge, fixture)
				local opts = declared()
				spoil(opts)
				helpers.assert_eq(fixture.open("Left tap", opts), false)
				helpers.assert_eq({ fixture.prepared == nil, #fixture.shows, bridge.is_open() }, { true, 0, false })
			end)
		end)
	end

	for _, port in ipairs({ "prepare_app_contextual_title", "contextual_title_fields", "contextual_title_current", "eval_js" }) do
		helpers.it("refuses a window manager without " .. port, function()
			with_picker(function(_, fixture)
				fixture.manager[port] = nil
				helpers.assert_eq(fixture.open("Left tap", declared()), false)
				helpers.assert_eq({ fixture.prepared == nil, #fixture.shows, #fixture.owners }, { true, 0, 0 })
			end)
		end)
	end

	helpers.it("refuses a title the manager does not prepare, does not name or holds no more", function()
		for _, change in ipairs({
			function(manager) manager.prepare_app_contextual_title = function() end end,
			function(manager) manager.contextual_title_fields = function() return 7 end end,
			function(manager) manager.contextual_title_current = function() return "yes" end end,
		}) do
			with_picker(function(bridge, fixture)
				change(fixture.manager)
				helpers.assert_eq(fixture.open("Left tap", declared()), false)
				helpers.assert_eq({ #fixture.shows, #fixture.owners, bridge.is_open() }, { 0, 0, false })
			end)
		end
	end)

	helpers.it("refuses a title it was given no receipt for, whatever the manager then answers", function()
		with_picker(function(_, fixture)
			fixture.manager.prepare_app_contextual_title = function() end
			fixture.manager.contextual_title_current = function() return true end
			fixture.manager.contextual_title_fields = function() return "Forged" end
			helpers.assert_eq(fixture.open("Left tap", declared()), false)
			helpers.assert_eq(#fixture.shows, 0)
		end)
	end)

	helpers.it("does not read the title of a declaration withdrawn while it was prepared", function()
		with_picker(function(_, fixture)
			local read = 0
			during(fixture, "contextual_title_fields", function() read = read + 1 end)
			during(fixture, "prepare_app_contextual_title", function() fixture.title_withdrawn = true end)
			helpers.assert_eq(fixture.open("Left tap", declared()), false)
			helpers.assert_eq(read, 0)
		end)
	end)
end)

helpers.describe("action picker whose declared title changes on the way (Linux)", function()
	for _, stage in ipairs({ "prepare_app_contextual_title", "contextual_title_fields" }) do
		for name, change in pairs(CHANGES) do
			helpers.it("opens nothing when " .. name .. " during " .. stage, function()
				with_picker(function(bridge, fixture)
					fixture.open("Before")
					local opts = declared()
					local later = 0
					if stage == "prepare_app_contextual_title" then
						during(fixture, "contextual_title_current", function() later = later + 1 end)
					end
					during(fixture, stage, function() change(fixture, opts) end)
					helpers.assert_eq(fixture.open("Left tap", opts), false)
					helpers.assert_eq({ #fixture.shows, #fixture.hides, #fixture.owners }, { 1, 0, 1 })
					helpers.assert_eq(bridge.pending_opts.title, "Before")
					helpers.assert_eq(later, name == "the title is withdrawn" and stage == "prepare_app_contextual_title" and 1 or 0)
				end)
			end)
		end
	end

	for name, change in pairs(CHANGES) do
		helpers.it("opens no window when " .. name .. " during the hide of the previous one", function()
			with_picker(function(bridge, fixture)
				fixture.open("Before")
				local opts = declared()
				during(fixture, "hide", function() change(fixture, opts) end)
				helpers.assert_eq(fixture.open("Left tap", opts), false)
				helpers.assert_eq({ #fixture.shows, #fixture.owners, bridge.is_open() }, { 1, 1, false })
				helpers.assert_eq(bridge.pending_opts, nil, "the hidden picker leaves no options behind")
			end)
		end)

		helpers.it("closes the window it opened when " .. name .. " during its show", function()
			with_picker(function(bridge, fixture)
				local opts = declared()
				during(fixture, "show", function() change(fixture, opts) end)
				local hidden = 0
				local hide = fixture.manager.hide
				fixture.manager.hide = function(app)
					hidden = hidden + 1
					return hide(app)
				end
				helpers.assert_eq(fixture.open("Left tap", opts), false)
				if name == "another window manager is loaded" then
					helpers.assert_eq(hidden, 0, "a manager that did not open the window is not asked to close it")
				else
					helpers.assert_eq({ hidden, bridge.is_open(), fixture.owners[1].retired }, { 1, false, 1 })
				end
			end)
		end)

		helpers.it("tells the ready page nothing when " .. name .. " after it opened", function()
			with_picker(function(_, fixture)
				local opts = declared()
				helpers.assert_true(fixture.open("Left tap", opts))
				change(fixture, opts)
				fixture.post({ action = "ready" })
				helpers.assert_eq(#fixture.scripts, 0)
				helpers.assert_eq(fixture.logged("warn bridge.action_picker Action picker init() not pushed: its window was replaced or closed."), 1)
			end)
		end)
	end
end)

helpers.describe("action picker whose declared title is withdrawn late (Linux)", function()
	helpers.it("shows nothing when the title is withdrawn while the programs are discovered", function()
		with_picker(function(bridge, fixture)
			local providers = package.loaded["core.process.adapters.program_providers"]
			local create = providers.create
			providers.create = function()
				fixture.title_withdrawn = true
				return create()
			end
			helpers.assert_eq(fixture.open("Left tap", declared()), false)
			helpers.assert_eq({ #fixture.shows, bridge.is_open(), fixture.owners[1].retired }, { 0, false, 1 })
			helpers.assert_eq(fixture.logged("error bridge.action_picker Action picker native window could not be opened."), 1)
		end)
	end)

	for name, encode in pairs({
		["raises"] = function() error("no such value") end, ["answers nothing"] = function() end,
	}) do
		helpers.it("says the window was replaced, not that the encoding failed, when both do: it " .. name, function()
			local during_encoding
			with_picker(function(_, fixture)
				fixture.open("Left tap", declared())
				during_encoding = function() fixture.title_withdrawn = true end
				fixture.post({ action = "ready" })
				helpers.assert_eq({ fixture.logged("Action picker init() not pushed"), fixture.logged("error") }, { 1, 0 })
			end, { ["core.text.engine.json"] = { encode = function()
				during_encoding()
				return encode()
			end } })
		end)
	end

	helpers.it("prepares nothing for a page whose title was already withdrawn", function()
		with_picker(function(_, fixture)
			fixture.open("Left tap", declared())
			fixture.title_withdrawn = true
			fixture.post({ action = "ready" })
			helpers.assert_eq({ fixture.logged("Action picker init() not pushed"), fixture.logged("error") }, { 1, 0 })
		end, { ["core.text.engine.json"] = {} })
	end)

	for name, change in pairs({
		["the pending options are replaced"] = function(bridge) bridge.pending_opts = { title = "Forged", items = {} } end,
		["the pending options gain a metatable"] = function(bridge) setmetatable(bridge.pending_opts, {}) end,
		["the pending title is rewritten"] = function(bridge) bridge.pending_opts.title = "Forged" end,
	}) do
		helpers.it("pushes nothing when " .. name, function()
			with_picker(function(bridge, fixture)
				fixture.open("Left tap", declared())
				change(bridge)
				fixture.post({ action = "ready" })
				helpers.assert_eq(#fixture.scripts, 0)
				helpers.assert_eq(fixture.logged("Action picker init() not pushed"), 1)
			end)
		end)
	end
end)

helpers.describe("action picker with a declared title, reentered (Linux)", function()
	for _, stage in ipairs({ "prepare_app_contextual_title", "contextual_title_fields" }) do
		for _, ending in ipairs({ "stays open", "is closed again" }) do
			helpers.it("yields to a picker opened during " .. stage .. " that " .. ending, function()
				with_picker(function(bridge, fixture)
					local original = fixture.manager[stage]
					local reentered, read = false, 0
					if stage == "prepare_app_contextual_title" then
						during(fixture, "contextual_title_fields", function() read = read + 1 end)
					end
					fixture.manager[stage] = function(...)
						if reentered then return original(...) end
						reentered = true
						helpers.assert_true(fixture.open("Later"))
						if ending == "is closed again" then fixture.post({ action = "cancel" }) end
						return original(...)
					end
					helpers.assert_eq(fixture.open("Left tap", declared()), false)
					helpers.assert_eq({ #fixture.shows, read }, { 1, 0 })
					helpers.assert_eq(bridge.is_open(), ending == "stays open")
				end)
			end)
		end
	end
end)
