--- tests/support/hotstrings/menu_world/custom.lua

--- ==============================================================================
--- MODULE: Hotstring Menu World — Personal Menu
--- DESCRIPTION:
--- The personal hotstrings menu over the menu desk: the editor it opens, the
--- source owners of the personal files and the whole tree it draws, read back as
--- one line per row so a test states the menu a user sees.
---
--- FEATURES & RATIONALE:
--- 1. Every native owner answers from a field of the world, so a test can turn
---    one refusal on and observe what the click leaves behind.
--- 2. The shared renderer and the personal-file descriptors are the real ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local M = {}

local OWNED = {
	"settings.engine.scope.personal_file_scope", "settings.engine.preferences.preferences",
	"settings.engine.preferences.personal_file_controls", "hotstrings.engine.catalogue.personal_metadata",
	"hotstrings.engine.catalogue.personal_hotstrings", "hotstrings.ui.hotstrings_config_window",
	"menu.ui.keyboard.keymap_lifecycle", "settings.engine.publication.save_failure",
	"hotstrings.engine.catalogue.personal_files",
}

local function doubles(w)
	package.loaded["settings.engine.scope.personal_file_scope"] = {
		bind = function(_, record)
			w.bound[#w.bound + 1] = record and record.name or false
			return function()
				if w.admission_throws then error("admission failed", 0) end
				return w.admitted
			end
		end,
	}
	package.loaded["settings.engine.preferences.preferences"] = {
		personal_choices_available = function(choices)
			w.asked[#w.asked + 1] = choices
			return w.choices_available
		end,
	}
	package.loaded["settings.engine.preferences.personal_file_controls"] = {
		capture = function(group) return w.bindings[group] end,
		apply = function(binding, section, field, value)
			w.applied[#w.applied + 1] = { binding = binding, section = section, field = field, value = value }
			return w.apply_answer
		end,
	}
	package.loaded["hotstrings.engine.catalogue.personal_metadata"] = {
		readonly_fields = function(content, section, override)
			w.metadata_reads[#w.metadata_reads + 1] = { content, section, override }
			return w.readonly_fields
		end,
	}
	package.loaded["hotstrings.engine.catalogue.personal_hotstrings"] = {
		unavailable_directories = function() return w.blocked end,
		adoption_current = function(record)
			w.adoption_asked[#w.adoption_asked + 1] = record
			return w.adoption
		end,
	}
	package.loaded["hotstrings.ui.hotstrings_config_window"] = {
		open = function() w.windows = w.windows + 1 return w.window_answer end,
	}
end

local function editor(w)
	local calls = w.editor_calls
	return {
		open = function(what) calls[#calls + 1] = { "open", what or false } end,
		set_default_section = function(name) calls[#calls + 1] = { "default", name or false } end,
		set_close_on_add = function(value) calls[#calls + 1] = { "close", value } end,
	}
end

--- Runs `body(world)` with a fresh desk, engine double and source owners.
--- @param body function
function M.run(body)
	Desk.run(function(desk, ctx)
		helpers.with_fresh_modules(OWNED, function()
			for _, name in ipairs(OWNED) do package.loaded[name] = nil end
			local w = { desk = desk, ctx = ctx, km = desk.keymap, bound = {}, admitted = true, asked = {},
				choices_available = true, bindings = {}, applied = {}, apply_answer = true, metadata_reads = {},
				readonly_fields = {}, blocked = {}, adoption = true, adoption_asked = {}, windows = 0,
				window_answer = true, editor_calls = {} }
			doubles(w)
			desk.formats["menu.hotstrings.default_category_prefix"] = "Default: "
			ctx.hotstring_editor = editor(w)
			local Files = require("hotstrings.engine.catalogue.personal_files")
			function w.custom() return require("hotstrings.ui.menu.custom") end
			--- Registers a group and lists its file, as the loader does.
			function w.group(name, sections, enabled, path)
				w.km.add_group(name, sections, enabled)
				if name ~= "custom" then ctx.hotfiles[#ctx.hotfiles + 1] = name end
				ctx.hotfile_paths[name] = path
			end
			--- Registers one extra personal file under its canonical identity.
			function w.file(components, sections, options)
				options = options or {}
				local source = Files.describe(components)
				w.group(source.id, sections, options.enabled, "/root/" .. table.concat(components, "/"))
				ctx.personal_files = ctx.personal_files or {}
				ctx.personal_files[#ctx.personal_files + 1] = { name = source.id, path = ctx.hotfile_paths[source.id],
					personal_source = source, admitted = options.admitted }
				w.bindings[source.id] = { record = { name = source.id, content = "text of " .. components[#components] },
					native = { current = function() return w.native_current ~= false end } }
				return source.id
			end
			function w.build(counts) return w.custom().build_custom(ctx, counts) end
			body(w)
		end)
	end)
end

local function flags(row)
	local marks = {}
	if row.checked == true then marks[#marks + 1] = "[x]" elseif row.checked == false then marks[#marks + 1] = "[ ]" end
	if row.disabled then marks[#marks + 1] = "(off)" end
	if Rows.action(row) then marks[#marks + 1] = "*" end
	return #marks > 0 and (" " .. table.concat(marks, " ")) or ""
end

--- One line per row, indented by depth: caption, tick, grayed state and whether
--- a click does anything (`*`).
--- @param rows table
--- @return table lines
function M.lines(rows)
	local out = {}
	local function walk(list, depth)
		for _, row in ipairs(list or {}) do
			out[#out + 1] = string.rep("  ", depth) .. Rows.title(row) .. flags(row)
			walk(Rows.children(row), depth + 1)
		end
	end
	walk(rows, 0)
	return out
end

--- Fails with both listings when the menu differs from the expected lines.
--- @param rows table
--- @param expected table
function M.assert_tree(rows, expected)
	helpers.assert_eq(table.concat(M.lines(rows), "\n"), table.concat(expected, "\n"))
end

return M
