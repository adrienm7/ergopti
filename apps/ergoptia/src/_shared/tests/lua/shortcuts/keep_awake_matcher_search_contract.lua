--- _shared/tests/lua/shortcuts/keep_awake_matcher_search_contract.lua

--- ==============================================================================
--- MODULE: Auto-Click Matcher Search Contract
--- DESCRIPTION:
--- How the shared matcher spends its search: which places the coarse pass
--- keeps, how many of them are refined, which of two equal places wins, and
--- the small answers around it (gray, a refused click point, a flat coarse
--- picture). The Windows twin must resolve the same pictures the same way.
--- ==============================================================================

local M = {}

local Matcher = require("shortcuts.engine.keep_awake.auto_click_matcher")
local Pictures = require("tests.lua.shortcuts.keep_awake_pictures")
local picture, texture, flat = Pictures.picture, Pictures.texture, Pictures.flat
local paste, options = Pictures.paste, Pictures.options

--- A copy of a picture with each pixel passed through change(value, x, y).
local function mapped(source, change)
	return picture(source.width, source.height, function(x, y)
		return change(source.pixels[y * source.width + x + 1], x, y)
	end)
end

--- The template with the two pixels of each row pair swapped: every 2x2 block
--- averages as before, so the coarse pass cannot tell them apart.
local function decoy(template)
	return picture(template.width, template.height, function(x, y)
		local other = x % 2 == 0 and x + 1 or x - 1
		return template.pixels[y * template.width + other + 1]
	end)
end

local function place(match) return match and (match.x .. "," .. match.y) or "none" end

local function refine_budget(helpers)
	for _, side in ipairs({ 12, 26 }) do
		local template = picture(side, side, texture)
		local function search(true_at, decoy_at, candidates)
			local image = paste(paste(picture(90, 70, flat), decoy(template), decoy_at[1], decoy_at[2]), template,
				true_at[1], true_at[2])
			return place(Matcher.find(image, template, options({ coarse_candidates = candidates })))
		end
		local where = " (" .. side .. " px)"

		helpers.it("matcher: one refine slot goes to the first of equal places in reading order" .. where, function()
			helpers.assert_eq(search({ 7, 3 }, { 50, 31 }, 1), "7,3", "the button above the look-alike")
			helpers.assert_eq(search({ 50, 3 }, { 7, 31 }, 1), "50,3", "above, though to its right")
			helpers.assert_eq(search({ 6, 31 }, { 51, 3 }, 1), "none", "the look-alike above takes the slot")
			helpers.assert_eq(search({ 50, 31 }, { 7, 2 }, 1), "none", "above, though to its left")
			helpers.assert_eq(search({ 7, 5 }, { 50, 5 }, 1), "7,5", "the left one of a row")
			helpers.assert_eq(search({ 50, 5 }, { 7, 5 }, 1), "none", "the look-alike on the left")
			helpers.assert_eq(search({ 8, 4 }, { 51, 4 }, 1), "8,4", "whatever pixel each starts on")
			helpers.assert_eq(search({ 51, 4 }, { 8, 4 }, 1), "none", "and the other way round")
		end)

		helpers.it("matcher: two refine slots reach the second place" .. where, function()
			helpers.assert_eq(search({ 6, 31 }, { 51, 3 }, 2), "6,31", "behind the look-alike")
			helpers.assert_eq(search({ 51, 31 }, { 8, 3 }, 2), "51,31", "behind the look-alike, on an odd column")
			helpers.assert_eq(search({ 50, 5 }, { 7, 5 }, 2), "50,5", "on its right")
		end)
	end

	helpers.it("matcher: the strongest coarse place takes the slot before an earlier weaker one", function()
		local template = picture(12, 12, texture)
		local noisy = mapped(template, function(v, x, y)
			return math.min(255, v + ((math.floor(x / 2) * 13 + math.floor(y / 2) * 29) % 7) * 6)
		end)
		local image = paste(paste(picture(60, 50, flat), noisy, 4, 3), template, 31, 27)
		local match = Matcher.find(image, template, options({ threshold = 0.5, coarse_candidates = 1 }))
		helpers.assert_eq(place(match), "31,27", "the exact copy")
	end)

	helpers.it("matcher: a place the coarse pass scores under the margin is not refined", function()
		for _, side in ipairs({ 12, 16 }) do
			local template = picture(side, side, texture)
			local noisy = mapped(template, function(v, x, y)
				return math.max(0, math.min(255, v + ((math.floor(x / 2) * 7 + math.floor(y / 2) * 3) % 5 - 2) * 40))
			end)
			local image = paste(picture(40, 30, flat), noisy, 9, 5)
			local loose = Matcher.find(image, template, options({ threshold = 0.6, coarse_margin = 0.6 }))
			helpers.assert_eq(place(loose), "9,5", side .. " px: found with a wide margin")
			helpers.assert_true(loose.score < 0.95, side .. " px: it is a noisy copy")
			local strict = Matcher.find(image, template,
				options({ threshold = loose.score - 0.001, coarse_margin = 0 }))
			helpers.assert_nil(strict, side .. " px: its coarse score is under the threshold")
		end
	end)
end

local function places(helpers)
	helpers.it("matcher: of two equal scores the earlier place wins, whichever the coarse pass preferred", function()
		local template = picture(12, 12, function(x, y) return texture(x, y) % 100 end)
		-- Twice the contrast correlates exactly as well at full size, less well once halved and rounded.
		local strong = mapped(template, function(v) return 2 * v end)
		local function first(strong_at, exact_at)
			local image = paste(paste(picture(60, 50, flat), strong, strong_at[1], strong_at[2]), template,
				exact_at[1], exact_at[2])
			local match = Matcher.find(image, template, options())
			return place(match) .. " " .. (match and match.score == 1 and "exact" or "less")
		end
		helpers.assert_eq(first({ 3, 3 }, { 30, 27 }), "3,3 exact", "the higher one")
		helpers.assert_eq(first({ 3, 5 }, { 30, 5 }), "3,5 exact", "the left one of a row")
		helpers.assert_eq(first({ 33, 3 }, { 5, 27 }), "33,3 exact", "higher though further right")
	end)

	helpers.it("matcher: a template halved three times is found on every pixel phase", function()
		local template = picture(48, 48, texture)
		for _, at in ipairs({ { 12, 6 }, { 14, 13 }, { 15, 15 }, { 6, 12 } }) do
			local image = paste(picture(70, 68, flat), template, at[1], at[2])
			local match = Matcher.find(image, template, options({ coarse_margin = 0, threshold = 1 }))
			helpers.assert_eq(place(match), at[1] .. "," .. at[2], "found where it is")
		end
	end)

	helpers.it("matcher: a prepared template is searched with or without a shared cache", function()
		local template = picture(12, 12, texture)
		local image = paste(picture(40, 30, flat), template, 9, 5)
		local prepared, original = nil, Matcher.find_at_scale
		Matcher.find_at_scale = function(searched, given, ...)
			prepared = given
			return original(searched, given, ...)
		end
		local ok = pcall(Matcher.find, image, template, options())
		Matcher.find_at_scale = original
		helpers.assert_eq(ok, true, "the search ran")
		helpers.assert_eq(place(original(image, prepared, 0.99, options())), "9,5", "with no cache")
		local cache = { variants = {} }
		helpers.assert_eq(place(original(image, prepared, 0.99, options(), cache)), "9,5", "with a cache")
		helpers.assert_eq(place(original(image, prepared, 0.99, options(), cache)), "9,5", "and again with it")
	end)
end

--- A capture and a button of random pixels, the same on every run (Park-Miller).
local function noise_scene(seed)
	local state = seed * 7919 + 13
	local function draw()
		state = (state * 16807) % 2147483647
		return state % 256
	end
	local template = picture(12, 12, draw)
	return picture(18, 16, draw), template
end

local function neighborhood(helpers)
	helpers.it("matcher: only the pixels beside each kept place are refined", function()
		-- One refine slot and a very low threshold: a place two pixels away from
		-- the kept one often scores higher, and is not looked at.
		for _, case in ipairs({ { 3, 0.02, 2, "1,1" }, { 15, 0.02, 2, "none" }, { 19, 0.02, 2, "2,3" },
			{ 21, 0.02, 2, "0,1" } }) do
			local image, template = noise_scene(case[1])
			local match = Matcher.find(image, template,
				options({ threshold = case[2], coarse_margin = case[3], coarse_candidates = 1 }))
			helpers.assert_eq(place(match), case[4], "scene " .. case[1])
		end
	end)
end

-- Sums one thousandth under a half, and exactly on a gray level.
local GRAY_EDGES = {
	{ 101, 102, 109, 102 }, { 101, 109, 187, 116 },
}

local function answers(helpers)
	helpers.it("matcher: gray weighs red, green and blue and rounds to the nearest", function()
		helpers.assert_eq(Matcher.gray(0, 0, 0), 0, "black")
		helpers.assert_eq(Matcher.gray(255, 255, 255), 255, "white")
		helpers.assert_eq(Matcher.gray(0, 255, 0), 150, "green alone")
		for _, case in ipairs(GRAY_EDGES) do
			helpers.assert_eq(Matcher.gray(case[1], case[2], case[3]), case[4],
				"rounding edge " .. case[1] .. "," .. case[2] .. "," .. case[3])
		end
	end)

	helpers.it("matcher: one row is a picture, and eighths and eightfolds resize", function()
		local row = Matcher.from_rows({ { 7, 8, 9 } })
		helpers.assert_eq(row.width .. "x" .. row.height, "3x1", "one row")
		local image = picture(16, 16, texture)
		local eighth = Matcher.scale(image, 0.125)
		helpers.assert_eq(eighth.width .. "x" .. eighth.height, "2x2", "an eighth")
		helpers.assert_eq(table.concat(eighth.pixels, ","),
			table.concat(Matcher.halve(Matcher.halve(Matcher.halve(image))).pixels, ","), "three halvings")
		helpers.assert_eq(Matcher.scale(picture(2, 1, texture), 8).width, 16, "eightfold")
	end)

	helpers.it("matcher: two pixels one gray level apart are not a flat template", function()
		helpers.assert_eq(Matcher.check_template(Matcher.from_rows({ { 5, 6 } })), true, "the faintest detail")
		local match = Matcher.find(Matcher.from_rows({ { 9, 9, 5, 6, 9 } }), Matcher.from_rows({ { 5, 6 } }), options())
		helpers.assert_eq(place(match), "2,0", "and it is found")
	end)

	helpers.it("matcher: a template the coarse pass cannot see is refused with its reason", function()
		-- A 1 px dither averages to one gray once halved, so an exact copy was
		-- silently never found; searching it at full size would break the tick.
		local function dither(side)
			return picture(side, side, function(x, y) return (x + y) % 2 == 0 and 40 or 200 end)
		end
		local large = dither(12)
		local image = paste(picture(30, 20, flat), large, 5, 3)
		local match, reason = Matcher.find(image, large, options())
		helpers.assert_nil(match, "not searched")
		helpers.assert_eq(reason, "template_uniform", "and says why")
		local ok, refusal = Matcher.check_template(large, 6)
		helpers.assert_eq(tostring(ok) .. " " .. tostring(refusal), "false template_uniform", "refused at import")
		local small = dither(8)
		helpers.assert_eq(Matcher.check_template(small, 6), true, "one too small to be halved is accepted")
		helpers.assert_eq(place(Matcher.find(paste(picture(30, 20, flat), small, 5, 3), small, options())), "5,3",
			"and found at full size")
		local _, other = Matcher.find(picture(30, 20, flat), large, options({ scales = { 1, 1.25 } }))
		helpers.assert_nil(other, "a scale that could be searched gives no verdict on the template")
	end)

	helpers.it("matcher: a flat screen scores nothing even under a very low threshold", function()
		local match = Matcher.find(picture(12, 9, flat), picture(4, 4, texture), options({ threshold = 0.001 }))
		helpers.assert_nil(match, "nothing to correlate with")
	end)

	helpers.it("matcher: a click point needs a positive capture scale", function()
		local match = { x = 10, y = 20, width = 5, height = 7 }
		local x, y = Matcher.click_point({ x = 3, y = 4 }, 1, match)
		helpers.assert_eq(x .. "," .. y, "15,27", "the center, in whole points")
		for _, scale in ipairs({ 0, -1, "2" }) do
			local ok, err = pcall(Matcher.click_point, { x = 0, y = 0 }, scale, match)
			helpers.assert_eq(ok, false, "capture scale " .. tostring(scale))
			helpers.assert_true(tostring(err):find("the capture scale is a positive number", 1, true) ~= nil,
				tostring(err))
		end
	end)
end

--- Registers the contract.
--- @param helpers table The suite's test helpers.
function M.register(helpers)
	helpers.describe("auto-click matcher: the refine budget", function() refine_budget(helpers) end)
	helpers.describe("auto-click matcher: the refined pixels", function() neighborhood(helpers) end)
	helpers.describe("auto-click matcher: equal places", function() places(helpers) end)
	helpers.describe("auto-click matcher: small answers", function() answers(helpers) end)
end

return M
