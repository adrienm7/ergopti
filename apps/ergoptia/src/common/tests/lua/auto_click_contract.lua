--- common/tests/lua/auto_click_contract.lua

--- ==============================================================================
--- MODULE: Auto-Click Contract
--- DESCRIPTION:
--- Replays the anti-sleep auto-clicker corpora through the shared matcher,
--- text targets and policy (common/shortcuts/engine/keep_awake/auto_click_*.lua and
--- text_target.lua). The macOS suite runs it
--- on Lua 5.4 and the Linux suite on LuaJIT, so an integer division, a float
--- key or a wrapped product that only one runtime tolerates fails here; the
--- Windows twin replays the same files.
---
--- FEATURES & RATIONALE:
--- 1. The scenes are recipes, not pixel dumps: a background, a deterministic
---    noise and pasted templates, so a vector reads as what it tests.
--- 2. Each vector pins the position, the size and the scale of the match, or
---    its absence and refusal reason.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Matcher = require("shortcuts.engine.keep_awake.auto_click_matcher")
local Policy = require("shortcuts.engine.keep_awake.auto_click_policy")
local Menu = require("shortcuts.engine.keep_awake.menu")
local TextTarget = require("shortcuts.engine.keep_awake.text_target")
local Presets = require("shortcuts.engine.keep_awake.presets")
local Session = require("shortcuts.engine.keep_awake.auto_click_session")
local OcrCapture = require("shortcuts.engine.ocr_capture")

-- What a panel can show of one tray row, in characters.
local LONGEST_ROW = 120
local REASON_PREFIX = "keepawake.reason."

local PARK_MILLER_MULTIPLIER = 16807
local PARK_MILLER_MODULUS = 2147483647

--- Reads a JSON file under common/.
--- @param shared function The driver's helper resolving a path under common/.
--- @param relative string Path under common/.
--- @return table decoded
local function read_json(shared, relative)
	local handle = assert(io.open(shared(relative), "rb"))
	local text = handle:read("*a")
	handle:close()
	return assert(Json.decode_lossless(text))
end

--- Reads a corpus file under common/tests/corpus/keep_awake/.
--- @param shared function The driver's helper resolving a path under common/.
--- @param name string File name.
--- @return table corpus
local function load(shared, name)
	local handle = assert(io.open(shared("tests/corpus/keep_awake/" .. name), "rb"))
	local text = handle:read("*a")
	handle:close()
	return assert(Json.decode_lossless(text))
end

local function clamp(v)
	if v < 0 then return 0 end
	if v > 255 then return 255 end
	return v
end

--- A template image from its character rows.
--- @param corpus table
--- @param name string
--- @return table image
function M.template(corpus, name)
	local rows = {}
	for y, text in ipairs(corpus.templates[name]) do
		rows[y] = {}
		for x = 1, #text do rows[y][x] = assert(corpus.palette[text:sub(x, x)], "no palette entry") end
	end
	return Matcher.from_rows(rows)
end

--- Adds the corpus noise to an image in place.
local function add_noise(image, noise)
	if not noise or noise.amplitude == 0 then return end
	local state, span = noise.seed, 2 * noise.amplitude + 1
	for i = 1, image.width * image.height do
		state = (state * PARK_MILLER_MULTIPLIER) % PARK_MILLER_MODULUS
		image.pixels[i] = clamp(image.pixels[i] + state % span - noise.amplitude)
	end
end

--- Builds a scene image from its recipe.
--- @param corpus table
--- @param scene table
--- @return table image
function M.scene(corpus, scene)
	local pixels = {}
	for i = 1, scene.width * scene.height do pixels[i] = scene.background end
	local image = { width = scene.width, height = scene.height, pixels = pixels }
	add_noise(image, scene.noise)
	for _, paste in ipairs(scene.pastes) do
		local t = Matcher.scale(M.template(corpus, paste.template), paste.scale, corpus.options.display_scales)
		for y = 0, t.height - 1 do
			for x = 0, t.width - 1 do
				image.pixels[(paste.y + y) * scene.width + paste.x + x + 1] =
					clamp(t.pixels[y * t.width + x + 1] + paste.delta)
			end
		end
	end
	add_noise(image, scene.overlay_noise)
	return image
end

--- The matcher options of a vector: the corpus options, those the vector
--- replaces (its own options), then its threshold if any.
local function options_for(corpus, vector)
	local options = {}
	for key, value in pairs(corpus.options) do options[key] = value end
	for key, value in pairs(vector.options or {}) do options[key] = value end
	if vector.threshold then options.threshold = vector.threshold end
	return options
end

--- Registers the contract on one driver's suite.
--- @param helpers table The driver's test helpers.
--- @param options table { driver = string, shared = function(relative) -> path }
function M.register(helpers, options)
	assert(type(options) == "table" and type(options.driver) == "string" and type(options.shared) == "function",
		"the auto-click contract needs a driver name and a common path resolver")
	local match_corpus = load(options.shared, "auto_click_match_vectors.json")
	local policy_corpus = load(options.shared, "auto_click_policy_vectors.json")
	local text_corpus = load(options.shared, "text_target_vectors.json")
	local presets_corpus = load(options.shared, "keep_awake_presets_vectors.json")
	local session_corpus = load(options.shared, "auto_click_session_vectors.json")
	local ocr_corpus = load(options.shared, "ocr_capture_vectors.json")
	local starters = read_json(options.shared, "shortcuts/data/keep_awake_presets.json")
	local defaults = read_json(options.shared, "shortcuts/data/auto_click_defaults.json")
	TextTarget.set_fold(read_json(options.shared, "core/text/data/text_fold.json").fold)

	helpers.describe("auto-click matcher vectors: " .. options.driver, function()
		for _, vector in ipairs(match_corpus.vectors) do
			helpers.it(vector.id, function()
				local image = M.scene(match_corpus, vector.scene)
				local template = Matcher.scale(M.template(match_corpus, vector.template), vector.template_scale or 1)
				local match, reason = Matcher.find(image, template, options_for(match_corpus, vector))
				local expect = vector.expect
				if expect == nil or Json.is_null(expect) then
					helpers.assert_nil(match, vector.id .. " must not match")
				else
					helpers.assert_not_nil(match, vector.id .. " must match")
					for _, key in ipairs({ "x", "y", "width", "height", "scale" }) do
						helpers.assert_eq(match[key], expect[key], vector.id .. " " .. key)
					end
				end
				if vector.reason then helpers.assert_eq(reason, vector.reason, vector.id .. " reason") end
				if vector.score_near then
					local best = Matcher.find(image, template, options_for(match_corpus, { threshold = 0.01 }))
					helpers.assert_true(math.abs(best.score - vector.score_near) < 1e-6,
						vector.id .. " score " .. tostring(best.score))
				end
			end)
		end

		for _, vector in ipairs(match_corpus.fractional_vectors) do
			helpers.it(vector.id, function()
				local image = M.scene(match_corpus, vector.scene)
				local template = M.template(match_corpus, vector.template)
				local match, reason = Matcher.find(image, template, options_for(match_corpus, vector))
				helpers.assert_eq(reason, vector.reason, vector.id .. " reason")
				if Json.is_null(vector.expect) then
					helpers.assert_nil(match, vector.id .. " must not match")
					return
				end
				helpers.assert_not_nil(match, vector.id .. " must match")
				for _, key in ipairs({ "x", "y", "width", "height", "scale" }) do
					helpers.assert_eq(match[key], vector.expect[key], vector.id .. " " .. key)
				end
			end)
		end

		for _, vector in ipairs(match_corpus.ratio_vectors) do
			helpers.it("ratio " .. vector.id, function()
				local p, q = Matcher.ratio(vector.capture_scale, vector.display_scale, match_corpus.options.display_scales)
				if Json.is_null(vector.expect) then
					helpers.assert_nil(p, vector.id .. " is refused")
					helpers.assert_eq(q, "scale_unknown", vector.id .. " reason")
				else
					helpers.assert_eq(p, vector.expect[1], vector.id .. " p")
					helpers.assert_eq(q, vector.expect[2], vector.id .. " q")
				end
			end)
		end

		helpers.it("the corpus registry is the shipped one", function()
			helpers.assert_eq(table.concat(match_corpus.options.display_scales, ","),
				table.concat(defaults.display_scales, ","), "display_scales")
		end)

		helpers.it("a template of known capture scale is searched at its one ratio, an unknown one at every factor", function()
			local vector = match_corpus.vectors[1]
			local image = M.scene(match_corpus, vector.scene)
			local template = M.template(match_corpus, vector.template)
			local calls, original = 0, Matcher.find_at_scale
			Matcher.find_at_scale = function(...) calls = calls + 1; return original(...) end
			local function search(extra)
				local opts = options_for(match_corpus, { threshold = 0.92 })
				opts.scales = { 1, 0.5, 2, 1.25, 1.5 }
				for key, value in pairs(extra) do opts[key] = value end
				calls = 0
				local ok, match = pcall(Matcher.find, image, template, opts)
				Matcher.find_at_scale = original
				assert(ok, match)
				Matcher.find_at_scale = function(...) calls = calls + 1; return original(...) end
				return match
			end
			local known = search({ capture_scale = 1.5, display_scale = 1.5 })
			helpers.assert_eq(calls, 1, "one pass for a known capture scale")
			helpers.assert_eq(known.scale, 1, "at ratio 1, the template as it is")
			local unknown = search({ display_scale = 1.5 })
			helpers.assert_true(calls > 1, "every factor for an unknown capture scale")
			helpers.assert_eq(unknown.x, known.x, "both find the button")
			local unregistered = search({ capture_scale = 1.5, display_scale = 1.33 })
			helpers.assert_true(calls > 1, "a scale outside the registry is searched at every factor")
			helpers.assert_eq(unregistered.x, known.x, "and still found")
			Matcher.find_at_scale = original
		end)

		helpers.it("every fallback factor is a known ratio", function()
			local image = Matcher.from_rows({ { 1, 2, 3, 4 }, { 5, 6, 7, 8 }, { 9, 10, 11, 12 }, { 13, 14, 15, 16 } })
			for _, factor in ipairs(defaults.scales) do
				helpers.assert_eq(pcall(Matcher.scale, image, factor, defaults.display_scales), true, "factor " .. factor)
			end
		end)

		for _, vector in ipairs(match_corpus.resize_vectors) do
			helpers.it("resize " .. vector.id, function()
				local out = Matcher.scale(Matcher.from_rows(vector.rows), vector.factor, match_corpus.options.display_scales)
				helpers.assert_eq(out.height, #vector.expect, vector.id .. " height")
				helpers.assert_eq(out.width, #vector.expect[1], vector.id .. " width")
				for y, row in ipairs(vector.expect) do
					for x, value in ipairs(row) do
						helpers.assert_eq(out.pixels[(y - 1) * out.width + x], value, vector.id .. " pixel " .. x .. "," .. y)
					end
				end
			end)
		end

		helpers.it("refuses a factor that is no power of two nor a ratio of two known display scales", function()
			local image = Matcher.from_rows({ { 1, 2, 3, 4 }, { 5, 6, 7, 8 }, { 9, 10, 11, 12 }, { 13, 14, 15, 16 } })
			local known = match_corpus.options.display_scales
			for _, factor in ipairs({ 1.1, 1.3, 0.55, 5, 0.9, 1.9 }) do
				helpers.assert_eq(pcall(Matcher.scale, image, factor, known), false, "factor " .. factor)
			end
			-- Without the registry only the powers of two, 1.25 and 1.5 are known.
			for _, factor in ipairs({ 1.2, 1.75, 3, 0.75 }) do
				helpers.assert_eq(pcall(Matcher.scale, image, factor), false, "factor " .. factor .. " without registry")
				helpers.assert_eq(pcall(Matcher.scale, image, factor, known), true, "factor " .. factor .. " with registry")
			end
		end)

		helpers.it("resizes by powers of two exactly as halve and double", function()
			local image = Matcher.from_rows({ { 10, 20, 30, 41 }, { 50, 60, 70, 81 }, { 255, 0, 1, 2 }, { 3, 254, 5, 6 } })
			helpers.assert_eq(table.concat(Matcher.resize(image, 1, 2).pixels, ","),
				table.concat(Matcher.halve(image).pixels, ","), "halve")
			helpers.assert_eq(table.concat(Matcher.resize(image, 2, 1).pixels, ","),
				table.concat(Matcher.double(image).pixels, ","), "double")
		end)

		helpers.it("refuses a flat template at import", function()
			local ok, reason = Matcher.check_template(M.template(match_corpus, "flat"))
			helpers.assert_eq(ok, false, "flat template")
			helpers.assert_eq(reason, "template_uniform", "flat template reason")
			helpers.assert_eq(Matcher.check_template(M.template(match_corpus, "button")), true, "button template")
		end)

		helpers.it("rounds gray as every driver does", function()
			helpers.assert_eq(Matcher.gray(255, 0, 255), 105, "BT.601 gray of magenta")
		end)

		helpers.it("clicks the centre of a match in screen points", function()
			local x, y = Matcher.click_point({ x = 100, y = 50 }, 2, { x = 50, y = 30, width = 48, height = 24 })
			helpers.assert_eq(x, 137, "x")
			helpers.assert_eq(y, 71, "y")
		end)
	end)

	require("tests.lua.shortcuts.auto_click_refusal_contract").register(helpers, options.driver,
		load(options.shared, "auto_click_refusal_vectors.json"))

	helpers.describe("text target vectors: " .. options.driver, function()
		for _, vector in ipairs(text_corpus.normalize) do
			helpers.it("normalize " .. vector.id, function()
				helpers.assert_eq(TextTarget.normalize(vector.text), vector.expect, vector.id)
			end)
		end
		for _, vector in ipairs(text_corpus.find) do
			helpers.it("find " .. vector.id, function()
				local hit = TextTarget.find(vector.words, vector.target)
				if Json.is_null(vector.expect) then
					helpers.assert_nil(hit, vector.id .. " must not match")
				else
					helpers.assert_not_nil(hit, vector.id .. " must match")
					for _, key in ipairs({ "x", "y", "width", "height", "distance", "variant" }) do
						helpers.assert_eq(hit[key], vector.expect[key], vector.id .. " " .. key)
					end
				end
			end)
		end
	end)


	helpers.describe("anti-sleep presets vectors: " .. options.driver, function()
		for _, vector in ipairs(presets_corpus.edits) do
			helpers.it("presets " .. vector.id, function()
				local doc = assert(Presets.load(starters, nil))
				for index, step in ipairs(vector.steps) do
					local ok, reason = Presets[step.op](doc, (table.unpack or unpack)(step.args))
					helpers.assert_eq(ok, step.ok, vector.id .. " step " .. index)
					if step.reason then helpers.assert_eq(reason, step.reason, vector.id .. " reason " .. index) end
				end
				helpers.assert_eq(doc.active, vector.expect_active, vector.id .. " active")
				local ids = {}
				for _, preset in ipairs(doc.presets) do ids[#ids + 1] = preset.id end
				helpers.assert_eq(table.concat(ids, ","), table.concat(vector.expect_ids, ","), vector.id .. " ids")
				if vector.expect_switch then
					helpers.assert_eq(Presets.get(doc, vector.expect_switch.id).auto_click, vector.expect_switch.auto_click,
						vector.id .. " switch")
				end
				if vector.expect_name then
					helpers.assert_eq(Presets.get(doc, vector.expect_name.id).name, vector.expect_name.name, vector.id .. " name")
				end
				local reloaded = Presets.load(starters, doc)
				helpers.assert_not_nil(reloaded, vector.id .. " the edited document reloads")
			end)
		end
		for _, vector in ipairs(presets_corpus.loads) do
			helpers.it("presets load " .. vector.id, function()
				local doc = assert(Presets.load(starters, vector.saved))
				helpers.assert_eq(doc.active, vector.expect_active, vector.id .. " active")
				local ids = {}
				for _, preset in ipairs(doc.presets) do ids[#ids + 1] = preset.id end
				helpers.assert_eq(table.concat(ids, ","), table.concat(vector.expect_ids, ","), vector.id .. " ids")
				for _, expected in ipairs(vector.expect_names) do
					local preset = Presets.get(doc, expected.id)
					helpers.assert_eq(preset.name, expected.name, vector.id .. " " .. expected.id .. " name")
					helpers.assert_eq(preset.name_key, expected.name_key, vector.id .. " " .. expected.id .. " name_key")
				end
				helpers.assert_not_nil(Presets.load(starters, doc), vector.id .. " the loaded document reloads")
			end)
		end
		for _, vector in ipairs(presets_corpus.plans) do
			helpers.it("plan " .. vector.id, function()
				local doc = assert(Presets.load(starters, nil))
				local plan = Presets.plan(Presets.get(doc, vector.preset), vector.os, vector.images_dir, vector.separator,
					defaults)
				helpers.assert_eq(plan.keep_awake, vector.expect.keep_awake, "keep_awake")
				helpers.assert_eq(plan.auto_click, vector.expect.auto_click, "auto_click")
				helpers.assert_eq(table.concat(plan.allowed_apps, "|"), table.concat(vector.expect.allowed_apps, "|"), "apps")
				helpers.assert_eq(#plan.templates, vector.expect.templates, "templates")
				helpers.assert_eq(#plan.text_targets, vector.expect.text_targets, "text targets")
			end)
		end
		for _, vector in ipairs(presets_corpus.plan_images) do
			helpers.it("plan images " .. vector.id, function()
				local doc = assert(Presets.load(starters, nil))
				local preset = Presets.get(doc, vector.preset)
				preset.images = vector.images
				local plan = Presets.plan(preset, vector.os, vector.images_dir, vector.separator, defaults)
				helpers.assert_eq(#plan.templates, #vector.expect, vector.id .. " templates")
				for index, expected in ipairs(vector.expect) do
					helpers.assert_eq(plan.templates[index].id, expected.id, vector.id .. " id " .. index)
					helpers.assert_eq(plan.templates[index].capture_scale, expected.capture_scale,
						vector.id .. " capture scale " .. expected.id)
				end
			end)
		end
		helpers.it("presets refuse a broken saved document", function()
			local doc, reason = Presets.load(starters, { version = starters.version, presets = {} })
			helpers.assert_nil(doc, "no document")
			helpers.assert_eq(reason, "presets_document_invalid", "reason")
		end)
	end)

	helpers.describe("auto-click session vectors: " .. options.driver, function()
		for _, vector in ipairs(session_corpus.vectors) do
			helpers.it("session " .. vector.id, function()
				local tick_index, clicks, scans, pending = 0, {}, 0, nil
				local function current() return vector.ticks[tick_index] end
				local foreground_now
				local ports = {
					foreground = function() return foreground_now end,
					state = function()
						local state = current().state
						if state == nil or Json.is_null(state) then return {} end
						return state
					end,
					scan = function(_, _, callback) scans = scans + 1; pending = callback end,
					click = function(x, y) clicks[#clicks + 1] = x .. "," .. y; return true end,
					now_ms = function() return current().now_ms end,
					log = function() end,
				}
				local plan = { allowed_apps = session_corpus.plan.allowed_apps, auto_click = session_corpus.plan.auto_click,
					templates = { { id = "t" } }, text_targets = { { id = "copilot" } } }
				local session = Session.new(ports, plan, { cooldown_ms = session_corpus.cooldown_ms, options = {}, ocr = {} })
				for index, tick in ipairs(vector.ticks) do
					tick_index = index
					foreground_now = tick.foreground
					local before = pending
					pending = nil
					session.tick()
					local callback = pending or before
					if tick.after_scan_foreground then foreground_now = tick.after_scan_foreground end
					if callback and not Json.is_null(tick.answer) then
						pending = nil
						if tick.answer.reason then callback(nil, tick.answer.reason) else callback(tick.answer) end
					else
						pending = callback
					end
				end
				local expected = {}
				for _, point in ipairs(vector.expect_clicks) do expected[#expected + 1] = point[1] .. "," .. point[2] end
				helpers.assert_eq(table.concat(clicks, ";"), table.concat(expected, ";"), vector.id .. " clicks")
				helpers.assert_eq(scans, vector.expect_scans, vector.id .. " scans")
				helpers.assert_eq(session.count(), #expected, vector.id .. " count")
			end)
		end
	end)

	helpers.describe("auto-click policy vectors: " .. options.driver, function()
		for _, vector in ipairs(policy_corpus.vectors) do
			helpers.it(vector.id, function()
				local state = {}
				for key, value in pairs(policy_corpus.base) do state[key] = value end
				for key, value in pairs(vector.state) do state[key] = value end
				for key, value in pairs(state) do
					if Json.is_null(value) then state[key] = nil end
				end
				local click, reason = Policy.may_click(state)
				helpers.assert_eq(click, vector.click, vector.id .. " click")
				helpers.assert_eq(reason, vector.reason, vector.id .. " reason")
				helpers.assert_true(Policy.REASONS[reason] == reason, vector.id .. " reason is in the vocabulary")
			end)
		end
	end)
	helpers.describe("OCR capture vectors: " .. options.driver, function()
		local function value(v) if v == nil or Json.is_null(v) then return nil end return v end
		for _, vector in ipairs(ocr_corpus.vectors) do
			helpers.it(vector.id, function()
				local clipboard, notice, lines, removed, outcome, reason = nil, nil, nil, false, nil, nil
				OcrCapture.run({
					select = function(callback) callback(value(vector.select.path), value(vector.select.reason)) end,
					recognize = function(_, callback)
						callback(value(vector.recognize.words), value(vector.recognize.reason))
					end,
					set_clipboard = function(text) clipboard = text; return vector.clipboard_ok ~= false end,
					notify = function(key, _, count) notice, lines = key, count end,
					remove = function() removed = true end,
					log = function() end,
				}, function(o, r) outcome, reason = o, r end)
				local expect = vector.expect
				helpers.assert_eq(outcome, expect.outcome, vector.id .. " outcome")
				helpers.assert_eq(reason, value(expect.reason), vector.id .. " reason")
				helpers.assert_eq(clipboard, value(expect.clipboard), vector.id .. " clipboard")
				helpers.assert_eq(notice, value(expect.notice), vector.id .. " notice")
				helpers.assert_eq(lines, value(expect.lines), vector.id .. " lines")
				helpers.assert_eq(removed, expect.removed, vector.id .. " removed")
			end)
		end
	end)
	helpers.describe("keep-awake reason rows: " .. options.driver, function()
		-- A reason shows only on a machine that lacks the tool or the grant, so a
		-- walk of the real tray misses it on a complete host. Windows draws the
		-- same texts behind the same dot.
		for _, locale in ipairs(read_json(options.shared, "core/i18n/data/locale_order.json").order) do
			helpers.it("every reason fits a tray row in " .. locale, function()
				local strings = require("core.i18n.engine.product_names").fill_catalogue(
					read_json(options.shared, "core/i18n/data/locales/" .. locale .. ".json"))
				local seen, long = 0, {}
				for key in pairs(strings) do
					if key:sub(1, #REASON_PREFIX) == REASON_PREFIX then
						seen = seen + 1
						local rows = Menu.status_rows({ text = function(name) return strings[name] end, clicks = 0,
							problems = { key:sub(#REASON_PREFIX + 1) } })
						local label = rows[#rows].label
						local _, count = label:gsub("[%z\1-\127\194-\244][\128-\191]*", "")
						if count > LONGEST_ROW then long[#long + 1] = count .. " " .. label end
					end
				end
				helpers.assert_true(seen >= 6, "the reasons of the catalogue were read: " .. seen)
				helpers.assert_eq(table.concat(long, "\n"), "", "a reason wider than a panel can show")
			end)
		end
	end)

	require("tests.lua.shortcuts.keep_awake_library_host_contract").register(helpers, options.shared)
end

return M
