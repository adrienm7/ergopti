--- common/tests/lua/menu/item_ref_contract.lua

--- ==============================================================================
--- MODULE: Menu Item Reference Contract
--- DESCRIPTION:
--- Replays the shared reference vectors against `menu.engine.item_ref`,
--- checks that every bindable row of the real manifest resolves with the mode
--- or value its type asks for, and runs references on a built tree the way a
--- binding or a workflow step does: the row's own action, its tick read for
--- on and off, a greyed row refused with its reason. Registered by both Lua
--- drivers; the JavaScript twin and the AutoHotkey port replay the same vectors.
--- ==============================================================================

local M = {}

--- Reads and decodes a JSON file.
--- @param path string
--- @return table
local function read_json(path)
	local handle = assert(io.open(path, "rb"))
	local decoded = assert(require("core.text.engine.json").decode(handle:read("*a")))
	handle:close()
	return decoded
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param vectors_path string Path of menu_item_ref_vectors.json.
--- @param manifest_path string Path of menu_manifest.json.
--- @param platform string This driver's manifest platform ("hs" or "linux").
function M.register(helpers, vectors_path, manifest_path, platform)
	local Ref = require("menu.engine.item_ref")

	helpers.describe("menu item references (shared contract)", function()
		helpers.it("resolves every shared vector to its key or its closed refusal", function()
			local decoded = read_json(vectors_path)
			helpers.assert_true(#decoded.cases > 0, "the corpus holds cases")
			for _, case in ipairs(decoded.cases) do
				local got, code = Ref.resolve(decoded.manifest, case.platform, case.ref)
				local name = case.ref .. " on " .. case.platform
				if case.code ~= nil then
					helpers.assert_eq(got, nil, name .. " is refused")
					helpers.assert_eq(code, case.code, name .. " names its refusal")
				else
					helpers.assert_true(got ~= nil, name .. " resolves (" .. tostring(code) .. ")")
					helpers.assert_eq(got.key, case.key, name .. " key")
					helpers.assert_eq(got.type, case.type, name .. " type")
					helpers.assert_eq(got.ref.entry, case.entry, name .. " entry")
					helpers.assert_eq(got.available, case.available, name .. " availability")
					helpers.assert_eq(got.reason_key, case.reason_key, name .. " reason")
				end
			end
		end)

		helpers.it("resolves every bindable row of the manifest with the suffix its type asks for", function()
			local root = read_json(manifest_path)
			local rows = Ref.bindable_rows(root)
			helpers.assert_true(#rows > 200, "the manifest offers its bindable rows")
			for _, entry in ipairs(rows) do
				local base = entry.menu_key .. "/" .. entry.row
				local refs = {}
				if Ref.SWITCH_TYPES[entry.item.type] then
					refs = { base .. ":on", base .. ":off", base .. ":toggle" }
				elseif entry.item.type == "choice" then
					for _, choice in ipairs(entry.item.choices) do refs[#refs + 1] = base .. "=" .. tostring(choice.value) end
					helpers.assert_true(#refs > 0, base .. " declares its values")
				else
					refs = { base }
				end
				-- A row twinned per platform (a list here, a command there) reads
				-- with the twin drawn here: only the twin drawn here must resolve.
				local twin_here = false
				for _, other in ipairs(root[entry.menu_key]) do
					if other ~= entry.item and Ref.row_name(other) == entry.row and Ref.for_platform(other, platform)
						and not Ref.for_platform(entry.item, platform) then twin_here = true end
				end
				for _, text in ipairs(twin_here and {} or refs) do
					local got, code = Ref.resolve(root, platform, text)
					helpers.assert_true(got ~= nil, text .. " resolves (" .. tostring(code) .. ")")
				end
			end
		end)

		helpers.it("names no switch that lets personal code run (user-code-by-key)", function()
			local root = read_json(manifest_path)
			local defaults = read_json((manifest_path:gsub("menu/_generated/[^/]*$", "updater/data/defaults.json")))
			local switches = defaults.config_backup.personal_code.switches
			helpers.assert_true(#switches > 0, "the backup rules name the switches")
			local offered = {}
			for _, entry in ipairs(Ref.bindable_rows(root)) do offered[entry.menu_key .. "/" .. entry.row] = true end
			for _, switch in ipairs(switches) do
				local feature, seen = switch:gsub("%.enabled$", ""), 0
				for menu_key, rows in pairs(root) do
					for _, item in ipairs(type(rows) == "table" and rows or {}) do
						if type(item) == "table" and (item.path == feature or item.path == switch) then
							seen = seen + 1
							local base = menu_key .. "/" .. Ref.row_name(item)
							helpers.assert_eq(offered[base], nil, base .. " is not offered")
							for _, mode in ipairs({ ":on", ":off", ":toggle" }) do
								helpers.assert_eq({ Ref.resolve(root, platform, base .. mode) }, { nil, "click_only" }, base .. mode)
							end
						end
					end
				end
				helpers.assert_true(seen > 0, switch .. " has its row in the menu")
			end
		end)

		helpers.it("runs a reference through the built row, reading the tick for on and off", function()
			local decoded = read_json(vectors_path)
			local tags, calls = {}, {}
			local function row(key, fields)
				fields.fn = fields.fn or function() calls[#calls + 1] = key; return "ran " .. key end
				tags[fields] = key
				return fields
			end
			local detailed = row("debug_menu/detailed_log", { title = "Detailed log", checked = false })
			local tree = {
				{ title = "Debug", menu = {
					row("debug_menu/open_logs", { title = "Open logs" }),
					detailed,
				} },
				{ title = "Hotstrings", menu = {
					row("hotstrings_menu/hotstrings_toggle", { title = "Enable", checked = true }),
				} },
				{ title = "Configuration", menu = {
					row("configuration_menu/reading_spacing", { title = "Spacing", menu = {
						row("configuration_menu/reading_spacing=default", { title = "Default", checked = true }),
						row("configuration_menu/reading_spacing=wide", { title = "Wide", checked = false }),
					} }),
				} },
			}
			local function tag_of(r) return tags[r] end
			local function run(text)
				local resolved = assert(Ref.resolve(decoded.manifest, platform, text))
				return Ref.run(tree, tag_of, resolved)
			end

			helpers.assert_eq(run("debug_menu/open_logs").status, "ran", "a command runs")
			helpers.assert_eq(run("debug_menu/detailed_log:off").status, "already", "off on an unchecked row does nothing")
			helpers.assert_eq(run("debug_menu/detailed_log:on").status, "ran", "on on an unchecked row runs it")
			detailed.checked = true
			helpers.assert_eq(run("debug_menu/detailed_log:on").status, "already", "on on a checked row does nothing")
			helpers.assert_eq(run("debug_menu/detailed_log:toggle").status, "ran", "toggle always runs")
			helpers.assert_eq(run("hotstrings_menu/hotstrings_toggle:off").status, "ran", "off on a checked toggle runs")
			helpers.assert_eq(run("configuration_menu/reading_spacing=wide").status, "ran", "another value runs")
			helpers.assert_eq(run("configuration_menu/reading_spacing=default").status, "already",
				"the current value does nothing")
			helpers.assert_eq(table.concat(calls, ","),
				"debug_menu/open_logs,debug_menu/detailed_log,debug_menu/detailed_log,"
				.. "hotstrings_menu/hotstrings_toggle,configuration_menu/reading_spacing=wide",
				"each run called the row's own action, once")
		end)

		helpers.it("refuses a greyed, absent or repeated row with its reason", function()
			local decoded = read_json(vectors_path)
			local tags = {}
			local greyed = { title = "Open logs — Off", disabled = true, tooltip = "Logging is off." }
			tags[greyed] = "debug_menu/open_logs"
			local spacing = { title = "Spacing — Paused", disabled = true, tooltip = "Paused." }
			tags[spacing] = "configuration_menu/reading_spacing"
			local twin_a, twin_b = { title = "A", fn = function() end }, { title = "B", fn = function() end }
			tags[twin_a], tags[twin_b] = "hotstrings_menu/hotstrings_toggle", "hotstrings_menu/hotstrings_toggle"
			local tree = { greyed, spacing, twin_a, twin_b }
			local function tag_of(r) return tags[r] end
			local function run(text, on_platform)
				local resolved = assert(Ref.resolve(decoded.manifest, on_platform or platform, text))
				return Ref.run(tree, tag_of, resolved)
			end

			local out = run("debug_menu/open_logs")
			helpers.assert_eq(out.status, "refused", "a greyed row is refused")
			helpers.assert_eq(out.reason_text, "Logging is off.", "with the reason its tray shows")
			out = run("configuration_menu/reading_spacing=wide")
			helpers.assert_eq(out.reason_text, "Paused.", "a greyed choice refuses its values with its reason")
			out = run("debug_menu/detailed_log:on")
			helpers.assert_eq(out.reason_key, "menu_command.refused.not_shown", "a row the tray did not draw")
			out = run("hotstrings_menu/hotstrings_toggle:toggle")
			helpers.assert_eq(out.reason_key, "menu_command.refused.per_entry", "a row drawn once per entry")
			out = run("debug_menu/mac_only", "linux")
			helpers.assert_eq(out.reason_key, "menu_command.refused.hidden", "a row this platform hides")
		end)

		helpers.it("executes a reference end to end, notifying each refusal in the user's words", function()
			local decoded = read_json(vectors_path)
			local tags, ran, notices, lines = {}, 0, {}, {}
			local row = { title = "Open logs", fn = function() ran = ran + 1 end }
			tags[row] = "debug_menu/open_logs"
			local function record(level) return function(_, text, ...) lines[#lines + 1] = level .. " " .. text:format(...) end end
			local ports = {
				resolve = function(text) return Ref.resolve(decoded.manifest, platform, text) end,
				tag_of = function(r) return tags[r] end,
				tree = function() return { { title = "Debug", menu = { row } } } end,
				translate = function(key)
					if key == "menu.debug.open_logs" then return "Open logs" end
					return key .. " {1} {2}"
				end,
				notify = function(text) notices[#notices + 1] = text end,
				logger = { start = record("START"), success = record("SUCCESS"), warn = record("WARN"),
					error = record("ERROR") },
				log = "test",
			}
			helpers.assert_true(Ref.execute("debug_menu/open_logs", ports), "a valid reference runs")
			helpers.assert_eq(ran, 1, "its row's own action, once")
			helpers.assert_eq(#notices, 0, "with no notice")
			helpers.assert_true(not Ref.execute("debug_menu/nope", ports), "a stale reference is refused")
			helpers.assert_eq(notices[1], "menu_command.error.unknown_item debug_menu/nope ",
				"with the localized error naming it")
			row.disabled, row.fn, row.tooltip = true, nil, "Logging is off."
			helpers.assert_true(not Ref.execute("debug_menu/open_logs", ports), "a greyed row is refused")
			helpers.assert_eq(notices[2], "menu_command.notice.refused Open logs Logging is off.",
				"with its label and the reason its tray shows")
			local starts, ends = 0, 0
			for _, line in ipairs(lines) do
				if line:find("^START") then starts = starts + 1 else ends = ends + 1 end
			end
			helpers.assert_eq(starts, 3, "each run starts once")
			helpers.assert_eq(ends, 3, "and ends once: success, warning or error")
		end)

		helpers.it("names a row drawn once per entry with its entry (menu-row-entries)", function()
			local Entries = require("menu.engine.rows.row_entries")
			local decoded = read_json(vectors_path)
			local tags, ran = {}, {}
			local function row(key, entry, title, fields)
				fields = fields or {}
				fields.title = title
				if fields.menu == nil then fields.fn = function() ran[#ran + 1] = title end end
				tags[fields] = key
				if entry then Entries.mark(fields, entry, fields.switch) end
				return fields
			end
			local list = "debug_menu/providers"
			local tree = {
				row(list, "work", "Work", { menu = {
					row("debug_menu/open_logs", nil, "Work logs"),
					row(list, "café.toml", "Café", { checked = true, switch = true }),
				} }),
				row(list, "home", "Home", { menu = { row("debug_menu/open_logs", nil, "Home logs") } }),
				row(list, "twin", "Twin A"), row(list, "twin", "Twin B"),
				row(list, "alone", "Alone"),
				row(list, "off", "Off", { switch = true }),
				row(list, ("x"):rep(300), "Too long"),
			}
			local function tag_of(r) return tags[r] end
			local function resolve(text) return Ref.resolve(decoded.manifest, platform, text) end
			local rows = Ref.flatten(Ref.picker_tree(tree, tag_of, resolve))
			local offered = {}
			for _, offer in ipairs(rows) do offered[#offered + 1] = offer.value .. " " .. offer.type end
			helpers.assert_eq(offered, {
				"debug_menu/open_logs@work command", list .. "@work/caf%C3%A9.toml check",
				"debug_menu/open_logs@home command", list .. "@alone command", list .. "@off check",
			}, "two rows of one entry, and a key no reference can hold, are left out")

			local function run(text) return Ref.run(tree, tag_of, assert(resolve(text), text)) end
			helpers.assert_eq(run("debug_menu/open_logs@home").status, "ran")
			helpers.assert_eq(run(list .. "@work/caf%C3%A9.toml:on").status, "already")
			helpers.assert_eq(run(list .. "@work/caf%C3%A9.toml:off").status, "ran")
			helpers.assert_eq(run(list .. "@off:off").status, "already", "a switch drawn without its tick is off")
			helpers.assert_eq(ran, { "Home logs", "Café" })
			helpers.assert_eq(run("debug_menu/open_logs").reason_key, "menu_command.refused.per_entry")
			helpers.assert_eq(run("debug_menu/open_logs@school").reason_key, "menu_command.refused.entry_gone")
			helpers.assert_eq(run(list .. "@alone:on").reason_key, "menu_command.error.mode_forbidden")
			helpers.assert_eq(run(list .. "@work/caf%C3%A9.toml").reason_key, "menu_command.error.mode_required")
			helpers.assert_eq(#ran, 2, "a refused reference runs nothing")
		end)

		helpers.it("lists the tray's rows as a tree mirroring it, without rows drawn per entry", function()
			local decoded = read_json(vectors_path)
			local tags = {}
			local function row(key, fields) tags[fields] = key; return fields end
			local tree = {
				{ title = "Debug", menu = {
					row("debug_menu/open_logs", { title = "Open logs", fn = function() end }),
					{ title = "-" },
					row("debug_menu/detailed_log", { title = "Detailed log", fn = function() end, checked = false }),
				} },
				{ title = "Configuration", menu = {
					row("configuration_menu/reading_spacing", { title = "Spacing", menu = {
						row("configuration_menu/reading_spacing=default", { title = "Default", fn = function() end }),
						row("configuration_menu/reading_spacing=wide", { title = "Wide", fn = function() end }),
					} }),
					{ title = "Files", menu = {
						row("hotstrings_menu/hotstrings_toggle", { title = "A", fn = function() end }),
						row("hotstrings_menu/hotstrings_toggle", { title = "B", fn = function() end }),
					} },
				} },
				{ title = "Untagged", fn = function() end },
			}
			local nodes = Ref.picker_tree(tree, function(r) return tags[r] end,
				function(text) return Ref.resolve(decoded.manifest, platform, text) end)
			local rows = Ref.flatten(nodes)
			helpers.assert_eq(#nodes, 2, "only submenus holding a nameable row")
			helpers.assert_eq(#rows, 4, "a repeated row is left out")
			helpers.assert_eq(rows[1].label, "Debug › Open logs")
			helpers.assert_eq(rows[1].value, "debug_menu/open_logs")
			helpers.assert_eq(rows[1].type, "command")
			helpers.assert_eq(rows[2].value, "debug_menu/detailed_log")
			helpers.assert_eq(rows[2].type, "check", "a switch says so, for the mode chooser")
			helpers.assert_eq(rows[3].label, "Configuration › Spacing › Default")
			helpers.assert_eq(rows[4].value, "configuration_menu/reading_spacing=wide")
			helpers.assert_eq(rows[4].type, "choice")
		end)
	end)
end

return M
