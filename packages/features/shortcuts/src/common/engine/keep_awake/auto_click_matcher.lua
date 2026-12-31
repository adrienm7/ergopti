--- common/shortcuts/engine/keep_awake/auto_click_matcher.lua

--- ==============================================================================
--- MODULE: Auto-Click Template Matcher — Shared Lua Implementation
--- DESCRIPTION:
--- Finds a library image (a button the user captured or imported) inside a
--- capture of the foreground window, for the auto-clicker of the anti-sleep
--- mode (Ctrl+M, sg_actions.activity_simulation). The macOS and Linux drivers
--- match through this module; the Windows driver runs a twin pinned by the same
--- corpus.
---
--- FEATURES & RATIONALE:
--- 1. Deterministic: zero-mean normalised cross-correlation on grayscale
---    pixels, computed from integer sums, so every driver scores a window the
---    same way and a tolerance means the same on each OS. Ties keep the first
---    position in row-major order (smallest y, then smallest x).
--- 2. Multi-scale: a button captured on a Retina or HiDPI screen is twice the
---    size of the same button on a 1x screen, so each template is also tried
---    at half and double size, and at 1.25 and 1.5 for the 125 % and 150 %
---    display scales (power-of-two factors, 5/4 and 3/2 only: every resize is a
---    rounded mean of exact integer sums).
--- 3. Coarse to fine: the template is halved while it stays large enough to
---    carry detail, the window is halved as often at every pixel phase (so the
---    halved template lines up exactly with one of them wherever the button
---    lies), every position of those small images is scored, and only the
---    strongest candidates within a margin of the tolerance are refined at full
---    size. Each level divides the work of a 700 ms tick by four.
--- 4. A uniform template (a flat colour) matches everything and is refused
---    with a reason: the library import rejects it. So is a template the coarse
---    pass sees as uniform (a 1 px dither averages to one gray once halved):
---    a full-size search of it would not fit a tick.
---
--- 5. Lua 5.1 syntax: LuaJIT (Linux) has no integer division operator, so
---    every rounding is math.floor of an exact quotient.
---
--- Pinned by common/tests/corpus/keep_awake/auto_click_match_vectors.json and,
--- for what it refuses, auto_click_refusal_vectors.json.
--- ==============================================================================

local M = {}




-- =============================================
-- =============================================
-- ======= 1/ Images ===========================
-- =============================================
-- =============================================

--- The luminance of one pixel, in integers so every driver rounds alike
--- (ITU-R BT.601 weights, the ones every OS screenshot tool uses for gray).
--- @param r integer Red, 0 to 255.
--- @param g integer Green, 0 to 255.
--- @param b integer Blue, 0 to 255.
--- @return integer gray 0 to 255.
function M.gray(r, g, b)
	return math.floor((r * 299 + g * 587 + b * 114 + 500) / 1000)
end

--- Validates a grayscale image: { width, height, pixels } with pixels a
--- row-major array of width * height integers from 0 to 255, index 1 at the
--- top-left corner.
--- @param image table The image.
--- @param what string Its role, for the error message.
local function check_image(image, what)
	assert(type(image) == "table", what .. " must be an image table")
	local w, h = image.width, image.height
	assert(type(w) == "number" and w >= 1 and w % 1 == 0, what .. " needs a positive integer width")
	assert(type(h) == "number" and h >= 1 and h % 1 == 0, what .. " needs a positive integer height")
	assert(type(image.pixels) == "table" and #image.pixels == w * h,
		what .. " needs width * height pixels")
end

--- Builds a grayscale image from rows of RGB or gray values.
--- @param rows table Rows top to bottom; each row is an array of gray integers.
--- @return table image
function M.from_rows(rows)
	assert(type(rows) == "table" and #rows >= 1, "an image needs at least one row")
	local width = #rows[1]
	local pixels, n = {}, 0
	for y = 1, #rows do
		assert(#rows[y] == width, "every row of an image has the same width")
		for x = 1, width do
			n = n + 1
			pixels[n] = rows[y][x]
		end
	end
	return { width = width, height = #rows, pixels = pixels }
end

--- Halves an image with a 2x2 box average, rounded to nearest, starting at
--- a phase of 0 or 1 pixel on each axis; a column or row left over is dropped.
--- @param image table
--- @param ox integer|nil Horizontal phase, 0 by default.
--- @param oy integer|nil Vertical phase, 0 by default.
--- @return table image
function M.halve(image, ox, oy)
	ox, oy = ox or 0, oy or 0
	local w = math.floor((image.width - ox) / 2)
	local h = math.floor((image.height - oy) / 2)
	assert(w >= 1 and h >= 1, "an image this small cannot be halved")
	local sw, src = image.width, image.pixels
	local pixels, n = {}, 0
	for y = 0, h - 1 do
		local row_a = (2 * y + oy) * sw + ox
		local row_b = row_a + sw
		for x = 0, w - 1 do
			local c = 2 * x + 1
			n = n + 1
			pixels[n] = math.floor((src[row_a + c] + src[row_a + c + 1] + src[row_b + c] + src[row_b + c + 1] + 2) / 4)
		end
	end
	return { width = w, height = h, pixels = pixels }
end

--- Doubles an image by copying each pixel into a 2x2 block.
--- @param image table
--- @return table image
function M.double(image)
	local sw, sh, src = image.width, image.height, image.pixels
	local w = sw * 2
	local pixels = {}
	for y = 0, sh - 1 do
		for x = 0, sw - 1 do
			local value = src[y * sw + x + 1]
			local top = (2 * y) * w + 2 * x + 1
			pixels[top], pixels[top + 1] = value, value
			pixels[top + w], pixels[top + w + 1] = value, value
		end
	end
	return { width = w, height = sh * 2, pixels = pixels }
end

--- The two fractional factors of the fixed fallback list: 1.25 is 5/4 and 1.5
--- is 3/2 (a 125 % or 150 % screen against a 100 % one).
local FRACTIONS = { [1.25] = { 5, 4 }, [1.5] = { 3, 2 } }

--- Resizes an image by the ratio p/q: the output is floor(w * p / q) by
--- floor(h * p / q) and each pixel is the rounded mean of the q x q cells of
--- the image enlarged p times by pixel copy (integer sum plus floor(q * q / 2),
--- floor-divided by q * q). For p = 1, q = 2 it is the 2x2 box average of
--- halve, and for p = 2, q = 1 the pixel copy of double, byte for byte.
--- @param image table
--- @param p integer Numerator of the factor.
--- @param q integer Denominator of the factor.
--- @return table image
function M.resize(image, p, q)
	local sw, src = image.width, image.pixels
	local w = math.floor(image.width * p / q)
	local h = math.floor(image.height * p / q)
	assert(w >= 1 and h >= 1, "an image this small cannot be resized")
	local area, half = q * q, math.floor(q * q / 2)
	local pixels, n = {}, 0
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local total = 0
			for j = 0, q - 1 do
				local row = math.floor((y * q + j) / p) * sw + 1
				for i = 0, q - 1 do
					total = total + src[row + math.floor((x * q + i) / p)]
				end
			end
			n = n + 1
			pixels[n] = math.floor((total + half) / area)
		end
	end
	return { width = w, height = h, pixels = pixels }
end

--- Whether a factor is a power of two (0.25, 0.5, 1, 2, 4, ...).
local function power_of_two(factor)
	local f = factor
	while f > 1 do f = f / 2 end
	while f < 1 do f = f * 2 end
	return f == 1
end

--- A display scale in whole percent, or nil when it is not a multiple of 1 %
--- from 1 % up: a scale that rounds to 0 % would divide the ratio by zero (a float written by hand or read from a system file keeps a rounding error
--- below 1e-6, so the comparison is exact in integers).
local function percent_of(scale)
	if type(scale) ~= "number" or scale ~= scale or scale <= 0 or scale > 1000 then return nil end
	local percent = math.floor(scale * 100 + 0.5)
	if percent < 1 or math.abs(scale * 100 - percent) > 1e-6 then return nil end
	return percent
end

local function gcd(a, b)
	while b ~= 0 do a, b = b, a % b end
	return a
end

--- The exact resize ratio that turns an image captured at one display scale
--- into its size at another: display / capture, as a reduced fraction p/q.
--- Both scales must be known display scales (the `display_scales` registry of
--- auto_click_defaults.json), so every ratio is one of the finitely many the
--- integer resize rule is pinned for; any other scale is refused and the
--- caller falls back to the fixed factors.
--- @param capture_scale number The display scale in effect when the image was captured.
--- @param display_scale number The display scale of the screen it is matched on.
--- @param known table The known display scales.
--- @return integer|nil p, integer|string q The fraction, or nil and "scale_unknown" when a scale is not known.
function M.ratio(capture_scale, display_scale, known)
	local capture, display = percent_of(capture_scale), percent_of(display_scale)
	local hit_capture, hit_display = false, false
	for _, scale in ipairs(known or {}) do
		local percent = percent_of(scale)
		hit_capture = hit_capture or percent == capture
		hit_display = hit_display or percent == display
	end
	if not (capture and display and hit_capture and hit_display) then return nil, "scale_unknown" end
	local divisor = gcd(display, capture)
	return math.floor(display / divisor), math.floor(capture / divisor)
end

--- The fraction p/q of a factor that is the ratio of two known display scales
--- (1.2 is 6/5, 1.75 is 7/4, 0.8333 is 5/6).
--- @param factor number
--- @param known table|nil The known display scales.
--- @return table|nil fraction { p, q }
local function fraction_of(factor, known)
	for _, capture in ipairs(known or {}) do
		for _, display in ipairs(known) do
			local p, q = M.ratio(capture, display, known)
			if p ~= q and math.abs(factor * q - p) < 1e-9 then return { p, q } end
		end
	end
	return nil
end

--- Resizes an image by a supported factor: a power of two (a box average
--- halves, a pixel copy doubles), 1.25, 1.5, or the ratio of two known display
--- scales. Any other factor is refused.
--- @param image table
--- @param factor number 0.5, 1, 2 (any power of two), 1.25, 1.5 or a ratio of known display scales.
--- @param known table|nil The known display scales (auto_click_defaults.json display_scales).
--- @return table image
function M.scale(image, factor, known)
	assert(type(factor) == "number" and factor > 0, "a scale factor must be a positive number")
	local fraction = FRACTIONS[factor]
	if not fraction and not power_of_two(factor) then fraction = fraction_of(factor, known) end
	if fraction then return M.resize(image, fraction[1], fraction[2]) end
	assert(power_of_two(factor), "a scale factor must be a power of two or a ratio of known display scales")
	local out = image
	local f = factor
	while f > 1 do out = M.double(out); f = f / 2 end
	while f < 1 do out = M.halve(out); f = f * 2 end
	return out
end




-- =============================================
-- =============================================
-- ======= 2/ Correlation ======================
-- =============================================
-- =============================================

--- Summed-area tables of the pixels and of their squares, one row and one
--- column of zeros ahead so a window sum needs no edge case.
--- @param image table
--- @return table sum, table squares
local function integrals(image)
	local w, h, src = image.width, image.height, image.pixels
	local stride = w + 1
	local sum, sq = {}, {}
	for i = 1, stride do sum[i], sq[i] = 0, 0 end
	for y = 1, h do
		local row_sum, row_sq = 0, 0
		sum[y * stride + 1], sq[y * stride + 1] = 0, 0
		for x = 1, w do
			local v = src[(y - 1) * w + x]
			row_sum = row_sum + v
			row_sq = row_sq + v * v
			local at = y * stride + x + 1
			sum[at] = sum[at - stride] + row_sum
			sq[at] = sq[at - stride] + row_sq
		end
	end
	return sum, sq
end

--- The sum of a window from a summed-area table.
local function window_sum(table_, stride, x, y, w, h)
	local top, bottom = y * stride, (y + h) * stride
	return table_[bottom + x + w + 1] - table_[top + x + w + 1] - table_[bottom + x + 1] + table_[top + x + 1]
end

--- Precomputes what a template contributes to every score.
--- @param template table
--- @return table|nil prepared, string|nil reason "template_uniform" for a flat template.
local function prepare(template)
	local n, s, ss = template.width * template.height, 0, 0
	for i = 1, n do
		local v = template.pixels[i]
		s = s + v
		ss = ss + v * v
	end
	local variance = n * ss - s * s
	if variance <= 0 then return nil, "template_uniform" end
	return { image = template, n = n, sum = s, variance = variance }
end

--- The template as the coarse pass sees it: halved while it keeps its least
--- side, with the levels and the total factor of that halving.
local function coarse_of(template, coarse_min_px)
	local small, levels, factor = template, 0, 1
	while math.floor(math.min(small.width, small.height) / 2) >= coarse_min_px do
		small = M.halve(small)
		levels, factor = levels + 1, factor * 2
	end
	return small, levels, factor
end

--- The normalised cross-correlation of the template at one window position.
--- Integer sums until the square root, then floats: Lua 5.4 would wrap the
--- product of two variances as integers.
local function score_at(image, sum, sq, stride, prepared, x, y)
	local t = prepared.image
	local tw, th, tp, ip, iw = t.width, t.height, t.pixels, image.pixels, image.width
	local cross = 0
	for row = 0, th - 1 do
		local base_i = (y + row) * iw + x
		local base_t = row * tw
		for col = 1, tw do
			cross = cross + ip[base_i + col] * tp[base_t + col]
		end
	end
	local n = prepared.n
	local si = window_sum(sum, stride, x, y, tw, th)
	local window_variance = n * window_sum(sq, stride, x, y, tw, th) - si * si
	if window_variance <= 0 then return 0 end
	local numerator = n * cross - si * prepared.sum
	return numerator / math.sqrt((window_variance * 1.0) * prepared.variance)
end

--- Scores every position of a region and keeps the ones at or above a floor.
local function scan(image, prepared, x0, y0, x1, y1, floor_score)
	local sum, sq = integrals(image)
	local stride = image.width + 1
	local found = {}
	for y = y0, y1 do
		for x = x0, x1 do
			local score = score_at(image, sum, sq, stride, prepared, x, y)
			if score >= floor_score then found[#found + 1] = { x = x, y = y, score = score } end
		end
	end
	return found
end




-- =============================================
-- =============================================
-- ======= 3/ Public API =======================
-- =============================================
-- =============================================

--- Why the scales of a search cannot be used: a factor that is not above zero,
--- none at all, or a known display scale that is no whole percent.
--- @param options table The matcher options.
--- @return string|nil reason "invalid_request", as the macOS and Windows workers answer.
local function scales_refusal(options)
	local scales, known = options.scales, options.display_scales
	if type(scales) ~= "table" or #scales == 0 then return "invalid_request" end
	for _, factor in ipairs(scales) do
		if not (type(factor) == "number" and factor > 0) then return "invalid_request" end
	end
	if known == nil then return nil end
	if type(known) ~= "table" then return "invalid_request" end
	for _, scale in ipairs(known) do
		if not percent_of(scale) then return "invalid_request" end
	end
	return nil
end

--- Whether a template resized by a factor fits in an image, told without
--- resizing it: a huge factor would take the memory of the resized copy first.
local function fits(template, factor, image)
	return template.width * factor < image.width + 1 and template.height * factor < image.height + 1
end

--- Finds the best match of one template in an image, across scales.
--- @param image table Grayscale capture of the window.
--- @param template table Grayscale library image.
--- @param options table {
---   threshold         number  least score of a match, 0 to 1;
---   scales            table   factors tried on the template, in order
---                     (powers of two, 1.25, 1.5);
---   coarse_min_px     integer least side of the halved template in the coarse pass;
---   coarse_margin     number  how far under the threshold a coarse candidate may score;
---   coarse_candidates integer most coarse candidates refined at full size }
--- @return table|nil match { x, y, width, height, score, scale } in image pixels,
---   0-based top-left corner; nil when no position reaches the threshold.
--- @return string|nil reason "template_uniform" when the template cannot match,
---   "invalid_request" when the scales of the options cannot be used.
function M.find(image, template, options)
	check_image(image, "the capture")
	check_image(template, "the template")
	assert(type(options) == "table", "the matcher needs its options")
	local threshold = options.threshold
	assert(type(threshold) == "number" and threshold > 0 and threshold <= 1, "the threshold is a number in ]0, 1]")
	assert(type(options.coarse_min_px) == "number" and options.coarse_min_px >= 2, "coarse_min_px is at least 2")
	assert(type(options.coarse_margin) == "number" and options.coarse_margin >= 0, "coarse_margin is not negative")
	assert(type(options.coarse_candidates) == "number" and options.coarse_candidates >= 1,
		"coarse_candidates is at least 1")
	local refusal = scales_refusal(options)
	if refusal then return nil, refusal end

	-- The window's sums and halvings serve every scale of the template.
	local cache = { variants = {} }
	local best, uniform = nil, false
	-- A scale the coarse pass cannot see only condemns the template when no
	-- other scale could be searched.
	local blind, searched = false, false
	-- A template whose capture scale is known is tried at its one exact ratio
	-- (most ticks find nothing, so the five fixed factors would cost five
	-- passes on every miss); an unknown one at each fixed factor, best score wins.
	local attempts = {}
	if options.capture_scale ~= nil and options.display_scale ~= nil then
		local p, q = M.ratio(options.capture_scale, options.display_scale, options.display_scales)
		if p then attempts[1] = { factor = p / q, p = p, q = q } end
	end
	if #attempts == 0 then
		for _, factor in ipairs(options.scales) do attempts[#attempts + 1] = { factor = factor } end
	end
	for _, attempt in ipairs(attempts) do
		local scaled_ok, scaled = pcall(function()
			assert(fits(template, attempt.factor, image), "the resized template is larger than the capture")
			if not attempt.p then return M.scale(template, attempt.factor, options.display_scales) end
			if attempt.p == attempt.q then return template end
			return M.resize(template, attempt.p, attempt.q)
		end)
		if scaled_ok and scaled.width <= image.width and scaled.height <= image.height then
			local prepared, reason = prepare(scaled)
			if not prepared then
				uniform = uniform or reason == "template_uniform"
			else
				local match, unseen = M.find_at_scale(image, prepared, threshold, options, cache)
				if unseen then blind = true else searched = true end
				if match and (not best or match.score > best.score) then
					match.scale = attempt.factor
					best = match
				end
			end
		end
	end
	if best then return best end
	if uniform or (blind and not searched) then return nil, "template_uniform" end
	return nil
end

--- Every halving of an image down a number of levels, one per pixel phase,
--- each with the full-size offset of its first pixel. A template halved at
--- phase 0 lines up exactly with one of them wherever it lies, so a thin
--- stroke at an odd position is not averaged away.
--- @param image table
--- @param levels integer
--- @param min_w integer Least width a variant keeps.
--- @param min_h integer Least height a variant keeps.
--- @return table variants { image, ox, oy }
local function phase_variants(image, levels, min_w, min_h)
	if levels == 0 then return { { image = image, ox = 0, oy = 0 } } end
	local out = {}
	for oy = 0, 1 do
		for ox = 0, 1 do
			if math.floor((image.width - ox) / 2) >= min_w and math.floor((image.height - oy) / 2) >= min_h then
				local half = M.halve(image, ox, oy)
				for _, v in ipairs(phase_variants(half, levels - 1, min_w, min_h)) do
					out[#out + 1] = { image = v.image, ox = ox + 2 * v.ox, oy = oy + 2 * v.oy }
				end
			end
		end
	end
	return out
end

--- Coarse-to-fine search of one prepared template at its own size.
--- @param image table
--- @param prepared table As prepare returns it.
--- @param threshold number
--- @param options table See M.find.
--- @param cache table|nil Sums and halvings of the image shared across scales.
--- @return table|nil match
--- @return string|nil reason "template_uniform" when the coarse pass sees a uniform template.
function M.find_at_scale(image, prepared, threshold, options, cache)
	cache = cache or { variants = {} }
	local t = prepared.image
	local tw, th = t.width, t.height
	local small_template, levels, factor = coarse_of(t, options.coarse_min_px)

	local max_x, max_y = image.width - tw, image.height - th
	local candidates
	if levels == 0 then
		candidates = { { x0 = 0, y0 = 0, x1 = max_x, y1 = max_y } }
	else
		local coarse_prepared = prepare(small_template)
		if not coarse_prepared then return nil, "template_uniform" end
		local found = {}
		local key = levels .. ":" .. small_template.width .. ":" .. small_template.height
		cache.variants[key] = cache.variants[key]
			or phase_variants(image, levels, small_template.width, small_template.height)
		for _, v in ipairs(cache.variants[key]) do
			local hits = scan(v.image, coarse_prepared, 0, 0,
				v.image.width - small_template.width, v.image.height - small_template.height,
				threshold - options.coarse_margin)
			for _, hit in ipairs(hits) do
				found[#found + 1] = { x = v.ox + hit.x * factor, y = v.oy + hit.y * factor, score = hit.score }
			end
		end
		-- Strongest first, row-major order on a tie, so the refine budget is
		-- spent the same way on every driver.
		table.sort(found, function(a, b)
			if a.score ~= b.score then return a.score > b.score end
			if a.y ~= b.y then return a.y < b.y end
			return a.x < b.x
		end)
		candidates = {}
		for i = 1, math.min(#found, options.coarse_candidates) do
			local c = found[i]
			candidates[i] = { x0 = c.x - 1, y0 = c.y - 1, x1 = c.x + 1, y1 = c.y + 1 }
		end
	end

	local best
	if not cache.sum then cache.sum, cache.sq = integrals(image) end
	local sum, sq = cache.sum, cache.sq
	local stride = image.width + 1
	for _, c in ipairs(candidates) do
		for y = math.max(0, c.y0), math.min(max_y, c.y1) do
			for x = math.max(0, c.x0), math.min(max_x, c.x1) do
				local score = score_at(image, sum, sq, stride, prepared, x, y)
				if score >= threshold and (not best or score > best.score
					or (score == best.score and (y < best.y or (y == best.y and x < best.x)))) then
					best = { x = x, y = y, width = tw, height = th, score = score }
				end
			end
		end
	end
	return best
end

--- Validates a library image at import: refuses a flat template, and with the
--- search's coarse_min_px one the coarse pass would see as flat.
--- @param template table Grayscale image.
--- @param coarse_min_px integer|nil The matcher option of the same name.
--- @return boolean ok, string|nil reason
function M.check_template(template, coarse_min_px)
	check_image(template, "the template")
	local seen = coarse_min_px and coarse_of(template, coarse_min_px) or template
	local prepared, reason = prepare(seen)
	if not prepared then return false, reason end
	return true
end

--- The screen point a match is clicked at: its centre, converted from
--- capture pixels to screen points.
--- @param frame table { x, y } top-left of the captured window in screen points.
--- @param capture_scale number Capture pixels per screen point (2 on Retina).
--- @param match table As M.find returns it.
--- @return integer x, integer y
function M.click_point(frame, capture_scale, match)
	assert(type(capture_scale) == "number" and capture_scale > 0, "the capture scale is a positive number")
	local cx = (match.x + match.width / 2) / capture_scale
	local cy = (match.y + match.height / 2) / capture_scale
	return math.floor(frame.x + cx), math.floor(frame.y + cy)
end

return M
