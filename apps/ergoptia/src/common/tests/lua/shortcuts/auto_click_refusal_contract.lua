--- common/tests/lua/shortcuts/auto_click_refusal_contract.lua

--- ==============================================================================
--- MODULE: Auto-Click Refusal Contract
--- DESCRIPTION:
--- Replays auto_click_refusal_vectors.json through the shared matcher: the
--- display scales and factors no search can use, with the reason it answers,
--- and the factors it skips before their copy costs memory. The Windows twin
--- and the C# port replay the same file.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Matcher = require("shortcuts.engine.keep_awake.auto_click_matcher")

--- The base options with those a vector replaces.
local function with_options(base, replaced)
	local out = {}
	for key, value in pairs(base) do out[key] = value end
	for key, value in pairs(replaced) do out[key] = value end
	return out
end

--- Registers the refusals on one driver's suite.
--- @param helpers table The driver's test helpers.
--- @param driver string Its name, for the suite's title.
--- @param corpus table The decoded cases.
function M.register(helpers, driver, corpus)
	helpers.describe("auto-click matcher refusals: " .. driver, function()
		local image, template = Matcher.from_rows(corpus.image), Matcher.from_rows(corpus.template)

		--- Searches with a vector's options over the base ones, and tells the
		--- widest picture a resize was asked for on the way.
		local function search(vector)
			local widest, double, resize = 0, Matcher.double, Matcher.resize
			local function asked(width)
				widest = math.max(widest, width)
				assert(width <= image.width, "a resize larger than the capture is not made here")
			end
			Matcher.double = function(source) asked(2 * source.width); return double(source) end
			Matcher.resize = function(source, p, q) asked(source.width * p / q); return resize(source, p, q) end
			local ok, match, reason = pcall(Matcher.find, image, template, with_options(corpus.options, vector.options))
			Matcher.double, Matcher.resize = double, resize
			assert(ok, match)
			return match, reason, widest
		end

		for _, vector in ipairs(corpus.ratio_vectors) do
			helpers.it("ratio " .. vector.id, function()
				local p, q = Matcher.ratio(vector.capture_scale, vector.display_scale, vector.known)
				if Json.is_null(vector.expect) then
					helpers.assert_nil(p, vector.id .. " has no ratio")
					helpers.assert_eq(q, "scale_unknown", vector.id .. " reason")
				else
					helpers.assert_eq(p, vector.expect[1], vector.id .. " p")
					helpers.assert_eq(q, vector.expect[2], vector.id .. " q")
				end
			end)
		end

		for _, vector in ipairs(corpus.option_vectors) do
			helpers.it("options " .. vector.id, function()
				local match, reason = search(vector)
				if Json.is_null(vector.reason) then
					helpers.assert_nil(reason, vector.id .. " is accepted")
					helpers.assert_eq(match and match.scale, 2, vector.id .. " finds the doubled copy")
				else
					helpers.assert_nil(match, vector.id .. " finds nothing")
					helpers.assert_eq(reason, vector.reason, vector.id .. " reason")
				end
			end)
		end

		for _, vector in ipairs(corpus.size_vectors) do
			helpers.it("size " .. vector.id, function()
				local match, reason, widest = search(vector)
				helpers.assert_nil(reason, vector.id .. " refuses nothing")
				helpers.assert_true(widest <= image.width, vector.id .. " resizes nothing larger than the capture")
				if Json.is_null(vector.expect) then
					helpers.assert_nil(match, vector.id .. " finds nothing")
				else
					for _, key in ipairs({ "x", "y", "width", "height", "scale" }) do
						helpers.assert_eq(match[key], vector.expect[key], vector.id .. " " .. key)
					end
				end
			end)
		end
	end)
end

return M
