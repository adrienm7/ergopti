--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_damaged_line.lua

--- ==============================================================================
--- MODULE: A Damaged Line of the Personal File Costs Only Itself (macOS)
--- DESCRIPTION:
--- One line the reader refuses used to refuse the whole personal group. The
--- registry now registers every other line, names the damaged one by its number
--- and leaves the file as it is.
--- ==============================================================================

local helpers = require("tests.helpers")

local with_registry = require("tests.support.hotstrings.worlds.damaged_file_world").with_registry

local DAMAGED = {
	{ name = "a half character", line = '"secretword" = { output = "\\uD800" }' },
	{ name = "a forbidden escape", line = '"secretword" = "bad \\q"' },
	{ name = "a literal text never closed", line = "\"secretword\" = { output = 'unclosed }" },
	{ name = "a literal key never closed by an equals sign", line = "'secretword = 'x'" },
	{ name = "a text going on after its closing apostrophe",
		line = "'secretword' = { output = 'it''s', is_word = true }" },
	{ name = "a trigger written twice", line = '"zzfirst" = { output = "secretword" }' },
}

local function source(damaged)
	return table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]",
		'"zzfirst" = { output = "y" }', damaged, '"zzlast" = { output = "y" }', "" }, "\n")
end

local function triggers(state)
	local seen = {}
	for _, mapping in ipairs(state.mappings) do
		if mapping.trigger:find("^zz") then seen[mapping.trigger] = true end
		helpers.assert_true(mapping.trigger ~= "secretword", "the damaged line is not registered")
	end
	return seen.zzfirst == true and seen.zzlast == true
end

local function with_file(content, body)
	local path = os.tmpname()
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(content))
	assert(handle:close())
	local ok, problem = pcall(body, path)
	os.remove(path)
	if not ok then error(problem, 0) end
end

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local content = handle:read("*a")
	handle:close()
	return content
end

helpers.describe("personal group at load: a damaged line (personal-damaged-line-load)", function()
	for _, case in ipairs(DAMAGED) do
		helpers.it("costs only itself: " .. case.name, function()
			local content = source(case.line)
			with_file(content, function(path)
				with_registry(function(Registry, state, lines)
					helpers.assert_eq(Registry.load_toml("personal", path), true)
					helpers.assert_true(triggers(state), "the other lines are registered")
					local logged = table.concat(lines, "\n")
					helpers.assert_true(logged:find("line(s) 5 ", 1, true) ~= nil, "the line number is told: " .. logged)
					helpers.assert_true(logged:find("secretword", 1, true) == nil, "the text is withheld")
					helpers.assert_eq(read(path), content, "the file keeps its bytes")
				end)
			end)
		end)
	end

	helpers.it("leaves a shipped group with such a line refused", function()
		with_file(source(DAMAGED[1].line), function(path)
			with_registry(function(Registry)
				local Paths = require("core.fs.engine.paths")
				local shared = Paths.shared
				-- The folder of the file stands for the shipped catalogue.
				Paths.shared = function(rel)
					if rel == "hotstrings/data/catalogue" then return path:match("^(.*)/") end
					return shared(rel)
				end
				local ok, committed = pcall(Registry.load_toml, "magickey", path)
				Paths.shared = shared
				helpers.assert_eq(ok and committed, false)
			end)
		end)
	end)
end)
