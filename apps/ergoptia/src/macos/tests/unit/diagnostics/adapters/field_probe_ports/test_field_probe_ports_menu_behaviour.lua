--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_menu_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports Menu and Page
--- DESCRIPTION:
--- The menu, registry and tracker readings of the field probe ports, and the
--- scratch page they build.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")

local with_ports = World.with_ports





-- ================================
-- ================================
-- ======= 1/ Menu and page =======
-- ================================
-- ================================

--- Runs menu_rebuild with phase totals before and after the rebuild.
local function rebuild(phases, before, after, outcome)
	local totals, answer = before, nil
	local menu = { timed_rebuild = function()
		totals = after
		return outcome
	end }
	with_ports({ modules = {
		["menu.ui"] = menu,
		["layouts.ui.menu.keyboard_layout"] = { PHASES = phases },
		["metrics.engine.perf.phase_stats"] = { figures = function(name)
			return totals[name] and { total_ms = totals[name] } or nil
		end },
	} }, function(ports) answer = ports.menu_rebuild() end)
	return answer
end

helpers.describe("field probe ports: menu", function()
	helpers.it("names the layout phase this rebuild spent the most in, on a copy", function()
		local outcome = { ms = 80 }
		local answer = rebuild({ "a", "b", "c", "d" }, { a = 100, b = 2, c = 1 },
			{ a = 103, b = 12, c = 11, d = 4 }, outcome)
		helpers.assert_eq(answer, { ms = 80, layout_slowest = { id = "b", ms = 10 } })
		helpers.assert_eq(outcome, { ms = 80 }, "the menu's own table is left alone")
	end)

	helpers.it("takes the new total of a phase flushed between the reads", function()
		local answer = rebuild({ "a", "b" }, { a = 500, b = 1 }, { a = 7, b = 3 }, {})
		helpers.assert_eq(answer.layout_slowest, { id = "a", ms = 7 })
	end)

	helpers.it("names no phase when none was spent and passes a non-table outcome through", function()
		helpers.assert_eq(rebuild({ "a" }, { a = 5 }, { a = 5 }, { ms = 1 }), { ms = 1 })
		helpers.assert_eq(rebuild(nil, {}, {}, { ms = 2 }), { ms = 2 })
		helpers.assert_eq(rebuild({ "a" }, {}, { a = 3 }, "refused"), "refused")
	end)

	helpers.it("counts a phase without figures from zero and names any time spent", function()
		helpers.assert_eq(rebuild({ "a" }, {}, { a = 3 }, {}).layout_slowest, { id = "a", ms = 3 })
		helpers.assert_eq(rebuild({ "a" }, { a = 1 }, { a = 1.5 }, {}).layout_slowest, { id = "a", ms = 0.5 })
	end)

	helpers.it("answers nil before the menu, pill, tracker and registry exist", function()
		local names = { "menu.ui", "menu.ui.builder.badge_measure", "metrics.engine.context_tracker",
			"hotstrings.engine.expander.registry", "hotstrings.engine.expander.utils", "menu.ui.builder.state" }
		for _, double in ipairs({ false, {} }) do
			local modules = {}
			for _, name in ipairs(names) do modules[name] = double end
			with_ports({ modules = modules }, function(ports)
				for _, name in ipairs(names) do package.loaded[name] = double or nil end
				helpers.assert_nil(ports.menu_rebuild())
				helpers.assert_nil(ports.menu_pill())
				helpers.assert_nil(ports.ax_value_watch_counts())
				helpers.assert_nil(ports.hotstring_candidates())
				helpers.assert_nil(ports.window_activity())
				if not double then helpers.assert_nil(ports.keystats_start_ms()) end
			end)
		end
	end)

	helpers.it("passes each loaded owner's reading through", function()
		local asked, consumed = {}, "yes"
		with_ports({ modules = {
			["menu.ui.builder.badge_measure"] = { observation = function() return { offset = 1 } end },
			["metrics.engine.context_tracker"] = { ax_value_watch_counts = function() return { failed = 2 } end },
			["hotstrings.engine.expander.utils"] = { ignored_window_activity = function() return { n = 3 } end },
			["menu.ui.builder.state"] = { keystats_start_ms = function() return 44 end },
			["hotstrings.engine.expander.registry"] = {
				field_run_candidates = function() return { { trigger = "a" } } end,
				is_terminator = function(key) asked[#asked + 1] = key; return true end,
				terminator_is_consumed = function(key) asked[#asked + 1] = key; return consumed end,
			},
		} }, function(ports)
			helpers.assert_eq(ports.menu_pill(), { offset = 1 })
			helpers.assert_eq(ports.ax_value_watch_counts(), { failed = 2 })
			helpers.assert_eq(ports.window_activity(), { n = 3 })
			helpers.assert_eq(ports.keystats_start_ms(), 44)
			helpers.assert_eq(ports.hotstring_candidates(), { candidates = { { trigger = "a" } },
				space_terminates = true, space_consumed = false })
			consumed = true
			helpers.assert_eq(ports.hotstring_candidates().space_consumed, true)
		end)
		helpers.assert_eq(asked, { " ", " ", " ", " " })
	end)
end)

helpers.describe("field probe ports: scratch page", function()
	helpers.it("builds the scratch page with escaped texts, whole seconds and the skip channel", function()
		with_ports({}, function(_, Module)
			local html = Module.scratch_html(7.9, function(key) return key:match("[^.]+$") .. " <&>\"'" end, "chan")
			local escaped = " &lt;&amp;&gt;&quot;&#39;"
			helpers.assert_eq(html, '<!doctype html><html><body style="margin:12px;font:13px -apple-system">'
				.. '<p id="instruction" style="margin:0 0 6px">instruction' .. escaped .. '</p>'
				.. '<textarea id="field" rows="2" cols="40" autofocus></textarea>'
				.. '<p style="margin:6px 0 0;display:flex;justify-content:space-between;align-items:center">'
				.. '<span id="countdown" data-template="countdown' .. escaped .. '"></span>'
				.. '<button id="skip" type="button" tabindex="-1">skip' .. escaped .. '</button></p>'
				.. '<script>(function(){var left=7;'
				.. 'var c=document.getElementById("countdown");'
				.. 'function draw(){c.textContent=c.dataset.template.replace("{1}",String(Math.max(left,0)));}'
				.. 'draw();setInterval(function(){left-=1;draw();},1000);'
				.. 'var f=document.getElementById("field");f.focus();'
				.. 'var b=document.getElementById("skip");b.addEventListener("mousedown",function(e){e.preventDefault();});'
				.. 'b.addEventListener("click",function(){try{window.webkit.messageHandlers.chan'
				.. '.postMessage("skip");}catch(e){}});})();</script></body></html>')
		end)
	end)
end)
