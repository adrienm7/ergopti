--- _shared/tests/lua/shortcuts/keep_awake_matcher_contract.lua

--- ==============================================================================
--- MODULE: Auto-Click Matcher Contract
--- DESCRIPTION:
--- What the shared template matcher answers on small pictures built here: the
--- images it refuses and why, the exact pixels of a resize, the score of a
--- match and which position, size and factor win. The corpus replay
--- (tests/lua/auto_click_contract.lua) covers the noisy desktop scenes.
--- ==============================================================================

local M = {}

local Matcher = require("shortcuts.engine.keep_awake.auto_click_matcher")

local KNOWN_SCALES = { 1, 1.25, 1.5, 1.75, 2, 2.5, 3 }

--- A picture whose pixel is value(x, y), both 0-based.
local function picture(width, height, value)
	local pixels = {}
	for y = 0, height - 1 do
		for x = 0, width - 1 do pixels[y * width + x + 1] = value(x, y) end
	end
	return { width = width, height = height, pixels = pixels }
end

--- A textured pattern no two places of which look alike.
local function texture(x, y) return (x * 37 + y * 59 + x * x * 11 + y * y * 7 + x * y * 5) % 251 end

local function flat() return 90 end

--- Copies stamp into image with its top-left corner at (x, y).
local function paste(image, stamp, x, y)
	for row = 0, stamp.height - 1 do
		for col = 0, stamp.width - 1 do
			image.pixels[(y + row) * image.width + x + col + 1] = stamp.pixels[row * stamp.width + col + 1]
		end
	end
	return image
end

local function options(extra)
	local out = { threshold = 0.99, scales = { 1 }, coarse_min_px = 6, coarse_margin = 0.15, coarse_candidates = 8 }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

local function joined(image) return image.width .. "x" .. image.height .. ":" .. table.concat(image.pixels, ",") end

local function assert_refuses(helpers, fn, fragment, label)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, label .. " is refused")
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil,
		label .. " says « " .. fragment .. " », got: " .. tostring(err))
end

--- The correlation of a template with the window at (x, y), from the textbook
--- definition: deviations from each mean.
local function correlation(image, template, x, y)
	local n, mi, mt = #template.pixels, 0, 0
	local window = {}
	for row = 0, template.height - 1 do
		for col = 0, template.width - 1 do
			local value = image.pixels[(y + row) * image.width + x + col + 1]
			window[#window + 1] = value
			mi, mt = mi + value / n, mt + template.pixels[row * template.width + col + 1] / n
		end
	end
	local cross, vi, vt = 0, 0, 0
	for i = 1, n do
		local di, dt = window[i] - mi, template.pixels[i] - mt
		cross, vi, vt = cross + di * dt, vi + di * di, vt + dt * dt
	end
	return cross / math.sqrt(vi * vt)
end

local function refusals(helpers)
	local good = picture(8, 8, texture)
	local function find(image, template, opts)
		return function() Matcher.find(image, template, opts or options()) end
	end

	helpers.it("matcher: a broken picture is refused with its role and what is missing", function()
		assert_refuses(helpers, find(nil, good), "the capture must be an image table", "no capture")
		assert_refuses(helpers, find(good, 5), "the template must be an image table", "a number as template")
		local pixels = { 1, 2 }
		for _, width in ipairs({ 0, 1.5, "2", -2 }) do
			assert_refuses(helpers, find({ width = width, height = 1, pixels = pixels }, good),
				"the capture needs a positive integer width", "width " .. tostring(width))
		end
		for _, height in ipairs({ 0, 1.5, "1", -1 }) do
			assert_refuses(helpers, find({ width = 2, height = height, pixels = pixels }, good),
				"the capture needs a positive integer height", "height " .. tostring(height))
		end
		assert_refuses(helpers, find({ width = 2, height = 2, pixels = pixels }, good),
			"the capture needs width * height pixels", "too few pixels")
		assert_refuses(helpers, find({ width = 1, height = 1, pixels = pixels }, good),
			"the capture needs width * height pixels", "too many pixels")
		assert_refuses(helpers, find({ width = 1, height = 1, pixels = "a" }, good),
			"the capture needs width * height pixels", "pixels that are no list")
		assert_refuses(helpers, function() Matcher.check_template({ width = 2, height = 1, pixels = {} }) end,
			"the template needs width * height pixels", "an imported template")
		helpers.assert_eq(Matcher.check_template(picture(2, 1, texture)), true, "two pixels wide, one high")
		helpers.assert_eq(Matcher.check_template(picture(1, 2, texture)), true, "one pixel wide, two high")
	end)

	helpers.it("matcher: each option outside its range is refused by name", function()
		assert_refuses(helpers, function() Matcher.find(good, good, 3) end, "the matcher needs its options", "no options")
		for _, threshold in ipairs({ 0, 1.01, "1", -0.5 }) do
			assert_refuses(helpers, find(good, good, options({ threshold = threshold })),
				"the threshold is a number in ]0, 1]", "threshold " .. tostring(threshold))
		end
		for _, scales in ipairs({ {}, 1 }) do
			assert_refuses(helpers, find(good, good, options({ scales = scales })),
				"the matcher needs at least one scale", "scales " .. type(scales))
		end
		for _, side in ipairs({ 1, "6" }) do
			assert_refuses(helpers, find(good, good, options({ coarse_min_px = side })),
				"coarse_min_px is at least 2", "coarse_min_px " .. tostring(side))
		end
		for _, margin in ipairs({ -0.1, "0" }) do
			assert_refuses(helpers, find(good, good, options({ coarse_margin = margin })),
				"coarse_margin is not negative", "coarse_margin " .. tostring(margin))
		end
		for _, count in ipairs({ 0, "8" }) do
			assert_refuses(helpers, find(good, good, options({ coarse_candidates = count })),
				"coarse_candidates is at least 1", "coarse_candidates " .. tostring(count))
		end
		local edge = options({ threshold = 1, coarse_min_px = 2, coarse_margin = 0, coarse_candidates = 1 })
		helpers.assert_eq(Matcher.find(good, good, edge).x, 0, "every bound itself is accepted")
	end)

	helpers.it("matcher: rows of different lengths and empty pictures are refused", function()
		assert_refuses(helpers, function() Matcher.from_rows({}) end, "an image needs at least one row", "no row")
		assert_refuses(helpers, function() Matcher.from_rows("12") end, "an image needs at least one row", "a string")
		assert_refuses(helpers, function() Matcher.from_rows({ { 1, 2 }, { 3 } }) end,
			"every row of an image has the same width", "a short row")
		helpers.assert_eq(joined(Matcher.from_rows({ { 1, 2 }, { 3, 4 }, { 5, 6 } })), "2x3:1,2,3,4,5,6", "row-major")
	end)
end

local function resizes(helpers)
	local grid = picture(5, 5, function(x, y) return x * x * 3 + y * 17 + x * y end)

	helpers.it("matcher: halving averages each 2x2 block from its phase", function()
		local function expected(ox, oy)
			local out = {}
			for y = 0, 1 do
				for x = 0, 1 do
					local total = 0
					for _, d in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
						total = total + grid.pixels[(2 * y + oy + d[2]) * 5 + 2 * x + ox + d[1] + 1]
					end
					out[#out + 1] = math.floor((total + 2) / 4)
				end
			end
			return "2x2:" .. table.concat(out, ",")
		end
		helpers.assert_eq(joined(Matcher.halve(grid)), expected(0, 0), "no phase")
		for _, phase in ipairs({ { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
			helpers.assert_eq(joined(Matcher.halve(grid, phase[1], phase[2])), expected(phase[1], phase[2]),
				"phase " .. phase[1] .. "," .. phase[2])
		end
		helpers.assert_eq(joined(Matcher.halve(picture(2, 2, function(x, y) return x + 2 * y end))), "1x1:2",
			"the smallest picture that halves, rounded to nearest")
	end)

	helpers.it("matcher: a picture too small to halve or shrink is refused", function()
		for _, size in ipairs({ { 1, 4 }, { 4, 1 }, { 1, 1 } }) do
			local thin = picture(size[1], size[2], texture)
			assert_refuses(helpers, function() Matcher.halve(thin) end, "an image this small cannot be halved",
				"halving " .. size[1] .. "x" .. size[2])
			assert_refuses(helpers, function() Matcher.resize(thin, 1, 2) end, "an image this small cannot be resized",
				"resizing " .. size[1] .. "x" .. size[2])
		end
		helpers.assert_eq(Matcher.resize(picture(2, 2, texture), 1, 2).width, 1, "one pixel is a picture")
	end)

	helpers.it("matcher: resizing by p/q is the rounded mean of the enlarged cells", function()
		local image = picture(6, 4, texture)
		for _, ratio in ipairs({ { 5, 4 }, { 3, 2 }, { 3, 4 }, { 1, 3 }, { 7, 5 } }) do
			local p, q = ratio[1], ratio[2]
			local w, h = math.floor(6 * p / q), math.floor(4 * p / q)
			local expected = {}
			for y = 0, h - 1 do
				for x = 0, w - 1 do
					local total = 0
					for j = y * q, y * q + q - 1 do
						for i = x * q, x * q + q - 1 do
							total = total + image.pixels[math.floor(j / p) * 6 + math.floor(i / p) + 1]
						end
					end
					expected[#expected + 1] = math.floor((total + math.floor(q * q / 2)) / (q * q))
				end
			end
			helpers.assert_eq(joined(Matcher.resize(image, p, q)), w .. "x" .. h .. ":" .. table.concat(expected, ","),
				p .. "/" .. q)
		end
	end)

	helpers.it("matcher: a factor resizes by repeated doubling or halving, or by its exact ratio", function()
		local image = picture(16, 8, texture)
		helpers.assert_eq(joined(Matcher.scale(image, 1)), joined(image), "one changes nothing")
		helpers.assert_eq(joined(Matcher.scale(image, 4)), joined(Matcher.double(Matcher.double(image))), "four")
		helpers.assert_eq(joined(Matcher.scale(image, 0.25)), joined(Matcher.halve(Matcher.halve(image))), "a quarter")
		helpers.assert_eq(joined(Matcher.scale(image, 1.25)), joined(Matcher.resize(image, 5, 4)), "125 %")
		helpers.assert_eq(joined(Matcher.scale(image, 1.5)), joined(Matcher.resize(image, 3, 2)), "150 %")
		helpers.assert_eq(joined(Matcher.scale(image, 1.2, KNOWN_SCALES)), joined(Matcher.resize(image, 6, 5)),
			"the ratio of two known scales")
		for _, factor in ipairs({ 0, -1, "2" }) do
			assert_refuses(helpers, function() Matcher.scale(image, factor) end,
				"a scale factor must be a positive number", "factor " .. tostring(factor))
		end
		assert_refuses(helpers, function() Matcher.scale(image, 1.3, KNOWN_SCALES) end,
			"a scale factor must be a power of two or a ratio of known display scales", "an unknown ratio")
	end)

	helpers.it("matcher: only two registered display scales give a ratio", function()
		local function ratio(capture, display, known)
			local p, q = Matcher.ratio(capture, display, known)
			return tostring(p) .. "/" .. tostring(q)
		end
		local refused = "nil/scale_unknown"
		helpers.assert_eq(ratio(1, 2, KNOWN_SCALES), "2/1", "a 1x capture on a 2x screen")
		helpers.assert_eq(ratio(1.5, 1.25, KNOWN_SCALES), "5/6", "reduced")
		helpers.assert_eq(ratio(1.2500000001, 1, KNOWN_SCALES), "4/5", "a float rounding error is still 125 %")
		helpers.assert_eq(ratio(1.250001, 1, KNOWN_SCALES), refused, "not a whole percent")
		helpers.assert_eq(ratio(1, 2, nil), refused, "no registry")
		helpers.assert_eq(ratio(1, 4, KNOWN_SCALES), refused, "an unregistered screen")
		helpers.assert_eq(ratio(4, 1, KNOWN_SCALES), refused, "an unregistered capture")
		helpers.assert_eq(ratio(1000, 1000, { 1000 }), "1/1", "the largest scale read")
		helpers.assert_eq(ratio(1001, 1001, { 1001 }), refused, "past it")
		for _, scale in ipairs({ 0, -1, "1", 0 / 0, math.huge }) do
			local ok, p, q = pcall(Matcher.ratio, scale, scale, { scale })
			helpers.assert_eq(ok, true, "scale " .. tostring(scale) .. " is answered, not raised")
			helpers.assert_eq(tostring(p) .. "/" .. tostring(q), refused, "scale " .. tostring(scale))
		end
	end)
end

local function scores(helpers)
	helpers.it("matcher: the score is the zero-mean normalized correlation, wherever the best lies", function()
		local template = picture(4, 3, function(x, y) return (x * 71 + y * 113 + x * y * 29) % 256 end)
		for _, at in ipairs({ { 0, 0 }, { 3, 2 }, { 0, 2 }, { 3, 0 } }) do
			local noisy = picture(4, 3, function(x, y)
				return math.min(255, template.pixels[y * 4 + x + 1] + (x * 7 + y * 13) % 23)
			end)
			local image = paste(picture(7, 5, flat), noisy, at[1], at[2])
			local match = Matcher.find(image, template, options({ threshold = 0.9 }))
			local label = "at " .. at[1] .. "," .. at[2]
			helpers.assert_eq(match.x .. "," .. match.y, at[1] .. "," .. at[2], label .. " position")
			helpers.assert_eq(match.width .. "x" .. match.height, "4x3", label .. " size")
			local want = correlation(image, template, at[1], at[2])
			helpers.assert_true(want < 0.9999, label .. " is not a perfect copy")
			helpers.assert_true(math.abs(match.score - want) < 1e-9, label .. " score " .. match.score .. " want " .. want)
		end
	end)

	helpers.it("matcher: a perfect copy reaches a threshold of one, at full size or through the coarse pass", function()
		for _, side in ipairs({ 6, 16 }) do
			local template = picture(side, side, texture)
			local image = paste(picture(40, 30, flat), template, 13, 7)
			local match = Matcher.find(image, template, options({ threshold = 1, coarse_margin = 0 }))
			helpers.assert_not_nil(match, side .. " px found")
			helpers.assert_eq(match.x .. "," .. match.y, "13,7", side .. " px")
			helpers.assert_eq(match.score, 1, side .. " px score")
		end
	end)

	helpers.it("matcher: a flat area of the screen matches nothing", function()
		local template = picture(6, 6, texture)
		local match, reason = Matcher.find(picture(20, 12, flat), template, options({ threshold = 0.5 }))
		helpers.assert_nil(match, "no match")
		helpers.assert_nil(reason, "and nothing wrong with the template")
	end)

	helpers.it("matcher: ties keep the smallest y, then the smallest x", function()
		for _, side in ipairs({ 6, 14 }) do
			local template = picture(side, side, texture)
			local function first(places)
				local image = picture(64, 48, flat)
				for _, at in ipairs(places) do paste(image, template, at[1], at[2]) end
				local match = Matcher.find(image, template, options())
				return match.x .. "," .. match.y
			end
			helpers.assert_eq(first({ { 30, 3 }, { 3, 20 } }), "30,3", side .. " px: the higher copy")
			helpers.assert_eq(first({ { 3, 20 }, { 30, 3 } }), "30,3", side .. " px: whatever the order drawn")
			helpers.assert_eq(first({ { 33, 5 }, { 2, 5 } }), "2,5", side .. " px: the left one of a row")
			helpers.assert_eq(first({ { 40, 2 }, { 21, 11 }, { 2, 25 } }), "40,2", side .. " px: of three")
		end
	end)

	helpers.it("matcher: a large template is found at every pixel phase and as large as the capture", function()
		local template = picture(26, 26, texture)
		for _, at in ipairs({ { 8, 4 }, { 9, 4 }, { 8, 5 }, { 11, 7 }, { 14, 10 } }) do
			local image = paste(picture(40, 36, flat), template, at[1], at[2])
			local match = Matcher.find(image, template, options({ coarse_margin = 0, threshold = 1 }))
			helpers.assert_eq(match and (match.x .. "," .. match.y), at[1] .. "," .. at[2], "found where it is")
		end
		local whole = Matcher.find(template, template, options({ threshold = 1 }))
		helpers.assert_eq(whole and (whole.x .. "," .. whole.y), "0,0", "the capture itself")
	end)
end

local function factors(helpers)
	helpers.it("matcher: the first factor of a tie wins, a better later one replaces it", function()
		local template = picture(4, 4, texture)
		local image = paste(paste(picture(24, 12, flat), template, 1, 1), Matcher.double(template), 12, 2)
		local function scale_of(scales)
			local match = Matcher.find(image, template, options({ scales = scales }))
			return match.scale .. " at " .. match.x .. "," .. match.y .. " " .. match.width
		end
		helpers.assert_eq(scale_of({ 1, 2 }), "1 at 1,1 4", "both perfect: the first listed")
		helpers.assert_eq(scale_of({ 2, 1 }), "2 at 12,2 8", "the other order")
		local only_double = paste(picture(24, 12, flat), Matcher.double(template), 12, 2)
		local match = Matcher.find(only_double, template, options({ scales = { 1, 2 }, threshold = 0.2 }))
		helpers.assert_eq(match.scale, 2, "the better score wins over the first")
	end)

	helpers.it("matcher: a factor that cannot be applied or does not fit is skipped", function()
		local template = picture(8, 8, texture)
		local image = paste(picture(12, 10, flat), template, 2, 1)
		local match = Matcher.find(image, template, options({ scales = { 1.3, 0.01, 4, 1 } }))
		helpers.assert_eq(match and (match.x .. "," .. match.y .. " " .. match.scale), "2,1 1", "the factor that works")
		-- A flat template larger than the capture in one direction is not even looked at.
		for _, size in ipairs({ { 30, 4 }, { 4, 30 } }) do
			local none, reason = Matcher.find(image, picture(size[1], size[2], flat), options())
			helpers.assert_nil(none, "too large: no match")
			helpers.assert_nil(reason, "too large " .. size[1] .. "x" .. size[2] .. ": no verdict on its pixels")
		end
		local none, reason = Matcher.find(image, picture(3, 3, flat), options())
		helpers.assert_nil(none, "a flat color matches nothing")
		helpers.assert_eq(reason, "template_uniform", "and says why")
	end)

	helpers.it("matcher: a known capture scale is matched at the exact ratio", function()
		local template = picture(8, 8, texture)
		local function known(capture, display, stamp)
			local image = paste(picture(30, 24, flat), stamp, 3, 2)
			local match = Matcher.find(image, template, options({ threshold = 1, scales = { 1 },
				capture_scale = capture, display_scale = display, display_scales = KNOWN_SCALES }))
			return match and (string.format("%g", match.scale) .. " " .. match.width .. " " .. match.x .. "," .. match.y)
		end
		helpers.assert_eq(known(1, 2, Matcher.double(template)), "2 16 3,2", "twice the size")
		helpers.assert_eq(known(1.25, 1.75, Matcher.resize(template, 7, 5)), "1.4 11 3,2", "7/5")
		helpers.assert_eq(known(1.5, 1.5, template), "1 8 3,2", "the same scale")
		helpers.assert_eq(known(2, 1, Matcher.halve(template)), "0.5 4 3,2", "half")
	end)

	helpers.it("matcher: a quarter ratio is one rounded mean, not two halvings", function()
		local template = picture(32, 32, function(x, y) return texture(x, y) end)
		local stamp = Matcher.resize(template, 1, 4)
		helpers.assert_true(joined(stamp) ~= joined(Matcher.halve(Matcher.halve(template))), "the two differ")
		local image = paste(picture(20, 16, flat), stamp, 5, 4)
		local match = Matcher.find(image, template, options({ threshold = 1,
			capture_scale = 4, display_scale = 1, display_scales = { 1, 4 } }))
		helpers.assert_eq(match and (match.x .. "," .. match.y .. " " .. match.scale), "5,4 0.25", "found exactly")
	end)
end

--- Registers the contract.
--- @param helpers table The suite's test helpers.
function M.register(helpers)
	helpers.describe("auto-click matcher: what it refuses", function() refusals(helpers) end)
	helpers.describe("auto-click matcher: resizing", function() resizes(helpers) end)
	helpers.describe("auto-click matcher: the best match", function() scores(helpers) end)
	helpers.describe("auto-click matcher: scales", function() factors(helpers) end)
end

return M
