--- _shared/tests/lua/shortcuts/keep_awake_matcher_work_contract.lua

--- ==============================================================================
--- MODULE: Auto-Click Matcher Work Contract
--- DESCRIPTION:
--- What the shared matcher does and does not redo within one 700 ms tick: which
--- resizes, halvings and window sums it builds, what its coarse pass reports,
--- and which flat-looking places a wide margin still refines.
--- ==============================================================================

local M = {}

local Matcher = require("shortcuts.engine.keep_awake.auto_click_matcher")
local Pictures = require("tests.lua.shortcuts.keep_awake_pictures")
local picture, texture, flat = Pictures.picture, Pictures.texture, Pictures.flat
local paste, options = Pictures.paste, Pictures.options

--- Runs fn with one matcher function replaced by a recorder around it.
local function watched(name, record, fn)
	local original = Matcher[name]
	Matcher[name] = function(...) return record(original, ...) end
	local ok, err = pcall(fn, original)
	Matcher[name] = original
	assert(ok, err)
end

local function checker(x, y) return (x + y) % 2 == 0 and 40 or 200 end

local function resizing(helpers)
	helpers.it("matcher: a factor of one is the picture itself, not a copy", function()
		local image = picture(8, 8, texture)
		helpers.assert_true(Matcher.scale(image, 1) == image, "nothing to resize")
	end)

	helpers.it("matcher: at the capture's own display scale the template is searched as it is", function()
		local template = picture(8, 8, texture)
		local image = paste(picture(30, 24, flat), template, 3, 2)
		local searched
		watched("find_at_scale", function(original, shot, prepared, ...)
			searched = prepared.image
			return original(shot, prepared, ...)
		end, function()
			Matcher.find(image, template, options({ capture_scale = 1.5, display_scale = 1.5, display_scales = { 1, 1.5 } }))
		end)
		helpers.assert_true(searched == template, "no copy is built")
	end)
end

local function coarse(helpers)
	helpers.it("matcher: a wide margin still refines places the coarse pass sees as flat", function()
		-- A checkerboard averages to one gray at every phase, so every coarse
		-- window of this capture correlates with nothing: its score is zero.
		local capture = picture(20, 16, checker)
		local template = picture(12, 12, function(x, y)
			return checker(x, y) + ((x < 6) == (y < 6) and 6 or -6)
		end)
		local match = Matcher.find(capture, template, options({ threshold = 0.5, coarse_margin = 0.5 }))
		helpers.assert_not_nil(match, "refined at full size")
		helpers.assert_true(match.score >= 0.5, "score " .. match.score)
		helpers.assert_nil(Matcher.find(capture, template, options({ threshold = 0.5, coarse_margin = 0.4 })),
			"under the margin they are not refined")
	end)

	helpers.it("matcher: a coarse pass that sees a flat template says so to its caller", function()
		local template = picture(12, 12, checker)
		local image = paste(picture(30, 20, flat), template, 5, 3)
		local match, reason
		watched("find_at_scale", function(original, ...)
			match, reason = original(...)
			return match, reason
		end, function() Matcher.find(image, template, options()) end)
		helpers.assert_nil(match, "not searched")
		helpers.assert_eq(reason, "template_uniform")
	end)

	helpers.it("matcher: a phase too narrow for the halved template is not built", function()
		local template = picture(12, 12, texture)
		for _, case in ipairs({ { 12, 12, 1 }, { 12, 40, 2 }, { 40, 12, 2 }, { 40, 40, 4 } }) do
			local capture = paste(picture(case[1], case[2], flat), template, 0, 0)
			local halved = 0
			watched("halve", function(original, image, ...)
				if image == capture then halved = halved + 1 end
				return original(image, ...)
			end, function() Matcher.find(capture, template, options()) end)
			helpers.assert_eq(halved, case[3], "halvings of a " .. case[1] .. "x" .. case[2] .. " capture")
		end
	end)

	helpers.it("matcher: the window sums of a capture are built once for a shared cache", function()
		local template = picture(8, 8, texture)
		local image = paste(picture(30, 24, flat), template, 3, 2)
		local prepared
		watched("find_at_scale", function(original, shot, given, ...)
			prepared = given
			return original(shot, given, ...)
		end, function() Matcher.find(image, template, options()) end)
		local cache = { variants = {} }
		Matcher.find_at_scale(image, prepared, 0.99, options(), cache)
		local sum, sq = cache.sum, cache.sq
		helpers.assert_not_nil(sum, "kept")
		Matcher.find_at_scale(image, prepared, 0.99, options(), cache)
		helpers.assert_true(cache.sum == sum and cache.sq == sq, "not rebuilt for the next search")
	end)
end

--- Registers the contract.
--- @param helpers table The suite's test helpers.
function M.register(helpers)
	helpers.describe("auto-click matcher: no needless resize", function() resizing(helpers) end)
	helpers.describe("auto-click matcher: the coarse pass", function() coarse(helpers) end)
end

return M
