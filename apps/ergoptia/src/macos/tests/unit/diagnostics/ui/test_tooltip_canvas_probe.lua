--- tests/unit/diagnostics/ui/test_tooltip_canvas_probe.lua

--- ==============================================================================
--- MODULE: Tooltip Paint Probe Refusal Controls
--- DESCRIPTION:
--- Runs the native tooltip paint diagnostic against controlled ports. It must
--- publish "ok" only after every panel and every glyph chip was rendered,
--- captured and hidden, without reading or writing any real setting.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.tooltip_canvas_world")

local function refused(reason, faults, field)
	local receipt, world = World.outcome(faults)
	helpers.assert_not_nil(receipt, "no receipt for " .. reason)
	helpers.assert_eq(receipt.status, "error", "reported as success: " .. reason)
	local text = field == "production" and table.concat(receipt.production_errors, "\n")
		or tostring(receipt[field or "error"])
	helpers.assert_true(text:find(reason, 1, true) ~= nil, "expected " .. reason .. ", said " .. text)
	for _, entry in ipairs(world.queue) do helpers.assert_true(entry.stopped == true, "timer left running") end
	return receipt, world
end

local GLYPHS = { { "autocorrection", "✓" }, { "magic key", "✦" }, { "personal", "✎" }, { "other", "•" } }

helpers.describe("tooltip paint probe healthy run", function()
	helpers.it("publishes twelve panels and every glyph on every tint, then deletes its canvases", function()
		local receipt, world = World.outcome()
		helpers.assert_eq(receipt.status, "ok")
		helpers.assert_eq(#receipt.cases, 12)
		helpers.assert_eq(#receipt.glyphs, 52)
		helpers.assert_eq(#world.images, 64)
		helpers.assert_eq(receipt.production_errors, {})
		helpers.assert_eq(receipt.canvas_cleanup, true)
		helpers.assert_eq(receipt.runtime, "native Hammerspoon")
		helpers.assert_eq(receipt.version, "1.2.3")
		helpers.assert_eq(receipt.pid, 12)
		helpers.assert_eq(receipt.isolation, { logger = true, locale = true,
			input_tag_storage = "strict in-memory reservation", storage_reads = 1, storage_writes = 1 })
		helpers.assert_eq(receipt.physical_input, "unmeasured")
		helpers.assert_eq(receipt.watcher_orchestration, "unmeasured")
		helpers.assert_eq(receipt.scope, "production assemble_blocks, Renderer.render and Renderer.render_stacked;"
			.. " native styledtext/canvas/imageFromCanvas")
		helpers.assert_true(world.panel.deleted and world.stacked.deleted)
		helpers.assert_nil(world.renderer.stacked_canvas)
		helpers.assert_nil(world.written["/out/result.json.tmp"])
		helpers.assert_eq(world.read, nil)
		helpers.assert_eq(world.stored, true)
		helpers.assert_eq(world.env.package.loaded["core.i18n.engine.i18n"].get("a.key"), "a.key")
		helpers.assert_eq(next(world.env.ERGOPTI_TOOLTIP_PIXEL_PROBE.timers), nil)
		local root = World.ROOT
		helpers.assert_eq(world.env.package.path, root .. "/macos/?.lua;" .. root .. "/macos/?/init.lua;"
			.. root .. "/_shared/?.lua;" .. root .. "/_shared/?/init.lua;kept")
	end)

	helpers.it("renders every indent with each selected row and records what was measured", function()
		local receipt, world = World.outcome()
		local indents = { 0, 2, -1, -3 }
		local prefixes = { [0] = { "✨ ", "\226\128\137" }, [2] = { "  ✨ ", "\226\128\137" },
			[-1] = { "✨ ", " \226\128\137" }, [-3] = { "✨ ", "✨ " } }
		local measured = 0
		for ordinal = 1, 12 do
			local case, render = receipt.cases[ordinal], world.renders[ordinal]
			local indent = indents[math.floor((ordinal - 1) / 3) + 1]
			local selected = (ordinal - 1) % 3 + 1
			helpers.assert_eq(case.ordinal, ordinal)
			helpers.assert_eq(case.indent, indent)
			helpers.assert_eq(case.selected, selected)
			helpers.assert_eq(case.image, string.format("paint-%02d.png", ordinal))
			helpers.assert_eq(world.images[ordinal], "/out/" .. case.image)
			helpers.assert_eq(render.state.current_index, selected)
			helpers.assert_eq(render.state.indent, indent)
			helpers.assert_eq(render.state.shortcut_mod, "none")
			helpers.assert_eq(render.state.nav_mod_str, "none")
			helpers.assert_eq(render.blocks.count, 3)
			helpers.assert_true(render.blocks.state == render.state)
			helpers.assert_eq(#render.state.raw_predictions, 3)
			for _, prediction in ipairs(render.state.raw_predictions) do
				helpers.assert_eq(prediction, { chunks = { { type = "equal", text = "MMMM" },
					{ type = "insert", text = "MMMM" } }, nw = " MMMM", has_corrections = true })
			end
			helpers.assert_eq(case.showing, true)
			helpers.assert_eq(case.hidden_after, true)
			helpers.assert_eq(case.frame, { x = 10, y = 20, w = 320, h = 100 })
			helpers.assert_eq(case.predictions_frame, { x = 1, y = 2, w = 300, h = 90 })
			helpers.assert_eq(case.image_size, { w = 640, h = 200 })
			helpers.assert_eq(case.formatter_source, "@" .. World.ROOT .. "/macos/core/ui/ui/tooltip/llm.lua")
			helpers.assert_eq(case.font_names,
				{ "native .AppleSystemUIFont", "native .AppleSystemUIFontBold" })
			helpers.assert_eq(case.prefix_advances, { measured + 1, measured + 2 })
			helpers.assert_eq(case.glyph_widths, { measured + 3, measured + 4 })
			for index, text in ipairs(prefixes[indent]) do
				helpers.assert_eq(world.measured[measured + index],
					{ text = text, font = { name = ".AppleSystemUIFont", size = 14 } })
			end
			helpers.assert_eq(world.measured[measured + 3],
				{ text = "MMMM", font = { name = ".AppleSystemUIFont", size = 14 } })
			helpers.assert_eq(world.measured[measured + 4],
				{ text = "MMMM", font = { name = ".AppleSystemUIFontBold", size = 14 } })
			measured = measured + 4
		end
	end)

end)

helpers.describe("tooltip paint probe measurements", function()
	helpers.it("serializes only the measured primitive styles", function()
		local receipt = World.outcome()
		local color = { white = 1, red = 0.25, green = 0.5, blue = 0.75, alpha = 0.9 }
		local font = { name = ".AppleSystemUIFont", size = 14 }
		helpers.assert_eq(receipt.cases[1].styled, { "✨ MMMM",
			{ starts = 1, ends = 4, attributes = { color = color, font = font } },
			{ starts = 5, ends = 9, attributes = { color = color, font = font } } })
	end)

	helpers.it("draws each glyph on the plain panel and on one tint per 30 degrees", function()
		local receipt, world = World.outcome()
		local hues = { { 1, 0, 0 }, { 1, 0.5, 0 }, { 1, 1, 0 }, { 0.5, 1, 0 }, { 0, 1, 0 }, { 0, 1, 0.5 },
			{ 0, 1, 1 }, { 0, 0.5, 1 }, { 0, 0, 1 }, { 0.5, 0, 1 }, { 1, 0, 1 }, { 1, 0, 0.5 } }
		local ordinal = 0
		for _, glyph in ipairs(GLYPHS) do
			for tint = 0, 12 do
				ordinal = ordinal + 1
				local record, row = receipt.glyphs[ordinal], world.rows[ordinal]
				helpers.assert_eq(world.images[12 + ordinal], "/out/" .. record.image)
				helpers.assert_eq(record.ordinal, ordinal)
				helpers.assert_eq(record.name, glyph[1])
				helpers.assert_eq(record.glyph, glyph[2])
				helpers.assert_eq(record.tint, tint == 0 and "plain panel" or ((tint - 1) * 30) .. "° tint")
				helpers.assert_eq(record.image, string.format("glyph-%02d.png", ordinal))
				helpers.assert_eq(record.frame, { x = 10, y = 20, w = 320, h = 100 })
				helpers.assert_eq(record.chip, { x = 3, y = 4, w = 5, h = 6 })
				helpers.assert_eq(record.chip_white, 0.1)
				helpers.assert_eq(record.image_size, { w = 640, h = 200 })
				helpers.assert_eq(row.count, 1)
				helpers.assert_eq(row.options, {})
				helpers.assert_eq(row.row.text, "exemple")
				helpers.assert_eq(row.row.trigger_label, "ex")
				helpers.assert_eq(row.row.glyph, glyph[2])
				local accent = row.row.tint
				if tint == 0 then
					helpers.assert_nil(accent)
				else
					helpers.assert_eq({ accent.red, accent.green, accent.blue }, hues[tint])
				end
			end
		end
	end)
end)

local function on(kind) return function(_, asked) return asked == kind end end
local function path(prefix) return function(_, asked)
	if asked:find(prefix, 1, true) then return { mode = "file" } end end end
local function glyph_of(value) return function(_, file)
	if file == "magickey.toml" then return value end end end
local START_CASES = {
	{ "unexpected native runtime version", { prepare = function(w) w.config.expected_version = "9" end } },
	{ "no native GUI screen", { screen = function() return true end } },
	{ "unexpected configuration read", { before_reservation = function(_, s) s.get("other") end } },
	{ "unexpected configuration write", { key = function() return "other" end } },
	{ "invalid tag reservation", { before_reservation = function(_, s)
		s.set("synthetic_input.next_tag_sequence_v2", -1) end } },
	{ "invalid tag reservation", { before_reservation = function(_, s)
		s.set("synthetic_input.next_tag_sequence_v2", 1.5) end } },
	{ "input-tag isolation was not exercised", { skip_read = function() return true end } },
	{ "input-tag isolation was not exercised", { skip_write = function() return true end } },
	{ "input-tag isolation was not exercised", { after_reservation = function(_, s)
		s.get("synthetic_input.next_tag_sequence_v2") end } },
	{ "input-tag isolation was not exercised", { after_reservation = function(_, s)
		s.set("synthetic_input.next_tag_sequence_v2", 9) end } },
	{ "actual canvas unavailable", { renderer = function(_, r) r.canvas = {} end } },
	{ "production formatter upvalue missing", { formatter_name = function() return "other_blocks" end } },
	{ "production formatter upvalue missing", { formatter = function() return "text" end } },
	{ "formatter did not come from the frozen production source",
		{ formatter_source = function() return "@/foreign/llm.lua" end } },
	{ "native regular/bold fonts are identical", { font = function() return "same" end } },
	{ "catalogue autocorrection.toml [_meta] glyph", { catalogue = function(_, file)
		if file == "autocorrection.toml" then return false end end } },
	{ "catalogue magickey.toml [_meta] glyph", { catalogue = glyph_of({ meta = { glyph = "" } }) } },
	{ "catalogue magickey.toml [_meta] glyph", { catalogue = glyph_of({ meta = { glyph = 7 } }) } },
	{ "catalogue magickey.toml [_meta] glyph", { catalogue = glyph_of({ sections = {} }) } },
	{ "catalogue defaults.toml [glyphs] personal", { catalogue = function(_, file)
		if file == "defaults.toml" then return { meta = {} } end end } },
	{ "catalogue defaults.toml [glyphs] global_default", { catalogue = function(_, file)
		if file == "defaults.toml" then return { sections = { glyphs = { personal = "p" } } } end end } },
}

local PAINT_CASES = {
	{ "production render refused", { render = function() return false end } },
	{ "production render refused", { render = function() return 1 end } },
	{ "native show callback did not run exactly once", { shown = function(_, shown) shown() end } },
	{ "native show callback did not run exactly once", { render = function() return true end } },
	{ "native canvas not showing at capture", { showing = function(_, c)
		if c.kind == "panel" and c.showing then return false end end } },
	{ "canvas native attributed text unavailable", { renderer = function(w) w.panel[3].text = "plain" end } },
	{ "native capture refused", { capture = on("panel") } },
	{ "existing capture refused", { existing = path("/out/paint-01.png") } },
	{ "native PNG export failed", { export = function() return false end } },
	{ "native PNG export failed", { export = function() return 1 end } },
	{ "independent typography expectations differ", { prepare = function(w)
		w.fault_typography = true end, renderer = function(w)
		w.modules["core.ui.ui.tooltip.config"].fonts.main = "Other" end } },
	{ "independent typography expectations differ", { renderer = function(w)
		w.modules["core.ui.ui.tooltip.config"].fonts.bold = "Other" end } },
	{ "independent typography expectations differ", { renderer = function(w)
		w.modules["core.ui.ui.tooltip.config"].sizes.main = 15 end } },
	{ "native hide did not settle", { hide = function() return false end } },
	{ "native hide did not settle", { hide = function() return true end } },
	{ "production render logged an error", { shown = function(w) w.logger.error("t", "bad %s", "paint") end } },
	{ "production stacked render refused", { render_stacked = function() return false end } },
	{ "native stacked show callback did not run exactly once", { shown_stacked = function(_, s) s() end } },
	{ "native stacked canvas not showing at capture", { showing = function(_, c)
		if c.kind == "stacked" and c.showing then return false end end } },
	{ "the preview row drew no glyph chip", { renderer = function(w) w.stacked[3].action = "stroke" end } },
	{ "the preview row drew no glyph chip", { renderer = function(w) w.stacked[4].action = "skip" end } },
	{ "native stacked capture refused", { capture = on("stacked") } },
	{ "existing capture refused", { existing = path("/out/glyph-01.png") } },
	{ "native PNG export failed", { export = function(_, asked)
		if asked:find("glyph", 1, true) then return false end end } },
	{ "native stacked hide did not settle", { hide_stacked = function() return false end } },
	{ "native stacked hide did not settle", { hide_stacked = function() return true end } },
	{ "production stacked render logged an error", { shown_stacked = function(w)
		w.logger.error("t", "bad stacked") end } },
	{ "native timer construction refused", { timer = function() return true end } },
}

helpers.describe("tooltip paint probe refusals", function()
	for label, cases in pairs({ start = START_CASES, paint = PAINT_CASES }) do
		for index, case in ipairs(cases) do
			helpers.it(label .. " " .. index .. " " .. case[1], function() refused(case[1], case[2]) end)
		end
	end

	helpers.it("records what the product logged, formatted", function()
		local receipt = refused("bad paint", { shown = function(w) w.logger.error("t", "bad %s", "paint") end },
			"production")
		helpers.assert_eq(receipt.production_errors, { "bad paint" })
		for _, name in ipairs({ "start", "success", "info", "warn", "debug", "trace", "done" }) do
			local _, world = World.outcome()
			helpers.assert_eq(type(world.logger[name]), "function")
			world.logger[name]("t", "quiet")
		end
	end)

	helpers.it("turns an otherwise complete run into an error when the product logged one", function()
		-- The last hide belongs to the cleanup, after every per-case check.
		local receipt = World.outcome({ hide = function(w)
			if #w.images == 64 then w.logger.error("t", "late") end end })
		helpers.assert_eq(receipt.canvas_cleanup, true)
		helpers.assert_eq(receipt.status, "error")
	end)

end)

helpers.describe("tooltip paint probe cleanup and publication", function()
	for _, case in ipairs({
		{ "production canvas hide refused", { hide = function() return false end } },
		{ "native canvas remains showing", { showing = function(w, c)
			if w.finishing and c.kind == "panel" then return true end end } },
		{ "production stacked canvas hide refused", { hide_stacked = function(w)
			if w.finishing then return false end end } },
		{ "native stacked canvas remains showing", { showing = function(w, c)
			if w.finishing and c.kind == "stacked" then return true end end } },
	}) do
		helpers.it("reports the cleanup failure: " .. case[1], function()
			case[2].existing = function(w, asked)
				if asked:find(case[1]:find("stacked", 1, true) and "glyph-02" or "paint-01", 1, true) then
					w.finishing = true
					return true
				end
			end
			local receipt = refused(case[1], case[2], "cleanup_error")
			helpers.assert_eq(receipt.canvas_cleanup, false)
		end)
	end

	for _, case in ipairs({ { "write", "result staging failed" }, { "rename", "result publication failed" } }) do
		helpers.it("raises " .. case[2] .. " and publishes nothing", function()
			local world
			local ok, detail = pcall(World.start, { [case[1]] = function() return true end,
				screen = function() return true end, prepare = function(w) world = w end })
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find(case[2], 1, true) ~= nil, tostring(detail))
			helpers.assert_nil(world.written["/out/result.json"])
		end)
	end

end)

helpers.describe("tooltip paint probe receipt and timers", function()
	helpers.it("stages the receipt beside its final name", function()
		local staged
		World.outcome({ write = function(_, path) staged = path end })
		helpers.assert_eq(staged, "/out/result.json.tmp")
	end)

	helpers.it("does not publish on a second attempt after staging was refused", function()
		local writes = 0
		local receipt = World.outcome({ write = function() writes = writes + 1; return writes == 1 end })
		helpers.assert_nil(receipt)
		helpers.assert_eq(writes, 1)
	end)

	helpers.it("cleans up without a renderer when the start is refused", function()
		local receipt = refused("no native GUI screen", { screen = function() return true end })
		helpers.assert_eq(receipt.canvas_cleanup, true)
	end)

	helpers.it("accepts the first tag reservation, and reads it back", function()
		local again
		helpers.assert_eq(World.outcome({ value = function() return 0 end }).status, "ok")
		World.outcome({ after_reservation = function(_, storage)
			again = storage.get("synthetic_input.next_tag_sequence_v2") end })
		helpers.assert_eq(again, 7)
	end)

	helpers.it("holds only its pending timer, and stops it from the shutdown callback", function()
		local world = World.start()
		local probe = world.env.ERGOPTI_TOOLTIP_PIXEL_PROBE
		for _ = 1, 3 do
			local entry = table.remove(world.queue, 1)
			entry.callback()
		end
		local held = 0
		for _ in pairs(probe.timers) do held = held + 1 end
		helpers.assert_eq(held, 1)
		world.env.hs.shutdownCallback()
		helpers.assert_eq(next(probe.timers), nil)
		helpers.assert_true(world.queue[1].stopped == true)
		world.env.hs.shutdownCallback()
	end)

	helpers.it("publishes the first outcome only", function()
		local world = World.start({ screen = function() return true end })
		local first = world.written["/out/result.json"]
		world.written["/out/result.json"] = nil
		World.drain(world)
		helpers.assert_eq(first.status, "error")
		helpers.assert_nil(world.written["/out/result.json"])
	end)

	helpers.it("cleans its canvases from the shutdown callback", function()
		local world = World.start()
		world.renderer.render({}, {}, function() end)
		world.env.hs.shutdownCallback()
		helpers.assert_true(world.panel.deleted)
		helpers.assert_nil(world.renderer.canvas)
	end)
end)
