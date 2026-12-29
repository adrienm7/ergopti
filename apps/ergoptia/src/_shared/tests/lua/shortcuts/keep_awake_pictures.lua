--- _shared/tests/lua/shortcuts/keep_awake_pictures.lua

--- ==============================================================================
--- MODULE: Matcher Test Pictures
--- DESCRIPTION:
--- The small grayscale pictures, matcher options and refusal check the two
--- auto-click matcher contracts share.
--- ==============================================================================

local M = {}

--- A picture whose pixel is value(x, y), both 0-based.
--- @param width integer
--- @param height integer
--- @param value function
--- @return table image
function M.picture(width, height, value)
	local pixels = {}
	for y = 0, height - 1 do
		for x = 0, width - 1 do pixels[y * width + x + 1] = value(x, y) end
	end
	return { width = width, height = height, pixels = pixels }
end

--- A textured pattern no two places of which look alike.
function M.texture(x, y) return (x * 37 + y * 59 + x * x * 11 + y * y * 7 + x * y * 5) % 251 end

--- A plain screen.
function M.flat() return 90 end

--- Copies stamp into image with its top-left corner at (x, y).
--- @return table image The changed image.
function M.paste(image, stamp, x, y)
	for row = 0, stamp.height - 1 do
		for col = 0, stamp.width - 1 do
			image.pixels[(y + row) * image.width + x + col + 1] = stamp.pixels[row * stamp.width + col + 1]
		end
	end
	return image
end

--- Matcher options for a strict search at one scale, with some replaced.
function M.options(extra)
	local out = { threshold = 0.99, scales = { 1 }, coarse_min_px = 6, coarse_margin = 0.15, coarse_candidates = 8 }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

--- Asserts that fn raises an error holding fragment.
function M.assert_refuses(helpers, fn, fragment, label)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, label .. " is refused")
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil,
		label .. " says « " .. fragment .. " », got: " .. tostring(err))
end

return M
