--- tests/unit/menu/structure/test_metrics_widget_menu_parity.lua

--- ==============================================================================
--- MODULE: Native Metrics Widget Menu Parity (Linux)
--- DESCRIPTION:
--- Renders the actual tray against the same Metrics state vectors as macOS and
--- Windows, replacing only the native widget boundary with recording state.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local handle = assert(io.open(helpers.driver_root() .. "/../common/tests/corpus/metrics/widget_menu_vectors.json", "rb"))
local fixture = assert(Json.decode(handle:read("*a")))
handle:close()
handle = assert(io.open(helpers.driver_root() .. "/../common/menu/_generated/menu_manifest.json", "rb"))
local declared = assert(Json.decode(handle:read("*a"))).metrics_menu
handle:close()

require("tests.lua.metrics.widget_menu_contract").register(helpers, {
	fixture = fixture,
	declared = declared,
	translate = function(key) return require("core.i18n.engine.i18n").get(key) end,
	build = function(values)
		local previous = package.loaded["metrics.ui.wpm.widget"]
		package.loaded["metrics.ui.wpm.widget"] = {
			is_running = function() return values.wpm_widget_visible end,
			uses_source_colors = function() return values.metrics_widget_colors end,
			uses_graph = function() return values.metrics_widget_graph end,
		}
		local ok, result = xpcall(function()
			local rows = helpers.load_module("menu.ui.builder.builder").build({
				keystats = {
					is_enabled = function() return values.keystats_enabled end,
					get_privacy_state = function() return {} end,
				},
			})
			local label = require("core.i18n.engine.i18n").get("menu.metrics.title")
			for _, row in ipairs(rows) do
				if row.title == label then return row.menu end
			end
			error("Metrics must reach the actual tray")
		end, debug.traceback)
		package.loaded["metrics.ui.wpm.widget"] = previous
		if not ok then error(result, 0) end
		return result
	end,
})

helpers.describe("Metrics widget commands", function()
	helpers.it("metrics master toggle reports refused real persistence", function()
		local loaded = {}; for name, value in pairs(package.loaded) do loaded[name] = value end
		local rename, execute, notices, attempts = os.rename, os.execute, 0, 0
		local ok, err = xpcall(function()
			require("tests.lua.settings.unused_keys_contract").sandbox.with_config("[metrics]\nenabled = false\n", function(path)
				package.loaded["settings.engine.paths"] = { config = function() return path end }
				package.loaded["metrics.engine.preferences"], package.loaded["metrics.engine.keystats"] = nil, nil
				local stats = require("metrics.engine.keystats")
				local changes = 0
				local rows = helpers.load_module("menu.ui.builder.builder").build({ keystats = stats,
					on_menu_changed = function() changes = changes + 1 end })
				local metrics
				for _, row in ipairs(rows) do if row.title == require("core.i18n.engine.i18n").get("menu.metrics.title") then metrics = row.menu end end
				local target = assert(metrics and metrics[1], "real metrics toggle exists")
				os.rename = function(from, to) if to == path then attempts = attempts + 1; return false, "inert refusal" end; return rename(from, to) end
				os.execute = function(command)
					if command:find("dialog_host.lua", 1, true) then notices = notices + 1; return 0 end
					return execute(command)
				end
				helpers.assert_eq(target.fn(), false)
				helpers.assert_eq(changes, 0)
				helpers.assert_eq(notices, 1)
				helpers.assert_eq(attempts, 1)
				local file = assert(io.open(path, "rb")); local bytes = file:read("*a"); assert(file:close())
				helpers.assert_eq(bytes, "[metrics]\nenabled = false\n")
				helpers.assert_eq(stats.is_enabled(), false)
				os.rename = rename
				local setter = stats.set_enabled
				stats.set_enabled = function(value) assert(setter(value) == true); error("inert post-save exception") end
				local called = pcall(target.fn)
				stats.set_enabled = setter
				helpers.assert_eq(called, false)
				helpers.assert_eq(notices, 1, "post-save errors cannot claim the setting was reverted")
				helpers.assert_eq(stats.is_enabled(), true)
			end)
		end, debug.traceback)
		os.rename, os.execute = rename, execute
		for name in pairs(package.loaded) do if loaded[name] == nil then package.loaded[name] = nil end end
		for name, value in pairs(loaded) do package.loaded[name] = value end
		helpers.assert_true(ok, tostring(err))
	end)
	for _, spec in ipairs(fixture.rows) do
		for _, accepted in ipairs({ false, true }) do
			helpers.it("metrics-widget-command " .. spec.id .. " " .. tostring(accepted), function()
				local calls = { start = 0, stop = 0, colors = 0, graph = 0, rebuild = 0 }
				local previous = package.loaded["metrics.ui.wpm.widget"]
				local widget = {
					is_running = function() return true end,
					uses_source_colors = function() return false end,
					uses_graph = function() return false end,
					start = function() calls.start = calls.start + 1; return accepted end,
					stop = function() calls.stop = calls.stop + 1; return accepted end,
					set_use_source_colors = function(value)
						helpers.assert_eq(value, true)
						calls.colors = calls.colors + 1
						return accepted
					end,
					set_graph = function(value)
						helpers.assert_eq(value, true)
						calls.graph = calls.graph + 1
						return accepted
					end,
				}
				package.loaded["metrics.ui.wpm.widget"] = widget
				local ok, err = xpcall(function()
					local rows = helpers.load_module("menu.ui.builder.builder").build({
						keystats = { is_enabled = function() return true end,
							get_privacy_state = function() return {} end },
						on_menu_changed = function() calls.rebuild = calls.rebuild + 1 end,
					})
					local metrics
					for _, row in ipairs(rows) do
						if row.title == require("core.i18n.engine.i18n").get("menu.metrics.title") then metrics = row.menu end
					end
					local start
					for index, row in ipairs(metrics) do
						if row.title == require("core.i18n.engine.i18n").get(fixture.rows[1].i18n) then start = index end
					end
					local offset = spec.id == "wpm_widget" and 0 or spec.id == "widget_colors" and 1 or 2
					helpers.assert_eq(metrics[start + offset].fn(), accepted)
					helpers.assert_eq(calls.start, 0, "a refused stop must never fall through to start")
					helpers.assert_eq(calls.stop, spec.id == "wpm_widget" and 1 or 0)
					helpers.assert_eq(calls.colors, spec.id == "widget_colors" and 1 or 0)
					helpers.assert_eq(calls.graph, spec.id == "include_realtime" and 1 or 0)
					helpers.assert_eq(calls.rebuild, accepted and 1 or 0, "only an acknowledged native commit rebuilds the menu")
				end, debug.traceback)
				package.loaded["metrics.ui.wpm.widget"] = previous
				if not ok then error(err, 0) end
			end)
		end
	end
end)

-- Fixed status expectations are independent of the shared label implementation.
helpers.describe("declared inert Metrics migration statuses", function()
	local function read(relative)
		local file = assert(io.open(helpers.driver_root() .. "/../common/" .. relative, "rb"))
		local text = file:read("*a")
		file:close()
		return assert(Json.decode(text))
	end
	local corpus = read("tests/corpus/metrics/migration_status_menu.json")
	local function actual_status(state, receipt)
		local calls = { progress = 0, cancel = 0 }
		local logger = { is_enabled = function() return true end,
			get_privacy_state = function() return {} end }
		if state ~= "unavailable" then
			logger.get_migration_progress = function()
				calls.progress = calls.progress + 1
				return { running = state == "running", scanned = corpus.running.scanned, total = corpus.running.total }
			end
		end
		logger.cancel_migration = function() calls.cancel = calls.cancel + 1; return receipt end
		local rows = helpers.load_module("menu.ui.builder.builder").build({ keystats = logger })
		local i18n = require("core.i18n.engine.i18n")
		for _, row in ipairs(rows) do
			if row.title == i18n.get("menu.metrics.title") then return row.menu[#row.menu], calls end
		end
		error("Actual Metrics submenu must contain its status")
	end

	for _, status in ipairs(corpus.statuses) do
		helpers.it("keeps actual " .. status.state .. " status inert (metrics-migration-label)", function()
			local row, calls = actual_status(status.state)
			helpers.assert_eq(row.title, require("core.i18n.engine.i18n").get(status.row.i18n))
			helpers.assert_eq(row.disabled, true)
			helpers.assert_nil(row.fn, "an inert status has no dummy callback")
			helpers.assert_nil(row.menu, "an inert status has no child picker")
			helpers.assert_nil(row.checked)
			helpers.assert_eq(calls.progress, status.state == "idle" and 1 or 0)
			helpers.assert_eq(calls.cancel, 0)
		end)

		helpers.it("reads actual " .. status.state .. " shared caption mutations (metrics-migration-label)", function()
			local definition = require("menu.engine.manifest_menu").get_array(status.section)[1]
			local previous = definition.i18n
			definition.i18n = "menu.metrics.unavailable"
			local ok, err = pcall(function()
				local row = actual_status(status.state)
				helpers.assert_eq(row.title, require("core.i18n.engine.i18n").get("menu.metrics.unavailable"))
				helpers.assert_eq(row.disabled, true)
				helpers.assert_nil(row.fn)
			end)
			definition.i18n = previous
			if not ok then error(err, 0) end
		end)
	end

	for _, status in ipairs(corpus.statuses) do
		helpers.it("honors actual " .. status.state .. " platform hiding (metrics-migration-label)", function()
			local definition = require("menu.engine.manifest_menu").get_array(status.section)[1]
			local previous = definition.platforms
			definition.platforms = { "ahk" }
			local ok, err = pcall(function()
				local row, calls = actual_status(status.state)
				helpers.assert_true(row.title ~= require("core.i18n.engine.i18n").get(status.row.i18n), "the hidden status cannot reach the actual tray")
				helpers.assert_eq(calls.progress, status.state == "idle" and 1 or 0, "native state selection is unchanged")
				helpers.assert_eq(calls.cancel, 0)
			end)
			definition.platforms = previous
			if not ok then error(err, 0) end
		end)
	end

	for _, receipt in ipairs({ { name = "false", value = false }, { name = "nil" }, { name = "truthy", value = "accepted" } }) do
		helpers.it("preserves running progress and native " .. receipt.name .. " cancellation policy (metrics-migration-label)", function()
			local row, calls = actual_status("running", receipt.value)
			helpers.assert_eq(row.title, string.format(require("core.i18n.engine.i18n").get("menu.metrics.migration_progress"),
				corpus.running.scanned, corpus.running.total))
			helpers.assert_true(row.disabled ~= true)
			helpers.assert_type(row.fn, "function")
			helpers.assert_eq(calls.progress, 1)
			helpers.assert_nil(row.fn(), "the original native cancellation closure supplies no receipt")
			helpers.assert_eq(calls.cancel, 1)
		end)
	end

	helpers.it("replays inert labels and platform hiding in all 21 locales (metrics-migration-label)", function()
		local locales = read("core/i18n/data/locale_order.json").order
		helpers.assert_eq(#locales, 21)
		for _, code in ipairs(locales) do
			local strings = read("core/i18n/data/locales/" .. code .. ".json")
			for _, platform in ipairs({ "ahk", "hs", "linux" }) do
				local renderer = assert(require("menu.engine.renderer").new({ platform = platform,
					manifest_path = function() return helpers.driver_root() .. "/../common/menu/_generated/menu_manifest.json" end,
					json_decode = Json.decode,
					i18n = { get = function(key) return assert(strings[key]) end, section = function(key) return assert(strings[key]) end },
					logger = { error = function() end, warn = function() end, debug = function() end },
				}))
				for _, status in ipairs(corpus.statuses) do
					local deliveries = 0
					local rows = renderer.template_rows(status.section, {
						[status.row.id] = function() deliveries = deliveries + 1 end,
					}, {}, { [status.row.id] = { { label = "unowned child" } } })
					helpers.assert_eq(#rows, platform == "linux" and 1 or 0, code .. ": " .. platform)
					if platform == "linux" then
						helpers.assert_eq(rows[1], { label = strings[status.row.i18n], disabled = true }, "no command or child injection")
						if status.locales[code] then helpers.assert_eq(rows[1].label, status.locales[code]) end
					end
					helpers.assert_eq(deliveries, 0)
				end
			end
		end
	end)

	for _, change in ipairs({ { name = "missing identity", field = "id" },
		{ name = "empty caption", field = "i18n", value = "" },
		{ name = "command metadata", field = "command", value = "unowned_command" },
		{ name = "caption getter", field = "caption_getter", value = "unowned_getter" },
		{ name = "checked predicate", field = "checked_when", value = {} },
		{ name = "private disabled flag", field = "disabled", value = false },
		{ name = "foreign field", field = "foreign_field", value = "future" },
		{ name = "uppercase caption field", field = "I18N", value = "wrong_case" },
		{ name = "empty unavailable policy", field = "unavailable", value = "" } }) do
		helpers.it("refuses inert label " .. change.name .. " (metrics-migration-label)", function()
			local renderer = require("menu.engine.manifest_menu")
			local definition = renderer.get_array(corpus.statuses[1].section)[1]
			local previous = definition[change.field]
			definition[change.field] = change.value
			local ok, err = pcall(function()
				helpers.assert_nil(renderer.template_rows(corpus.statuses[1].section), "invalid label metadata cannot publish a partial status")
			end)
			definition[change.field] = previous
			if not ok then error(err, 0) end
		end)
	end
end)

-- Independent provider-template expectations retain the existing header decoration.
helpers.describe("shared checked and section-header templates", function()
	local function with_rows(platform, rows, callback)
		local renderer = assert(require("menu.engine.renderer").new({
			platform = platform,
			manifest_path = function() return helpers.driver_root() .. "/../common/menu/_generated/menu_manifest.json" end,
			json_decode = Json.decode,
			i18n = {
				get = function(key) return key end,
				section = function(key) return require("menu.engine.labels").decorate_section(key) end,
			},
			logger = { warn = function() end, error = function() end },
		}))
		local declaration = renderer.get_array("metrics_menu")
		local previous = {}
		for index, row in ipairs(declaration) do previous[index] = row end
		for index = #declaration, 1, -1 do declaration[index] = nil end
		for index, row in ipairs(rows) do declaration[index] = row end
		local ok, err = pcall(callback, renderer)
		for index = #declaration, 1, -1 do declaration[index] = nil end
		for index, row in ipairs(previous) do declaration[index] = row end
		if not ok then error(err, 0) end
	end

	for _, platform in ipairs({ "hs", "linux", "ahk" }) do
		helpers.it("decorates inert id-less and named headers on " .. platform .. " (template-header)", function()
			local deliveries = 0
			local header = { type = "section_header", i18n = "menu.gestures.sensitivity_label" }
			with_rows(platform, { header, { type = "---" }, {
				type = "section_header", id = "named_header", i18n = "menu.metrics.privacy_header",
			}}, function(renderer)
				local rows = assert(renderer.template_rows("metrics_menu", {
					named_header = function() deliveries = deliveries + 1 end,
				}, { named_header = function() deliveries = deliveries + 1 end }, {
					named_header = { { label = "unowned child" } },
				}))
				helpers.assert_eq(rows, {
					{ label = "— menu.gestures.sensitivity_label —", disabled = true },
					{ separator = true },
					{ label = "— menu.metrics.privacy_header —", disabled = true },
				})
				local drawn = renderer.render_rows(rows, "template_header_test")
				helpers.assert_eq(drawn[1], { title = "— menu.gestures.sensitivity_label —", disabled = true })
				helpers.assert_eq(drawn[3], { title = "— menu.metrics.privacy_header —", disabled = true })
				helpers.assert_eq(deliveries, 0, "a header cannot invoke native callback or getter payloads")
				header.i18n = "menu.metrics.privacy_header"
				helpers.assert_eq(renderer.template_rows("metrics_menu")[1].label, "— menu.metrics.privacy_header —")
				header.platforms = { "not_this_platform" }
				header.unavailable = "hide"
				helpers.assert_eq(#renderer.template_rows("metrics_menu"), 2, "hidden header does not produce a stand-in")
			end)
		end)

		helpers.it("retains grey header stand-ins on " .. platform .. " (template-header)", function()
			local header = { type = "section_header", i18n = "menu.metrics.privacy_header",
				platforms = { platform }, unavailable = "grey", reason_key = "Not available： detail" }
			with_rows(platform, { header }, function(renderer)
				helpers.assert_eq(renderer.template_rows("metrics_menu"), {
					{ label = "— menu.metrics.privacy_header —", disabled = true },
				}, "applicable grey-policy header retains its ordinary decoration")
				header.platforms = { "other_platform" }
				local rows = assert(renderer.template_rows("metrics_menu"))
				helpers.assert_eq(rows, { { label = "menu.metrics.privacy_header — Not available", disabled = true,
					tooltip = "Not available： detail" } },
					"excluded platform uses the original reason-head stand-in")
				helpers.assert_eq(renderer.render_rows(rows, "grey_header_test"), renderer.build("metrics_menu", "", {}, {}, {}))
			end)
		end)

		helpers.it("keeps check delivery and current readiness on " .. platform .. " (template-check)", function()
			local row = { type = "check", id = "owned_check", i18n = "menu.gestures.mode_single",
				checked_when = { "on" }, disabled_when = { "ready" } }
			with_rows(platform, { row }, function(renderer)
				local deliveries, ready, on, receipt = 0, true, true, false
				local commands = { owned_check = function() deliveries = deliveries + 1; return receipt end }
				local getters = { on = function() return on end, ready = function() return ready end }
				local built = assert(renderer.template_rows("metrics_menu", commands, getters))[1]
				helpers.assert_eq(built.checked, true)
				helpers.assert_eq(built.action(), false, "native refusal propagates exactly")
				helpers.assert_eq(deliveries, 1)
				receipt, on = true, false
				helpers.assert_eq(renderer.template_rows("metrics_menu", commands, getters)[1].checked, false)
				helpers.assert_eq(built.action(), true, "literal native acceptance propagates exactly")
				helpers.assert_eq(deliveries, 2)
				ready = false
				helpers.assert_eq(built.action(), false, "held callback rechecks its current declared readiness")
				helpers.assert_eq(deliveries, 2)
				helpers.assert_eq(renderer.template_rows("metrics_menu", commands, getters)[1].disabled, true)
				helpers.assert_nil(renderer.template_rows("metrics_menu", {}, getters), "missing native owner refuses whole template")
			end)
		end)
	end

	helpers.it("retains every existing id-less header declaration (template-header)", function()
		local file = assert(io.open(helpers.driver_root() .. "/../common/menu/_generated/menu_manifest.json", "rb"))
		local manifest = assert(Json.decode(file:read("*a")))
		file:close()
		-- Every section_header a definition holds, nested ones included: counted
		-- apart from the loop below so a header that loop skips cannot go unseen.
		local function nested_headers(node)
			if type(node) ~= "table" then return 0 end
			local found = node.type == "section_header" and 1 or 0
			for _, child in pairs(node) do found = found + nested_headers(child) end
			return found
		end
		for _, key in ipairs({ "shortcuts_menu", "metrics_menu", "layout_menu", "hotstrings_menu", "tap_holds_menu" }) do
			local definition = manifest[key]
			helpers.assert_type(definition, "table", key .. " must still be declared in the menu manifest")
			local in_menu = 0
			for _, header in ipairs(definition) do
				if header.type == "section_header" then
					in_menu = in_menu + 1
					helpers.assert_nil(header.id, "existing headers retain their id-less contract")
					for _, platform in ipairs({ "hs", "linux", "ahk" }) do
						with_rows(platform, { header }, function(renderer)
							local template = assert(renderer.template_rows("metrics_menu"))
							local drawn = renderer.render_rows(template, "legacy_header_test")
							helpers.assert_eq(drawn, renderer.build("metrics_menu", "", {}, {}, {}), "existing root decoration and filtering are identical")
						end)
					end
				end
			end
			helpers.assert_true(in_menu > 0, key .. " must keep its section headers")
			helpers.assert_eq(in_menu, nested_headers(definition),
				key .. ": every header of the definition must sit at its top level and be checked above")
		end
	end)

	local invalid = {
		{ field = "id", value = "" }, { field = "id", value = 7 },
		{ field = "i18n", value = "" }, { field = "i18n", value = false },
		{ field = "unavailable", value = "" }, { field = "unavailable", value = "grey" },
		{ field = "reason_key", value = "" }, { field = "reason_key", value = false },
		{ field = "command", value = "unowned" }, { field = "caption_getter", value = "unowned" },
		{ field = "checked_when", value = {} }, { field = "disabled_when", value = {} },
		{ field = "disabled", value = false }, { field = "action", value = function() end },
		{ field = "items", value = {} }, { field = "foreign_field", value = "future" },
		{ field = "I18N", value = "wrong_case" },
	}
	for index, mutation in ipairs(invalid) do
		helpers.it("refuses header metadata " .. mutation.field .. " " .. index .. " (template-header)", function()
			for _, platform in ipairs({ "hs", "linux", "ahk" }) do
				local header = { type = "section_header", i18n = "menu.metrics.privacy_header" }
				header[mutation.field] = mutation.value
				with_rows(platform, { { type = "---" }, header }, function(renderer)
					helpers.assert_nil(renderer.template_rows("metrics_menu"), "invalid header refuses the complete partial template")
				end)
			end
		end)
	end
end)


-- Independent provider expectations exercise the shared template and actual
-- native row materialization, without replacing the established policy owner.
local function with_group_policy_rows(platform, row, callback)
	local diagnostics, calls = {}, 0
	local logger = helpers.make_logger_stub()
	logger.error = function(_, message, ...)
		local ok, formatted = pcall(string.format, message, ...)
		diagnostics[#diagnostics + 1] = ok and formatted or message
	end
	local strings = { ["probe.group"] = "Mode: %s", ["probe.reason"] = "Unavailable： native detail" }
	local i18n = { get = function(key) return strings[key] or key end,
		section = function(key) return strings[key] or key end }
	local renderer = assert(require("menu.engine.renderer").new({ platform = platform,
		manifest_path = function() return helpers.driver_root() .. "/../common/menu/_generated/menu_manifest.json" end,
		json_decode = function() return { group_policy_probe = { row } } end,
		i18n = i18n, logger = logger,
	}))
	local children = { { label = "Existing native child", action = function() calls = calls + 1; return false end } }
	local fixture = { renderer = renderer, diagnostics = diagnostics, children = children,
		calls = function() return calls end }
	function fixture.rows(getters)
		return renderer.template_rows("group_policy_probe", {}, getters or {}, { owned_group = children })
	end
	return callback(fixture)
end

helpers.describe("Template groups: existing readiness and reason policy (template-group-policy)", function()
	for _, platform in ipairs({ "hs", "linux", "ahk" }) do
		helpers.it("retains exact absent-policy group data and child refusal on " .. platform, function()
			with_group_policy_rows(platform, { type = "group", id = "owned_group", i18n = "probe.group" }, function(f)
				local rows = assert(f.rows())
				helpers.assert_eq(rows, { { label = "Mode: %s", items = f.children } })
				helpers.assert_true(rows[1].items == f.children, "native child payload identity is retained")
				local drawn = f.renderer.render_rows(rows, "actual_group_probe")
				helpers.assert_nil(drawn[1].disabled)
				helpers.assert_eq(drawn[1].menu[1].fn(), false)
				helpers.assert_eq(f.calls(), 1)
			end)
		end)
		helpers.it("delegates positive group readiness and literal caption to existing owners on " .. platform, function()
			with_group_policy_rows(platform, { type = "group", id = "owned_group", i18n = "probe.group",
				disabled_when = { "ready" }, caption_getter = "caption", disabled_reason_key = "probe.reason" }, function(f)
				local rows = assert(f.rows({ ready = function() return true end, caption = function() return "35% & $" end }))
				helpers.assert_eq(rows, { { label = "Mode: 35% & $", items = f.children } })
				local drawn = f.renderer.render_rows(rows, "actual_group_probe")
				helpers.assert_eq(drawn[1].title, "Mode: 35% & $")
				helpers.assert_nil(drawn[1].disabled)
				helpers.assert_eq(drawn[1].menu[1].fn(), false)
			end)
		end)
		for _, posture in ipairs({ { "false", false }, { "nil", nil } }) do
			helpers.it("delegates " .. posture[1] .. " group readiness and exact reason receipt on " .. platform, function()
				with_group_policy_rows(platform, { type = "group", id = "owned_group", i18n = "probe.group",
					disabled_when = { "ready" }, caption_getter = "caption", disabled_reason_key = "probe.reason" }, function(f)
					local rows = assert(f.rows({ ready = function() return posture[2] end, caption = function() return "Incremental" end }))
					helpers.assert_eq(rows, { { label = "Mode: Incremental", items = f.children,
						disabled = true, disabled_reason_key = "probe.reason" } })
					helpers.assert_true(rows[1].items == f.children)
					local drawn = f.renderer.render_rows(rows, "actual_group_probe")
					helpers.assert_eq(drawn[1].title, "Mode: Incremental — Unavailable")
					helpers.assert_eq(drawn[1].disabled, true)
					helpers.assert_eq(f.calls(), 0, "building a disabled group cannot deliver native work")
					helpers.assert_nil(drawn[1].fn, "a group never gets a dummy actionable callback")
				end)
			end)
		end
		helpers.it("retains disabled group shape without inventing a reason on " .. platform, function()
			with_group_policy_rows(platform, { type = "group", id = "owned_group", i18n = "probe.group",
				disabled_when = { "ready" } }, function(f)
				local rows = assert(f.rows({ ready = function() return false end }))
				helpers.assert_eq(rows, { { label = "Mode: %s", items = f.children, disabled = true } })
				helpers.assert_eq(f.renderer.render_rows(rows, "actual_group_probe")[1].title, "Mode: %s")
			end)
		end)
		helpers.it("a missing group getter fails closed and names the missing owner on " .. platform, function()
			with_group_policy_rows(platform, { type = "group", id = "owned_group", i18n = "probe.group",
				disabled_when = { "ready" } }, function(f)
				helpers.assert_eq(f.rows()[1].disabled, true)
				helpers.assert_eq(#f.diagnostics, 1)
				helpers.assert_true(f.diagnostics[1]:find("ready", 1, true) ~= nil)
				helpers.assert_true(f.diagnostics[1]:find("owned_group", 1, true) ~= nil)
			end)
		end)
		helpers.it("a throwing group getter retains its actual error receipt on " .. platform, function()
			with_group_policy_rows(platform, { type = "group", id = "owned_group", i18n = "probe.group",
				disabled_when = { "ready" } }, function(f)
				local ok, err = pcall(f.rows, { ready = function() error("group-native-read-refused") end })
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("group-native-read-refused", 1, true) ~= nil)
				helpers.assert_eq(f.calls(), 0)
			end)
		end)
		helpers.it("uses every declared group predicate and preserves truthy resolver semantics on " .. platform, function()
			with_group_policy_rows(platform, { type = "group", id = "owned_group", i18n = "probe.group",
				disabled_when = { "first", "second" } }, function(f)
				helpers.assert_nil(f.rows({ first = function() return "native-truthy" end, second = function() return 1 end })[1].disabled)
				helpers.assert_eq(f.rows({ first = function() return true end, second = function() return false end })[1].disabled, true)
			end)
		end)
		helpers.it("honors group platform hiding before invoking a native getter on " .. platform, function()
			with_group_policy_rows(platform, { type = "group", id = "owned_group", i18n = "probe.group",
				platforms = { "other_platform" }, unavailable = "hide", disabled_when = { "ready" } }, function(f)
				helpers.assert_eq(f.rows({ ready = function() error("hidden native getter executed") end }), {})
			end)
		end)
		helpers.it("refuses missing group child data on " .. platform, function()
			with_group_policy_rows(platform, { type = "group", id = "owned_group", i18n = "probe.group",
				disabled_when = { "ready" } }, function(f)
				helpers.assert_nil(f.renderer.template_rows("group_policy_probe", {}, { ready = function() return true end }, {}))
			end)
		end)
	end
end)


--- Replays the actual complete Linux tray with an authentic Metrics module boundary.
--- @param body function Structural source and parent assertions.
local function metrics_parent_fixture(body)
	-- These real modules capture one another. A preceding registered fixture may
	-- reload locale alone; retain a fresh coherent native chain for this case.
	local names = { "core.i18n.engine.core", "core.i18n.engine.locale", "core.i18n.engine.i18n", "menu.engine.manifest_menu", "menu.ui.builder.builder" }
	local previous, original_i18n_safe = {}, rawget(_G, "i18n_safe")
	for module, value in pairs(package.loaded) do previous[module] = value end
	for _, module in ipairs(names) do rawset(package.loaded, module, nil) end
	local completed, failure = xpcall(function()
	-- Complete the genuine discovery/read phase before a requested test locale;
	-- the Language child must not lazily initialize it back to the saved locale.
	require("core.i18n.engine.i18n").init()
	local native = helpers.load_module("menu.ui.builder.builder")
	local renderer, locale = require("menu.engine.manifest_menu"), require("core.i18n.engine.locale")
	local language = locale.current_locale();locale.set_locale("en")
	local observed = {builds=0,parents=0,getters=0}
	local context = { keystats={is_enabled=function()return false end,get_privacy_state=function()return{}end} }
	local function build(paused, enabled)
		context.paused=paused==true
		observed.child_complete=false;observed.parent_complete=false;observed.native_reads_after_child=0
		context.keystats.is_enabled=function()
			-- The menus built after the parent read the same state; those reads are not its own
			if observed.child_complete and not observed.parent_complete then observed.native_reads_after_child=observed.native_reads_after_child+1 end
			return enabled==true
		end
		local rows = native.build(context)
		for _,row in ipairs(rows) do if row.menu and rawequal(row.menu,observed.child) then return row end end
		return nil
	end
	local ok, detail = xpcall(function()body(renderer,build,observed,locale)end,debug.traceback)
	locale.set_locale(language)
	if not ok then error(detail,0) end
	end, debug.traceback)
	for module in pairs(package.loaded) do if previous[module] == nil then rawset(package.loaded, module, nil) end end
	for module, value in pairs(previous) do rawset(package.loaded, module, value) end
	rawset(_G, "i18n_safe", original_i18n_safe)
	helpers.assert_true(rawequal(rawget(_G, "i18n_safe"), original_i18n_safe))
	for _, module in ipairs(names) do helpers.assert_true(rawequal(rawget(package.loaded, module), previous[module]), module) end
	if not completed then error(failure, 0) end
end
local metrics_parent_file = assert(io.open(helpers.driver_root() .. "/../common/tests/corpus/menus/metrics_parent.json", "rb"))
local metrics_parent_raw = metrics_parent_file:read("*a");metrics_parent_file:close()
require("tests.lua.metrics.parent_contract").register(helpers,metrics_parent_fixture,assert(Json.decode(metrics_parent_raw)),"linux")


helpers.describe("Metrics absent native module keeps genuine shared status children", function()
	helpers.it("materializes absent status once without inventing a checked flag", function()
		local renderer = require("menu.engine.manifest_menu")
		local original = renderer.render_rows
		local deliveries, finished = 0
		renderer.render_rows = function(rows, key)
			local result = original(rows,key)
			if key == "linux_metrics_absent_rows" then deliveries=deliveries+1;finished=result end
			return result
		end
		local ok, detail = xpcall(function()
			local rows = helpers.load_module("menu.ui.builder.builder").build({})
			local parent
			for _,row in ipairs(rows)do if row.title==require("core.i18n.engine.i18n").get("menu.metrics.title")then parent=row end end
			helpers.assert_true(parent ~= nil);helpers.assert_nil(parent.checked)
			helpers.assert_true(rawequal(parent.menu,finished));helpers.assert_eq(deliveries,1)
			helpers.assert_eq(#parent.menu,1);helpers.assert_eq(parent.menu[1].disabled,true)
			helpers.assert_nil(parent.menu[1].fn)
		end,debug.traceback)
		renderer.render_rows=original
		if not ok then error(detail,0)end
	end)
end)


helpers.describe("Metrics absent parent final source fence", function()
	helpers.it("refuses after the genuine final caption withdraws an absent-module parent", function()
		local renderer, i18n = require("menu.engine.manifest_menu"), require("core.i18n.engine.i18n")
		local root = assert(renderer.get_root())
		local top, old_group, old_get, old_render = root.top_level, renderer.group_row, i18n.get, renderer.render_rows
		local inside, calls, deliveries, projected = false, 0, 0, nil
		renderer.group_row = function(key, id, ...)
			inside = key == "top_level" and id == "metrics"
			local row = old_group(key,id,...)
			inside = false
			if key == "top_level" and id == "metrics" then projected=row end
			return row
		end
		i18n.get = function(key,...)
			local label=old_get(key,...)
			if inside and key=="menu.metrics.title" then calls=calls+1;root.top_level={} end
			return label
		end
		renderer.render_rows=function(rows,key)
			local result=old_render(rows,key)
			if key=="linux_metrics_absent_rows" then deliveries=deliveries+1 end
			return result
		end
		local ok, rows=pcall(helpers.load_module("menu.ui.builder.builder").build,{})
		i18n.get,renderer.group_row,renderer.render_rows,root.top_level=old_get,old_group,old_render,top
		helpers.assert_type(rows,"table","the protected native build returns actual rows, never an error receipt")
		helpers.assert_true(ok);helpers.assert_eq(calls,1);helpers.assert_eq(deliveries,1)
		helpers.assert_true(projected~=nil,"the genuine GroupRow ran before its authority was rechecked")
		for _,row in ipairs(rows)do helpers.assert_true(not rawequal(row.menu,projected.submenu),"withdrawn absent parent cannot escape")end
	end)
end)


helpers.describe("Metrics absent native failure receipt", function()
	helpers.it("preserves the exact producer error identity through the protected full build", function()
		local renderer = require("menu.engine.manifest_menu")
		local original = renderer.render_rows
		local sentinel, calls = {}, 0
		renderer.render_rows = function(rows, key)
			if key == "linux_metrics_absent_rows" then calls=calls+1;error(sentinel,0) end
			return original(rows,key)
		end
		local ok, detail = pcall(helpers.load_module("menu.ui.builder.builder").build,{})
		renderer.render_rows = original
		helpers.assert_eq(ok,false)
		helpers.assert_true(rawequal(detail,sentinel),"the actual renderer exception must not become rows or a different error")
		helpers.assert_eq(calls,1,"the genuine absent status renderer was reached")
	end)
end)
