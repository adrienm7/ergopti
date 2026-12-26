--- tests/unit/hotstrings/engine/common/store/test_studio_answer.lua

--- What the Studio receives of the user's hotstrings: enabled sections,
--- literal personal entries, end characters, or one refusal code.
local helpers = require("tests.helpers")
local Studio = require("hotstrings.engine.studio_hotstrings")

local function entry(fields)
	local value = { trigger = "t", output = "o" }
	for key, field in pairs(fields or {}) do value[key] = field end
	return value
end

--- The driver's reader over the real shared tree.
local function read_shared(relative)
	local path = require("core.fs.engine.paths").shared(relative)
	return require("core.fs.engine.file_head").read(path), path
end

--- Ports over one personal document.
local function ports(document, overrides)
	local value = {
		read_shared = read_shared,
		section_enabled = function(_, section) return section ~= "off" end,
		personal_sources = function() return { { group = "personal", path = "p" } } end,
		parse = function() return document or { sections = {}, sections_order = {} }, true end,
		cascade_max_arrows = function() return 3 end,
		terminators = { defs = function() return {} end, enabled = function() return true end,
			consume = function() return false end },
	}
	for key, field in pairs(overrides or {}) do value[key] = field end
	return value
end

helpers.describe("common studio hotstrings: the answer", function()
	helpers.it("keeps the enabled sections the page asked for", function()
		local ok, answer = Studio.read({ "g.on", "g.off" }, ports())
		helpers.assert_eq(ok, true)
		helpers.assert_eq(answer, { sections = { "g.on" }, personal = {}, terminators = {}, cascade_max_arrows = 3 })
	end)

	helpers.it("sends only the literal entries of enabled personal sections", function()
		local document = {
			meta = { priority = 7, sections = { a = { priority = 8 } } },
			sections_order = { "-", "a", "b", "off", "missing", "bare" },
			sections = {
				["-"] = { entries = { entry() } },
				a = { entries = { entry({ is_word = true, auto_expand = true, is_case_sensitive = true,
					is_case_sensitive_strict = true, final_result = true }), entry({ priority = 9 }),
					entry({ enabled = false }), entry({ template = true }), entry({ action = "x" }),
					entry({ is_private = true }), entry({ trigger = "" }), entry({ trigger = 1 }), entry({ output = 1 }) } },
				b = { entries = { entry({ enabled = true }) } },
				off = { entries = { entry() } },
				bare = {},
			},
		}
		local ok, answer = Studio.read({}, ports(document))
		helpers.assert_eq(ok, true)
		helpers.assert_eq(#answer.personal, 3)
		helpers.assert_eq(answer.personal[1], { trigger = "t", output = "o", is_word = true, auto_expand = true,
			is_case_sensitive = true, is_case_sensitive_strict = true, final_result = true, priority = 8 })
		helpers.assert_eq(answer.personal[2].priority, 9)
		helpers.assert_eq(answer.personal[3], { trigger = "t", output = "o", is_word = false, auto_expand = false,
			is_case_sensitive = false, is_case_sensitive_strict = false, final_result = false, priority = 7 })
	end)

	helpers.it("falls back to the tier when the file declares no priority", function()
		local document = { meta = 1, sections_order = { "a" }, sections = { a = { entries = { entry() } } } }
		local _, answer = Studio.read({}, ports(document))
		helpers.assert_eq(answer.personal[1].priority, 50)
		document.meta = { priority = "7", sections = 2 }
		_, answer = Studio.read({}, ports(document, { tiers = { personal = 4 } }))
		helpers.assert_eq(answer.personal[1].priority, 4)
	end)

	helpers.it("writes the magic key's end character as the marker", function()
		local terminators = {
			defs = function() return { 1, { chars = { "x" } }, { key = "star", chars = { "j" } },
				{ key = "space", chars = { " ", "_" } }, { key = "off", chars = { "y" } } } end,
			enabled = function(key) return key ~= "off" end,
			consume = function(key) return key == "star" end,
		}
		local _, answer = Studio.read({}, ports(nil, { terminators = terminators }))
		helpers.assert_eq(answer.terminators, { { chars = { "★" }, consume = true },
			{ chars = { " ", "_" }, consume = false } })
	end)
end)

helpers.describe("common studio hotstrings: refusals", function()
	helpers.it("refuses invalid section ids", function()
		local many = {}
		for index = 1, 1000 do many[index] = "g.s" end
		helpers.assert_eq((Studio.read(many, ports())), true)
		many[1001] = "g.s"
		for _, candidates in ipairs({ many, "g.s", { 1 }, { "g" }, { "G.s" }, { "g.s.t" } }) do
			local ok, code, detail = Studio.read(candidates, ports())
			helpers.assert_eq({ ok, code }, { false, "hotstrings_request_invalid" })
			helpers.assert_eq(type(detail), "string")
		end
	end)

	helpers.it("refuses the whole answer when something cannot be read", function()
		local function refused(overrides, part)
			local ok, code, detail = Studio.read({}, ports(nil, overrides))
			helpers.assert_eq({ ok, code }, { false, "hotstrings_unreadable" })
			helpers.assert_contains(detail, part)
		end
		refused({ parse = function() return {}, false end }, "personal hotstrings file")
		refused({ parse = function() return "x", true end }, "personal hotstrings file")
		refused({ cascade_max_arrows = function() return 1.5 end }, "cascade bound")
		refused({ cascade_max_arrows = function() return "1" end }, "cascade bound")
		for _, chars in ipairs({ {}, "x" }) do
			refused({ terminators = { defs = function() return { { key = "k", chars = chars } } end,
				enabled = function() return true end } }, "end character k")
		end
		refused({ personal_sources = function() error("boom") end }, "boom")
	end)
end)
