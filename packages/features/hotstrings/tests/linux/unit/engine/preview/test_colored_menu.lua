--- tests/unit/hotstrings/engine/preview/test_colored_menu.lua

--- Exercises the declared colored preview row through the real tray provider,
--- scalar preference lease and conditional TOML writer. Observations from native
--- callbacks are asserted after the callback has returned.
local helpers = require("tests.helpers")

--- The rows the menu manifest's preview frame draws: one per separator and one
--- per row of each control list a frame entry names, read from the manifest so
--- a new preview switch moves the expectation with it.
--- @return number
local function frame_rows()
	local fh = assert(io.open(require("core.fs.engine.paths").shared("menu/_generated/menu_manifest.json"), "rb"))
	local manifest = assert(require("core.text.engine.json").decode(fh:read("*a")))
	fh:close()
	local count = 0
	for _, entry in ipairs(assert(manifest.hotstrings_preview_frame, "the manifest declares the preview frame")) do
		if entry.type == "---" then
			count = count + 1
		-- A row restricted to one platform states why, and draws no switch.
		elseif not entry.platforms then
			local stem = assert(entry.id:match("^parameter_(preview_.+)$"), entry.id)
			local rows = manifest[stem .. "_control"] or manifest[stem .. "_controls"]
			helpers.assert_type(rows, "table", entry.id .. " must name a manifest control list")
			count = count + #rows
		end
	end
	return count
end
-- The three presence switches start explicitly off, whatever their shipped
-- default, so each case toggles one of them on from a known state.
local SOURCE = '# retained header\n[hotstrings]\npreview_colored_tooltips = true\n'
	.. 'preview_star_enabled = false\npreview_autocorrect_enabled = false\npreview_ai_enabled = false\n'
	.. 'future = "kept" # retained\n'

--- Runs a body with the actual scalar owner routed to private independent bytes.
--- @param body function Receives owner, settings, private path and sandbox.
local function with_preferences(body, source, fresh_writer)
	local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
	local loaded = {}; for name, value in pairs(package.loaded) do loaded[name] = value end
	-- A refused write is told in a native error dialog: it is answered here and
	-- never shown (tests/support/dialog_host_guard.lua). A case that counts the
	-- dialogs replaces os.execute again inside the body.
	local execute = os.execute
	os.execute = function(command)
		if type(command) == "string" and command:find("dialog_host.lua", 1, true) then return 0 end
		return execute(command)
	end
	local ok, err = pcall(function()
		Sandbox.with_config(source or SOURCE, function(path)
			local paths = {}; for key, value in pairs(require("settings.engine.paths")) do paths[key] = value end
			paths.config = function() return path end
			package.loaded["settings.engine.paths"] = paths
			package.loaded["hotstrings.engine.matcher.preferences"] = nil
			package.loaded["hotstrings.engine.preview_settings"] = nil
			if fresh_writer then package.loaded["core.text.engine.toml_codec.writer"] = nil end
			local Preferences = require("hotstrings.engine.matcher.preferences")
			assert(Preferences.refresh())
			body(Preferences, require("hotstrings.engine.preview_settings"), path, Sandbox)
		end)
	end)
	os.execute = execute
	for name in pairs(package.loaded) do if loaded[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(loaded) do package.loaded[name] = value end
	if not ok then error(err, 0) end
end

local function menu_controls(paused, relabel, magic_relabel, presence_options)
	local paths = require("core.fs.engine.paths")
	local i18n = require("core.i18n.engine.i18n")
	local original = package.loaded["menu.engine.manifest_menu"]
	local observations = { writes = 0, redraws = 0 }
	local renderer = assert(require("menu.engine.renderer").new({
		platform = "linux",
		manifest_path = function() return paths.shared("menu/_generated/menu_manifest.json") end,
		json_decode = function(raw)
			local value = assert(require("core.text.engine.json").decode(raw))
			if relabel then value.preview_colored_control[1].i18n = "button.ok" end
			if magic_relabel and value.preview_magic_control then value.preview_magic_control[1].i18n = "button.ok" end
			if presence_options and value.preview_presence_controls then
				local rows = value.preview_presence_controls
				if presence_options.relabel then rows[1].i18n = "button.ok" end
				if presence_options.reverse then rows[1], rows[2] = rows[2], rows[1] end
			end
			return value
		end,
		i18n = i18n,
		logger = require("core.logger.engine.shim"),
	}))
	-- Forward the actual renderer's own methods through a plain observer facade.
	-- Native source admission deliberately does not acquire inherited methods.
	local facade = {}; for key, value in pairs(renderer) do facade[key] = value end
	facade.build = function(section, ...)
		local rows = renderer.build(section, ...)
		if section == "word_expanders_menu" then observations.controls = rows end
		return rows
	end
	package.loaded["menu.engine.manifest_menu"] = facade
	local ctx = {
		paused = paused,
		config = {
			-- Hotstrings on: an off category grays its submenu (category-off rule).
			any_enabled = function() return true end,
			get_groups = function() return {} end,
			get_categories = function() return {} end,
			language_packs = function() return {} end,
			resolve = function() return { delay = 0.75, color = "#1e88e5", has_override = false } end,
			get_base_delay = function() return 0.75 end,
			has_base_delay_override = function() return false end,
		},

		on_menu_changed = function() observations.redraws = observations.redraws + 1 end,
		on_toggle_pause = function() end,
		on_quit = function() end,
	}
	ctx.is_paused = function() return ctx.paused end
	local passed, rows = pcall(function() return helpers.load_module("menu.ui.builder.builder").build(ctx) end)
	package.loaded["menu.engine.manifest_menu"] = original
	if not passed then error(rows, 0) end
	local function find(items)
		for _, row in ipairs(items or {}) do
			if row.title == i18n.get("menu.hotstrings.preview_bubbles") then return row.menu end
			local found = find(row.menu); if found then return found end
		end
	end
	return assert(find(rows), "the real preview provider must be present"), ctx, observations
end



helpers.describe("declared coloured preview native row", function()
	helpers.it("uses the shared label and keeps the three presence rows plus separator", function()
		with_preferences(function(_, _, _, _)
			local rows = menu_controls(false, true)
			local i18n = require("core.i18n.engine.i18n")
			helpers.assert_eq(#rows, frame_rows())
			for index, label in ipairs({ "tooltip_magic", "tooltip_autocorrect", "tooltip_ai" }) do
				helpers.assert_eq(rows[index].title, i18n.get("menu.hotstrings." .. label))
			end
			helpers.assert_eq(rows[4].title, "-")
			helpers.assert_eq(rows[5].title, i18n.get("button.ok"))
			helpers.assert_eq(rows[5].checked, true)
			-- The category-symbol switch follows the colors, on by default.
			helpers.assert_eq(rows[6].title, i18n.get("menu.hotstrings.tooltip_glyphs"))
			helpers.assert_eq(rows[6].checked, true)
			-- The screen-reader switch follows in its own section, on by default.
			helpers.assert_eq(rows[7].title, "-")
			helpers.assert_eq(rows[8].title, i18n.get("menu.hotstrings.tooltip_announcements"))
			helpers.assert_eq(rows[8].checked, true)
		end)
	end)
	helpers.it("does not refresh or change physical data while the durable lease refuses", function()
		with_preferences(function(Preferences, Settings, path, sandbox)
			local owner = {}; assert(Preferences.acquire(owner))
			local rows, _, observations = menu_controls(false)
			local outcome = rows[5].fn()
			assert(Preferences.release(owner))
			helpers.assert_eq(outcome, false)
			helpers.assert_eq(observations.redraws, 0)
			helpers.assert_eq(Settings.get("colored"), true)
			helpers.assert_eq(sandbox.read_bytes(path), SOURCE)
		end)
	end)
	for _, mode in ipairs({ "false", "throw" }) do
		helpers.it("retains the source and redraw posture after writer " .. mode, function()
			with_preferences(function(_, Settings, path, sandbox)
				local Writer = require("core.text.engine.toml_codec.writer"); local original = Writer.batch_write
				Writer.batch_write = function() if mode == "throw" then error("injected refusal", 0) end; return false end
				local outcome, observed
				local ok, err = pcall(function()
					local rows, _, observations = menu_controls(false)
					local entered, result = pcall(rows[5].fn); outcome = entered and result or false; observed = observations.redraws
				end)
				Writer.batch_write = original
				if not ok then error(err, 0) end
				helpers.assert_eq(outcome, false)
				helpers.assert_eq(observed, 0)
				helpers.assert_eq(Settings.get("colored"), true)
				helpers.assert_eq(sandbox.read_bytes(path), SOURCE)
			end)
		end)
	end
	helpers.it("retains existing paused configuration access and refreshes only after actual durable ACK", function()
		with_preferences(function(Preferences, Settings, path, sandbox)
			local rows, ctx, observations = menu_controls(false)
			ctx.paused = true
			helpers.assert_eq(rows[5].fn(), true)
			helpers.assert_eq(observations.redraws, 1)
			helpers.assert_eq(Settings.get("colored"), false)
			assert(Preferences.refresh())
			helpers.assert_eq(Settings.get("colored"), false)
			helpers.assert_true(sandbox.read_bytes(path):find('future = "kept" # retained', 1, true) ~= nil)
		end)
	end)
end)


--- Runs a body with the desktop notifier replaced by a recorder.
--- @param body function Receives the list of { text, level } sent.
local function with_recording_notifier(body)
	local original, sent = package.loaded["platform.system.notifier"], {}
	package.loaded["platform.system.notifier"] = { send = function(text, opts)
		sent[#sent + 1] = { text = text, level = opts and opts.level }
		return true
	end }
	local ok, err = pcall(body, sent)
	package.loaded["platform.system.notifier"] = original
	if not ok then error(err, 0) end
end

helpers.describe("preview bubble toggles notify like the macOS menu", function()
	helpers.it("does not duplicate the current preview write's case-twin notice", function()
		with_preferences(function(_, _, path, sandbox)
			local writer = require("core.text.engine.toml_codec.writer")
			local reports, notices, execute = 0, 0, os.execute
			writer.set_case_twin_reporter(function() reports = reports + 1 end)
			local rows, _, observed = menu_controls(false)
			os.execute = function(command) if command:find("dialog_host.lua", 1, true) then notices = notices + 1; return 0 end; return execute(command) end
			local called, result = pcall(rows[1].fn)
			os.execute = execute
			helpers.assert_true(called); helpers.assert_eq(result, false)
			helpers.assert_eq({ reports, notices, observed.redraws }, { 1, 0, 0 })
			helpers.assert_eq(sandbox.read_bytes(path), '[hotstrings]\npreview_star_enabled = false\nPREVIEW_STAR_ENABLED = true\n')
		end, '[hotstrings]\npreview_star_enabled = false\nPREVIEW_STAR_ENABLED = true\n', true)
	end)
	helpers.it("does not claim a saved toggle was reverted when its post-save callback raises", function()
		with_preferences(function(_, Settings, path, sandbox)
			Settings.init(function() error("inert post-save failure") end)
			local rows = menu_controls(false)
			local execute, notices = os.execute, 0
			os.execute = function(command)
				if command:find("dialog_host.lua", 1, true) then notices = notices + 1; return 0 end
				return execute(command)
			end
			local ok = pcall(rows[1].fn)
			os.execute = execute
			helpers.assert_eq(ok, false)
			helpers.assert_eq(notices, 0)
			helpers.assert_true(sandbox.read_bytes(path) ~= SOURCE)
			helpers.assert_eq(Settings.get("star"), true)
		end)
	end)
	helpers.it("reports real persistence refusals for every preview toggle", function()
		with_preferences(function(_, _, path, sandbox)
			local rows, _, observations = menu_controls(false)
			local rename, execute, notices, attempts = os.rename, os.execute, 0, 0
			os.rename = function(from, to)
				if to == path then attempts = attempts + 1; return false, "inert refusal" end
				return rename(from, to)
			end
			os.execute = function(command)
				if command:find("dialog_host.lua", 1, true) then notices = notices + 1; return 0 end
				return execute(command)
			end
			local ok, err = pcall(function()
				for _, index in ipairs({ 1, 2, 3, 5 }) do helpers.assert_eq(rows[index].fn(), false) end
			end)
			os.rename, os.execute = rename, execute
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(attempts, 4)
			helpers.assert_eq(notices, 4)
			helpers.assert_eq(observations.redraws, 0)
			helpers.assert_eq(sandbox.read_bytes(path), SOURCE)
		end)
	end)
	helpers.it("announces the new state of the colored bubble and nothing when the write is refused", function()
		with_preferences(function(Preferences, _, _, _)
			with_recording_notifier(function(sent)
				local i18n = require("core.i18n.engine.i18n")
				local lease = {}; assert(Preferences.acquire(lease))
				local refused_rows = menu_controls(false)
				helpers.assert_eq(refused_rows[5].fn(), false)
				assert(Preferences.release(lease))
				helpers.assert_eq(#sent, 0, "a refused toggle must not claim a new state")
				local rows = menu_controls(false)
				helpers.assert_eq(rows[5].fn(), true)
				helpers.assert_eq(sent, { { text = i18n.get("menu.hotstrings.notify_bubble_colored"), level = "error" } })
			end)
		end)
	end)
end)


helpers.describe("coloured provider locale contract", function()
	helpers.it("uses all twenty-one actual catalogues without disturbing provider order", function()
		with_preferences(function(_, _, _, _)
			local i18n = require("core.i18n.engine.i18n")
			local observed = {}
			local ok, err = pcall(function()
				for _, code in ipairs({ "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no", "pl", "pt", "ru", "sv", "tr", "uk", "zh" }) do
					local path = require("core.fs.engine.paths").shared("core/i18n/data/locales/" .. code .. ".json")
					local file = assert(io.open(path, "rb")); local raw = file:read("*a"); file:close()
					local catalog = assert(require("core.text.engine.json").decode(raw))
					local translated = {}; for key, value in pairs(i18n) do translated[key] = value end
					translated.get = function(key) return catalog[key] or key end
					package.loaded["core.i18n.engine.i18n"] = translated
					local rows = menu_controls(false)
					observed[#observed + 1] = { rows = rows, expected = catalog["menu.hotstrings.tooltip_colored"],
						glyphs = catalog["menu.hotstrings.tooltip_glyphs"] }
				end
			end)
			package.loaded["core.i18n.engine.i18n"] = i18n
			if not ok then error(err, 0) end
			helpers.assert_eq(package.loaded["core.i18n.engine.i18n"], i18n)
			helpers.assert_eq(#observed, 21)
			for _, item in ipairs(observed) do
				helpers.assert_eq(#item.rows, frame_rows())
				helpers.assert_eq(item.rows[4].title, "-")
				helpers.assert_eq(item.rows[5].title, item.expected)
				helpers.assert_eq(item.rows[5].checked, true)
				helpers.assert_eq(item.rows[6].title, item.glyphs)
			end
		end)
	end)
end)


helpers.describe("declared magic preview native row", function()
	helpers.it("does not redraw or acknowledge while the real scalar lease refuses", function()
		with_preferences(function(Preferences, Settings, path, sandbox)
			local lease = {}; assert(Preferences.acquire(lease))
			local rows, _, observations = menu_controls(false)
			local outcome = rows[1].fn()
			assert(Preferences.release(lease))
			helpers.assert_eq(outcome, false)
			helpers.assert_eq(observations.redraws, 0)
			helpers.assert_eq(Settings.get("star"), false)
			helpers.assert_eq(sandbox.read_bytes(path), SOURCE)
		end)
	end)
	for _, mode in ipairs({ "false", "throw" }) do
		helpers.it("retains magic physical source after actual writer " .. mode, function()
			with_preferences(function(_, Settings, path, sandbox)
				local Writer = require("core.text.engine.toml_codec.writer"); local original = Writer.batch_write
				Writer.batch_write = function() if mode == "throw" then error("injected refusal", 0) end; return false end
				local outcome, redraws
				local passed, err = pcall(function()
					local rows, _, observations = menu_controls(false)
					local entered, result = pcall(rows[1].fn); outcome = entered and result or false; redraws = observations.redraws
				end)
				Writer.batch_write = original
				if not passed then error(err, 0) end
				helpers.assert_eq(outcome, false)
				helpers.assert_eq(redraws, 0)
				helpers.assert_eq(Settings.get("star"), false)
				helpers.assert_eq(sandbox.read_bytes(path), SOURCE)
			end)
		end)
	end
	helpers.it("returns the real ACK and reloads only its own preference while paused", function()
		with_preferences(function(Preferences, Settings, path, sandbox)
			local rows, ctx, observations = menu_controls(false)
			ctx.paused = true
			helpers.assert_eq(rows[1].fn(), true)
			helpers.assert_eq(observations.redraws, 1)
			helpers.assert_eq(Settings.get("star"), true)
			assert(Preferences.refresh())
			helpers.assert_eq(Settings.get("star"), true)
			helpers.assert_eq(Settings.get("colored"), true)
			helpers.assert_true(sandbox.read_bytes(path):find('future = "kept" # retained', 1, true) ~= nil)
		end)
	end)
end)


helpers.describe("magic provider locale contract", function()
	helpers.it("consumes the declaration label while keeping separator and colored siblings", function()
		with_preferences(function()
			local rows = menu_controls(false, false, true)
			local i18n = require("core.i18n.engine.i18n")
			helpers.assert_eq(#rows, frame_rows())
			helpers.assert_eq(rows[1].title, i18n.get("button.ok"))
			helpers.assert_eq(rows[2].title, i18n.get("menu.hotstrings.tooltip_autocorrect"))
			helpers.assert_eq(rows[3].title, i18n.get("menu.hotstrings.tooltip_ai"))
			helpers.assert_eq(rows[4].title, "-")
			helpers.assert_eq(rows[5].title, i18n.get("menu.hotstrings.tooltip_colored"))
			helpers.assert_eq(rows[6].title, i18n.get("menu.hotstrings.tooltip_glyphs"))
		end)
	end)
	helpers.it("uses all twenty-one real catalogues for the magic checkbox", function()
		with_preferences(function()
			local i18n = require("core.i18n.engine.i18n")
			local file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/menus/preview_magic_control.json"), "rb"))
			local raw = file:read("*a"); file:close()
			local corpus = assert(require("core.text.engine.json").decode(raw))
			local observations = {}
			local passed, err = pcall(function()
				for _, code in ipairs(corpus.locales) do
					local locale = assert(io.open(require("core.fs.engine.paths").shared("core/i18n/data/locales/" .. code .. ".json"), "rb"))
					local text = locale:read("*a"); locale:close()
					local catalog = assert(require("core.text.engine.json").decode(text))
					local translated = {}; for key, value in pairs(i18n) do translated[key] = value end
					translated.get = function(key) return catalog[key] or key end
					package.loaded["core.i18n.engine.i18n"] = translated
					observations[#observations + 1] = { rows = menu_controls(false), label = catalog[corpus.row.i18n] }
				end
			end)
			package.loaded["core.i18n.engine.i18n"] = i18n
			if not passed then error(err, 0) end
			helpers.assert_eq(package.loaded["core.i18n.engine.i18n"], i18n)
			helpers.assert_eq(#observations, 21)
			for _, observation in ipairs(observations) do
				helpers.assert_eq(observation.rows[1].title, observation.label)
				helpers.assert_eq(observation.rows[4].title, "-")
				helpers.assert_eq(#observation.rows, frame_rows())
			end
		end)
	end)
end)


helpers.describe("magic preview exact receipt boundary", function()
	helpers.it("refuses nil and truthy nonboolean callback receipts without publishing refresh", function()
		with_preferences(function(_, Settings, path, sandbox)
			local original = Settings.toggle_with_notice
			local observations = {}
			local passed, err = pcall(function()
				for _, kind in ipairs({ "nil", "number" }) do
					Settings.toggle_with_notice = function(name)
						if name ~= "star" then return original(name) end
						if kind == "nil" then return nil end
						return 2
					end
					local rows, _, calls = menu_controls(false)
					local entered, result = pcall(rows[1].fn)
					observations[#observations + 1] = { entered = entered, result = result, redraws = calls.redraws }
				end
			end)
			Settings.toggle_with_notice = original
			if not passed then error(err, 0) end
			helpers.assert_eq(Settings.toggle_with_notice, original)
			helpers.assert_eq(#observations, 2)
			for _, observation in ipairs(observations) do
				helpers.assert_eq(observation.entered, true)
				helpers.assert_eq(observation.result, false)
				helpers.assert_eq(observation.redraws, 0)
			end
			helpers.assert_eq(Settings.get("star"), false)
			helpers.assert_eq(sandbox.read_bytes(path), SOURCE)
		end)
	end)
end)


helpers.describe("declared autocorrection and AI presence receipt", function()
	for _, name in ipairs({ "autocorrect", "ai" }) do
		local position = name == "autocorrect" and 2 or 3
		helpers.it("retains the actual lease and source while " .. name .. " is refused", function()
			with_preferences(function(Preferences, Settings, path, sandbox)
				local lease = {}; assert(Preferences.acquire(lease))
				local rows, _, observations = menu_controls(false)
				local outcome = rows[position].fn()
				assert(Preferences.release(lease))
				helpers.assert_eq(outcome, false)
				helpers.assert_eq(observations.redraws, 0)
				helpers.assert_eq(Settings.get(name), false)
				helpers.assert_eq(sandbox.read_bytes(path), SOURCE)
			end)
		end)
		for _, mode in ipairs({ "false", "throw" }) do
			helpers.it("retains physical " .. name .. " after writer " .. mode, function()
				with_preferences(function(_, Settings, path, sandbox)
					local Writer = require("core.text.engine.toml_codec.writer"); local original = Writer.batch_write
					Writer.batch_write = function() if mode == "throw" then error("injected refusal", 0) end; return false end
					local result, redraws
					local passed, err = pcall(function()
						local rows, _, observed = menu_controls(false)
						local entered, receipt = pcall(rows[position].fn); result = entered and receipt or false; redraws = observed.redraws
					end)
					Writer.batch_write = original
					if not passed then error(err, 0) end
					helpers.assert_eq(result, false)
					helpers.assert_eq(redraws, 0)
					helpers.assert_eq(Settings.get(name), false)
					helpers.assert_eq(sandbox.read_bytes(path), SOURCE)
				end)
			end)
		end
		helpers.it("requires exact true rather than nil or a truthy number for " .. name, function()
			with_preferences(function(_, Settings, path, sandbox)
				local original = Settings.toggle_with_notice; local observations = {}
				local passed, err = pcall(function()
					for _, mode in ipairs({ "nil", "number" }) do
						Settings.toggle_with_notice = function(candidate)
							if candidate ~= name then return original(candidate) end
							if mode == "nil" then return nil end
							return 2
						end
						local rows, _, observed = menu_controls(false)
						local entered, receipt = pcall(rows[position].fn)
						observations[#observations + 1] = { entered = entered, receipt = receipt, redraws = observed.redraws }
					end
				end)
				Settings.toggle_with_notice = original
				if not passed then error(err, 0) end
				helpers.assert_eq(Settings.toggle_with_notice, original)
				helpers.assert_eq(#observations, 2)
				for _, observed in ipairs(observations) do
					helpers.assert_eq(observed.entered, true)
					helpers.assert_eq(observed.receipt, false)
					helpers.assert_eq(observed.redraws, 0)
				end
				helpers.assert_eq(sandbox.read_bytes(path), SOURCE)
			end)
		end)
		helpers.it("acknowledges, redraws and reloads only " .. name .. " while configuration is paused", function()
			with_preferences(function(Preferences, Settings, path, sandbox)
				local rows, ctx, observed = menu_controls(false); ctx.paused = true
				helpers.assert_eq(rows[position].fn(), true)
				helpers.assert_eq(observed.redraws, 1)
				assert(Preferences.refresh())
				helpers.assert_eq(Settings.get(name), true)
				local neighbour = name == "ai" and "autocorrect" or "ai"
				helpers.assert_eq(Settings.get(neighbour), false)
				helpers.assert_eq(Settings.get("colored"), true)
				helpers.assert_true(sandbox.read_bytes(path):find('future = "kept" # retained', 1, true) ~= nil)
			end)
		end)
	end
end)


helpers.describe("ordered presence provider locale contract", function()
	helpers.it("uses all twenty-one actual catalogues in canonical and reversed declaration order", function()
		with_preferences(function()
			local i18n = require("core.i18n.engine.i18n")
			local function read_json(path)
				local file = assert(io.open(path, "rb")); local text = file:read("*a"); file:close()
				return assert(require("core.text.engine.json").decode(text))
			end
			local Paths = require("core.fs.engine.paths")
			local corpus = read_json(Paths.shared("tests/corpus/menus/preview_presence_controls.json"))
			local observations = {}
			local passed, err = pcall(function()
				for _, code in ipairs(corpus.locales) do
					local catalog = read_json(Paths.shared("core/i18n/data/locales/" .. code .. ".json"))
					local translated = {}; for key, value in pairs(i18n) do translated[key] = value end
					translated.get = function(key) return catalog[key] or key end
					package.loaded["core.i18n.engine.i18n"] = translated
					for _, reverse in ipairs({ false, true }) do
						observations[#observations + 1] = { rows = menu_controls(false, false, false, { reverse = reverse }), catalog = catalog, reverse = reverse }
					end
				end
			end)
			package.loaded["core.i18n.engine.i18n"] = i18n
			if not passed then error(err, 0) end
			helpers.assert_eq(package.loaded["core.i18n.engine.i18n"], i18n)
			helpers.assert_eq(#observations, 42)
			for _, observation in ipairs(observations) do
				helpers.assert_eq(#observation.rows, frame_rows())
				for index, expected in ipairs(corpus.rows) do
					local position = observation.reverse and (4 - index) or (index + 1)
					helpers.assert_eq(observation.rows[position].title, observation.catalog[expected.i18n])
					helpers.assert_eq(observation.rows[position].checked, false)
				end
				helpers.assert_eq(observation.rows[4].title, "-")
				helpers.assert_eq(observation.rows[1].title, observation.catalog["menu.hotstrings.tooltip_magic"])
				helpers.assert_eq(observation.rows[5].title, observation.catalog["menu.hotstrings.tooltip_colored"])
				helpers.assert_eq(observation.rows[6].title, observation.catalog["menu.hotstrings.tooltip_glyphs"])
			end
		end)
	end)
	helpers.it("consumes the current declaration label rather than a cached native caption", function()
		with_preferences(function()
			local rows = menu_controls(false, false, false, { relabel = true })
			helpers.assert_eq(rows[2].title, require("core.i18n.engine.i18n").get("button.ok"))
			helpers.assert_eq(rows[3].title, require("core.i18n.engine.i18n").get("menu.hotstrings.tooltip_ai"))
		end)
	end)
end)
