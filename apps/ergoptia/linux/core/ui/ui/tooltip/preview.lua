--- core/ui/ui/tooltip/preview.lua

--- ==============================================================================
--- MODULE: Hotstring Preview (Linux)
--- DESCRIPTION:
--- Decides what the tooltip shows: which hotstrings could still fire from what
--- the user has typed so far, in the order the engine would pick them, dimmed
--- where they would not fire.
---
--- WHY A PREVIEW AND NOT A COMPLETION LIST:
--- It is not offering choices. It is showing what the driver is ABOUT to do,
--- which is the only way a user can learn a trigger they half-remember and the
--- only way they can tell "nothing happened" from "something else won". A
--- candidate that will not fire is therefore shown dimmed rather than hidden:
--- absent looks like the driver failing to notice it.
---
--- WHERE THE PIECES LIVE:
---   the anchor        — this file's cascade, below
---   where it goes     — _shared/core/ui/engine/tooltip/layout.lua, shared with macOS
---   what colour it is — _shared/core/ui/engine/tooltip/tint.lua, same
---   how it is drawn   — core/ui/adapters/graphics_renderer.lua
---   whether to show   — the four preview toggles, and the per-category
---                       show_tooltip the delay cascade resolves
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Renderer = require("core.ui.adapters.graphics_renderer")
local Scheduler = require("core.events.timer_scheduler")
local PlacementFrames = require("core.ui.ui.tooltip.placement_frames")
local Prewarm = require("core.ui.ui.tooltip.prewarm")
local DisplayServer = require("core.ui.engine.display_server")
local HexColor = require("core.ui.engine.color_hex")
local Timings = require("core.timing.engine.timings")
local Caret = require("core.ui.engine.tooltip.caret")
local DrawThrottle = require("core.ui.engine.tooltip.draw_throttle")
local Monotonic = require("core.logger.engine.monotonic")
local AtspiFocus = require("platform.focus.atspi_focus")
local AtspiCaret = require("platform.focus.atspi_caret")

local LOG = "core.ui.ui.tooltip.preview"

-- The first preview is drawn at once, then at most one per this window while
-- typing, as on Windows and macOS (core/ui/engine/tooltip/draw_throttle.lua).
-- Never inside the keystroke's own handling: an anchor lookup and a cairo draw.
local RENDER_THROTTLE_MS = Timings.ms("tooltip", "preview_render_throttle_ms")

-- What the prewarm measures and paints off screen: a label, a glyph and a text,
-- so Pango opens the main font and its symbol fallback.
local PREWARM_ROWS = { { text = "Aa", label = "a", glyph = "✎" } }

-- How many candidates a preview shows. Beyond this the panel is taller than it
-- is useful and covers the text it annotates.
local MAX_ROWS = 6

-- The category whose colour each FAMILY of expansion wears. Mirrored from macOS
-- (core/ui/ui/tooltip/config.lua TINT_KEY_TO_CATEGORY) so a ★-validated row is the same
-- colour on both drivers.
local TINT_FAMILY = {
	star        = "magickey",
	autocorrect = "autocorrection",
	ai          = "personal",
}

-- The user's own hotstrings, which keep their own colour whichever key validates
-- them.
local PERSONAL_CATEGORY = "personal"

-- U+21E5 RIGHTWARDS ARROW TO BAR, between two fields of a multi-field @-combo
-- row. The expansion fires a real Tab keystroke there, which is invisible in a
-- bubble, so the glyph stands in for it — the same character macOS and Windows
-- show in the same place.
local FIELD_SEPARATOR = " \226\135\165 "

-- The key shown at the right of a row that a terminator validates. The magic key
-- is read live for the rows it validates, because the user can change it.
local TERMINATOR_LABEL = "↵"

-- Fallback screen frame, used only when no geometry can be read at all. A
-- tooltip drawn against a wrong-but-plausible frame is still on screen; one
-- drawn against nothing is at 0,0.
local FALLBACK_SCREEN = { x = 0, y = 0, w = 1920, h = 1080 }




-- =============================================
-- =============================================
-- ======= 1/ State ============================
-- =============================================
-- =============================================

local _style = nil
local _config = nil

-- The handle of the pending auto-hide, so a new bubble cancels the previous
-- one's timer rather than letting it fire over the top of the replacement.
local _expiry = nil
local _expiry_token = nil
local _revision = 0
local _surface_guard = require("core.ui.ui.tooltip.surface_guard")
local _on_expire = nil
-- The rows this preview drew while it holds the shared window, nil once it is
-- hidden or covered. The window itself cannot say whose rows it shows: the AI
-- suggestions are drawn into it too.
local _showing_rows = nil
local _showing_opts = nil
-- Told once the preview has hidden itself, so a suggestion shown together with
-- it can be drawn again alone.
local _on_hidden = nil
local _on_render_failed = nil
-- The newest requested preview and the armed timer that will draw it. A request
-- while it is armed replaces the pending one; the timer stays.
local _pending = nil
local _pending_timer = nil
-- When the preview was last drawn: the throttle window runs from there.
local _last_draw_ms = nil
local _enabled = {
	star = true,
	autocorrect = true,
	ai = true,
	colored = true,
	glyphs = true,
	announce = true,
}

--- Initialises the preview.
--- @param opts table { style = table, config = table }
function M.init(opts)
	if _surface_guard.debt or _surface_guard.cleanup_busy or _surface_guard.render_busy then return false end
	opts = opts or {}
	_style = opts.style
	_config = opts.config
	_on_expire = type(opts.on_expire) == "function" and opts.on_expire or nil
	_on_hidden = type(opts.on_hidden) == "function" and opts.on_hidden or nil
	_on_render_failed = type(opts.on_render_failed) == "function" and opts.on_render_failed or nil
	if not _style then
		Logger.error(LOG, "init() without a style — the preview cannot draw.")
	end
end

--- Sets one of the six preview toggles. « announce » is the renderer's: the
--- suggestions draw through it too, without this module.
--- @param name string "star" | "autocorrect" | "ai" | "colored" | "glyphs" | "announce"
--- @param value boolean
function M.set_enabled(name, value)
	if _enabled[name] == nil then
		Logger.error(LOG, "set_enabled(): '%s' is not a preview toggle.", tostring(name))
		return
	end
	_enabled[name] = value and true or false
	if name == "announce" then Renderer.set_announcements_enabled(_enabled[name]) end
	Logger.debug(LOG, "Preview toggle %s: %s.", name, tostring(_enabled[name]))
end

--- @param name string
--- @return boolean
function M.is_enabled(name)
	return _enabled[name] == true
end




-- =============================================
-- =============================================
-- ======= 2/ Where to put it ==================
-- =============================================
-- =============================================

--- The screen geometry to clamp inside.
---
--- Under Wayland there is no portable way to ask, so the fallback is used and
--- stated rather than guessed at per compositor.
--- @return table { x, y, w, h }
function M.screen_frame()
	return PlacementFrames.screen() or FALLBACK_SCREEN
end

-- The rung the last anchor came from, so a fall from the caret to a coarser
-- rung is logged once when it happens rather than on every render.
local _anchor_rung = nil

--- Logs the rung that placed the preview when it changes.
--- @param rung string "caret", "window" or "screen".
local function note_anchor_rung(rung)
	if rung == _anchor_rung then return end
	_anchor_rung = rung
	if rung == "caret" then
		Logger.debug(LOG, "Preview placed at the focused field's caret (AT-SPI).")
	else
		Logger.info(LOG, "No caret rectangle for the focused field; the preview is placed by the %s.", rung)
	end
end

--- The caret rung: the focused field's caret as the resident AT-SPI worker last
--- read it, from memory. X11 only: Wayland gives an application no coordinates
--- outside its own window, so a toolkit's "screen" extents are window-relative.
--- @return table|nil anchor
local function caret_anchor()
	if not DisplayServer.is_x11() then return nil end
	local caret = AtspiCaret.cached(AtspiFocus.cached_snapshot())
	local max_height = _style and _style.positioning.max_caret_height or nil
	if caret and max_height and Caret.is_plausible(caret, nil, max_height) then
		return { type = "caret", x = caret.x, y = caret.y, h = caret.h }
	end
	return nil
end

--- Moves the bubble on screen, the hotstring rows or the AI ones, to the caret
--- once it moved. Called by the event loop after its keys, never by a key.
--- @return boolean moved
function M.follow_caret()
	if not M.render_ready() or not Renderer.is_visible() then return false end
	local anchor = caret_anchor()
	if not anchor then return false end
	if Renderer.move(anchor) ~= true then return false end
	note_anchor_rung("caret")
	-- A redraw of these rows alone (M.redraw) keeps the followed place.
	if _showing_opts then _showing_opts.anchor = anchor end
	return true
end

--- Resolves where the caret is, as well as this session can.
---
--- A cascade, and every rung is weaker than the one above:
---   1. the caret — the AT-SPI focus worker reads the focused field's caret
---      rectangle on each "object:text-caret-moved" event, so this rung costs no
---      D-Bus call on the render path and follows the caret as it moves. X11
---      only: under Wayland a toolkit does not know where its window is, so its
---      "screen" extents are window-relative and would place the tooltip in the
---      wrong place.
---   2. the focused window's frame — no caret, but the right window. The
---      tooltip goes at the bottom of it, inset, which is where a status line
---      would be.
---   3. the screen — nothing could be resolved. Centre-bottom, which is visible
---      without claiming to point at anything.
--- There is no rung between 1 and 2 on Wayland: a compositor does not expose
--- window geometry to another process, by design.
--- @return table|nil anchor
function M.resolve_anchor()
	-- 1. The focused field's caret, as the resident AT-SPI worker last read it.
	local caret = caret_anchor()
	if caret then
		note_anchor_rung("caret")
		return caret
	end

	-- 2. The focused window's frame, X11 only.
	local frame = PlacementFrames.focused_window()
	if frame then
		note_anchor_rung("window")
		return {
			type = "window",
			x = frame.x + frame.w / 2,
			y = frame.y + frame.h - (_style and _style.positioning.window_bottom_inset or 0),
			h = 0,
		}
	end

	-- 3. Nothing. The layout module centres on the screen for a nil anchor.
	note_anchor_rung("screen")
	return nil
end




-- =============================================
-- =============================================
-- ======= 3/ What to show =====================
-- =============================================
-- =============================================

--- Whether a candidate's category wants a preview at all.
--- @param group string|nil
--- @return boolean
local function category_shows_tooltip(group, section)
	if not _config or type(_config.resolve) ~= "function" or not group then
		Logger.error(LOG, "Preview policy is unavailable; hiding the candidate.")
		return false
	end
	-- The SECTION, not nil. The settings window keys its per-section "hide the
	-- bubble" override by exactly this name, so resolving without it consults only
	-- the category level and keeps drawing for a section the user just silenced.
	-- macOS hit this same bug and its comment says the same thing.
	local ok, resolved = pcall(_config.resolve, group, section)
	if not ok or type(resolved) ~= "table" or type(resolved.show_tooltip) ~= "boolean" then
		Logger.error(LOG, "Preview policy for '%s/%s' is invalid; hiding the candidate: %s",
			tostring(group), tostring(section), ok and "malformed result" or tostring(resolved))
		return false
	end
	return resolved.show_tooltip ~= false
end

--- The accent colour for a group, or nil when colouring is off.
--- @param group string|nil
--- @return table|nil { red, green, blue }
--- The category whose colour a row of this FAMILY wears.
---
--- macOS colours by family rather than by the pack that matched, so the colour
--- says which kind of expansion is about to fire: a ★-validated row is always the
--- magic-key colour, an end-char row always autocorrection. Aligned here on the
--- maintainer's decision.
---
--- Note what this does NOT change: the "hide the bubble" gate still asks about
--- the MATCHED category and section, exactly as macOS does. Colour is a family
--- question; whether to draw at all is the pack's own.
--- @param kind string|nil "star" | "autocorrect" | "ai"
--- @param group string|nil The matched category.
--- @return string|nil
local function tint_category(kind, group)
	-- A user's own hotstring keeps its own colour whichever key validates it:
	-- "personal" is a family as much as a pack, and macOS treats it that way.
	if group == PERSONAL_CATEGORY then return PERSONAL_CATEGORY end
	return TINT_FAMILY[kind or ""]
end

--- What a candidate's replacement may look like on screen.
---
--- Only values built from personal_info.toml carry a `field`, and only those are
--- ever masked: an ordinary hotstring has no field, is not in the declaration,
--- and passes through untouched. The classification is asked for by NAME rather
--- than by a boolean on the candidate, so a mapping that gains a new secret field
--- is covered by editing one shared TOML instead of every producer.
--- @param candidate table A record from engine:candidates().
--- @return string
local function masked_for_preview(candidate)
	local value = candidate.replacement
	-- The row shows what the output types, as on macOS: a {Left} is not text.
	if candidate.has_key_tokens and type(value) == "string" then
		value = require("hotstrings.engine.output_tokens").parse(value).text
	end
	-- A multi-field row (an @-combo) carries parallel `parts` and `fields` arrays
	-- instead of one value and one field name. Each part must be masked against
	-- ITS OWN classification — an IBAN hidden, the phone number beside it shown —
	-- so joining first and masking after would force one verdict on the row.
	local parts  = candidate.parts
	local fields = candidate.fields
	local is_multi = type(parts) == "table" and type(fields) == "table" and #parts > 0

	if not is_multi and (type(value) ~= "string" or candidate.field == nil) then return value end

	local ok, Fields = pcall(require, "hotstrings.engine.catalogue.personal_info_fields")
	if not ok or type(Fields.for_preview) ~= "function" then
		-- Fail closed. A candidate that declared itself a personal-info value and
		-- a classifier that cannot be reached is the one combination where showing
		-- the value is the wrong guess.
		Logger.error(LOG, "Field classification unavailable — withholding a personal-info preview.")
		return ("•"):rep(8)
	end

	if is_multi then
		local shown = {}
		for index, part in ipairs(parts) do
			shown[index] = Fields.for_preview(part, fields[index])
		end
		return table.concat(shown, FIELD_SEPARATOR)
	end
	return Fields.for_preview(value, candidate.field)
end

--- The accent and the category glyph for a row, from ONE resolve of the tint
--- category: the glyph names the category whose colour the row wears, so the
--- two can never disagree, and the keystroke pays for one cached lookup.
--- @param kind string|nil
--- @param group string|nil
--- @return table|nil accent { red, green, blue }, nil when colouring is off.
--- @return string|nil glyph nil when the glyph switch is off.
--- @return string|nil glyph_name_key The i18n key naming the glyph.
local function style_for(kind, group)
	if not _enabled.colored and not _enabled.glyphs then return nil end
	local category = tint_category(kind, group)
	if not _config or type(_config.resolve) ~= "function" or not category then return nil end
	local ok, resolved = pcall(_config.resolve, category, nil)
	if not ok or type(resolved) ~= "table" then return nil end
	local accent = _enabled.colored and type(resolved.color) == "string" and HexColor.parse(resolved.color) or nil
	if not _enabled.glyphs or type(resolved.glyph) ~= "string" then return accent end
	return accent, resolved.glyph, resolved.glyph_name_key
end

--- The accent for a row, or nil when colouring is off.
--- @param kind string|nil
--- @param group string|nil
--- @return table|nil { red, green, blue }
local function accent_for(kind, group)
	return (style_for(kind, group))
end

--- Schedules the bubble's own disappearance.
---
--- Without this the panel was hidden only by the next keystroke or by a click,
--- so a user who typed half a trigger and then stopped thinking was left with it
--- on screen indefinitely — offering an expansion the engine would by then
--- REFUSE, because the same delay that governs the bubble governs whether the
--- trigger is still live. The bubble outlived the thing it was describing.
---
--- The timeout is that same per-category delay, read through the same cascade
--- the keystroke path reads, so the two cannot disagree. A delay of 0 means "the
--- trigger never expires", and a bubble for it is left up.
--- @param group string|nil
--- @param section string|nil
local function cancel_expiry()
	local old = _expiry
	_expiry, _expiry_token = nil, nil
	if old then pcall(Scheduler.cancel, old) end
end

--- Drops a requested preview that has not been drawn yet.
local function cancel_pending()
	local timer = _pending_timer
	_pending, _pending_timer = nil, nil
	if timer then pcall(Scheduler.cancel, timer) end
end

local function arm_expiry(group, section, revision)
	cancel_expiry()
	if revision ~= _revision then return false end
	if not _config or type(_config.resolve) ~= "function" or not group then return true end

	local ok, resolved = pcall(_config.resolve, group, section)
	if revision ~= _revision then return false end
	if not ok or type(resolved) ~= "table" then return true end
	local delay = tonumber(resolved.delay)
	if not delay then return true end
	local TooltipConfig = require("core.ui.ui.tooltip.config")
	if delay <= 0 then
		-- No trigger delay: the shared safety lifetime, as on Windows and macOS (TWD-1).
		delay = TooltipConfig.safety_timeout_seconds()
	else
		-- Hidden just before the trigger window closes (shared decrement and floor).
		delay = TooltipConfig.effective_delay(delay)
	end

	local token = {}
	_expiry_token = token
	local called, handle = pcall(Scheduler.after, delay, function()
		if _expiry_token ~= token then return end
		_expiry, _expiry_token = nil, nil
		local hidden_revision = _revision + 1
		local hidden = M.hide()
		if _revision ~= hidden_revision then return end
		if hidden ~= true then
			if _surface_guard.debt and rawequal(_surface_guard.debt.owner, M) then
				_surface_guard.debt.expiry = { revision = hidden_revision, callback = _on_expire }
			end
			return
		end
		if _on_expire then
			local ok_callback, callback_err = pcall(_on_expire)
			if not ok_callback then
				Logger.warn(LOG, "Preview expiry observer failed: %s", tostring(callback_err))
			end
		end
	end)
	if not called or type(handle) ~= "table" or handle.armed ~= true then
		if _expiry_token == token then
			_expiry_token = nil
			Logger.warn(LOG, "Preview expiry could not be armed; hiding the stale preview now.")
			M.hide()
		end
		return false
	end
	if _expiry_token ~= token then pcall(Scheduler.cancel, handle); return false end
	_expiry = handle
	return true
end

--- Turns engine candidates into the rows the renderer draws.
---
--- Pure, so the ordering and the dimming can be asserted without a display
--- server — which is the only part of this file a test can reach.
--- @param candidates table Array of { trigger, replacement, group, fires }.
--- @param opts table { max_rows = integer|nil }
--- @return table Array of { text, label, dimmed, struck }
function M.build_rows(candidates, opts)
	opts = opts or {}
	local rows = {}
	local limit = opts.max_rows or MAX_ROWS
	local kind = opts.kind

	-- The key that fires a ★ row, read once per bubble rather than per row: it
	-- cannot change while one is being built, and reading it is a storage lookup.
	local magic_key = TERMINATOR_LABEL
	local ok_magic, MagicKey = pcall(require, "hotstrings.engine.magic_key")
	-- Shown as every UI shows it: « ★ », or « ★ (ù) » for another character.
	if ok_magic and type(MagicKey.display) == "function" then magic_key = MagicKey.display() end

	for _, candidate in ipairs(candidates or {}) do
		if #rows >= limit then break end
		local accent, glyph, glyph_name_key = style_for(kind, candidate.group)
		rows[#rows + 1] = {
			-- The replacement is what the user is about to get; the right-hand
			-- column is the key that VALIDATES it — ★ for the magic-key family, ↵
			-- otherwise. It used to repeat the trigger the user had just typed and
			-- was already looking at, so the bubble never said how to fire anything.
			-- Aligned with macOS on the maintainer's decision.
			--
			-- Masked when the value is a declared secret. DISPLAY only: the
			-- injector reads `result.replacement` from a different call, so a
			-- masked row cannot corrupt what gets typed — and a test at the
			-- injection seam pins that. Which fields are secrets, and how much of
			-- one stays visible, is _shared/hotstrings/data/personal_info/fields.toml; the
			-- phone number is deliberately not among them.
			text   = masked_for_preview(candidate),
			label  = (kind == "star") and magic_key or TERMINATOR_LABEL,
			-- Dimmed rather than dropped: a candidate that will not fire is the
			-- answer to "why did nothing happen", and hiding it deletes the answer.
			dimmed = candidate.fires == false,
			struck = candidate.fires == false and candidate.blocked == true,
			-- Each row carries its OWN colour. The panel used to take one accent
			-- from the first candidate, so with several categories pending at once
			-- — the common case — every row after the first wore a colour belonging
			-- to a different one.
			accent = accent,
			-- The category's symbol beside the label, so a reader who cannot tell
			-- the tints apart still tells the categories apart (2026-11-19); the
			-- renderer draws it and names it for the screen reader.
			glyph = glyph,
			glyph_name_key = glyph_name_key,
		}
	end

	return rows
end




-- =============================================
-- =============================================
-- ======= 4/ Showing it =======================
-- =============================================
-- =============================================

--- Settles a native draw which may have shown partial content.
--- @return boolean settled
function M.retry_render_cleanup()
	if not rawequal(package.loaded["core.ui.ui.tooltip.preview"], M) or _surface_guard.render_busy then return false end
	local debt = _surface_guard.debt
	if not debt then return not _surface_guard.cleanup_busy end
	if _surface_guard.cleanup_busy or not rawequal(debt.owner, M)
		or not rawequal(package.loaded["core.ui.adapters.graphics_renderer"], debt.renderer)
		or type(debt.hide) ~= "function" or debt.renderer.hide ~= debt.hide then return false end
	_surface_guard.cleanup_busy = true
	local called, hidden = pcall(debt.hide)
	_surface_guard.cleanup_busy = false
	if not called or hidden ~= true or _surface_guard.debt ~= debt then return false end
	_surface_guard.debt = nil
	if _on_hidden then pcall(_on_hidden) end
	local expiry = debt.expiry
	if expiry and expiry.revision == _revision and expiry.callback == _on_expire and _on_expire then
		pcall(_on_expire)
	end
	return true
end

--- Current preview ownership generation, for the other surface participant.
--- @return integer revision
function M.render_revision() return _revision end

--- Reports ownership without performing cleanup or a native call.
--- @return boolean ready
function M.render_ready()
	return rawequal(package.loaded["core.ui.ui.tooltip.preview"], M)
		and not _surface_guard.debt and not _surface_guard.cleanup_busy and not _surface_guard.render_busy
end

local function failed_render(hide)
	local revision = _revision
	_showing_rows, _showing_opts = nil, nil
	_surface_guard.debt = { renderer = Renderer, hide = hide, owner = M }
	if _on_render_failed then pcall(_on_render_failed) end
	if revision ~= _revision then return end
	cancel_expiry()
	if revision ~= _revision then return end
	M.retry_render_cleanup()
end

--- Decides what a preview of these candidates draws, without drawing.
--- @param candidates table Array of { trigger, replacement, group, fires }.
--- @param kind string|nil Which toggle gates it.
--- @return table|nil rows The rows, nil when nothing is to be shown.
--- @return table|nil leading The candidate whose category decides the panel.
local function plan(candidates, kind)
	local rows = M.build_rows(candidates, { kind = kind })
	if #rows == 0 then return nil end
	-- The candidate that will actually FIRE decides both questions below, falling
	-- back to the first listed when none will. Taking the first unconditionally
	-- made a panel whose whole colour, and whose right to exist at all, came from
	-- a candidate the engine had already ruled out.
	local leading = candidates[1] or {}
	for _, candidate in ipairs(candidates) do
		if candidate.fires then leading = candidate ; break end
	end
	if not category_shows_tooltip(leading.group, leading.section) then return nil end
	return rows, leading
end

--- Shows a preview for a set of candidates.
--- @param candidates table Array of { trigger, replacement, group, fires }.
--- @param kind string "star" | "autocorrect" | "ai" — which toggle gates it.
--- @return boolean True when something was drawn.
function M.show(candidates, kind)
	local before = _revision
	if not M.retry_render_cleanup() or before ~= _revision then return false end
	if not _style then return false end
	if kind and _enabled[kind] == false then return false end
	if not Renderer.is_available() then return false end
	_revision = _revision + 1
	local revision = _revision
	cancel_expiry()
	if revision ~= _revision then return false end

	local rows, leading = plan(candidates, kind)
	if not rows then
		M.hide()
		return false
	end
	local group, section = leading.group, leading.section

	local draw_opts = {
		style = _style,
		-- The panel takes the firing candidate's family colour; each row carries
		-- its own as a bar, so a bubble holding a personal entry beside a shipped
		-- one says so.
		accent = accent_for(kind, group),
		anchor = M.resolve_anchor(),
		screen = M.screen_frame(),
	}
	if revision ~= _revision then return false end
	local hide = Renderer.hide
	_surface_guard.render_busy = true
	local called, drawn = pcall(Renderer.show, rows, draw_opts)
	_surface_guard.render_busy = false
	if not rawequal(package.loaded["core.ui.ui.tooltip.preview"], M) then
		_surface_guard.debt = _surface_guard.debt or { renderer = Renderer, hide = hide, owner = M }
		return false
	end
	if revision ~= _revision then return false end
	if not called or drawn ~= true then failed_render(hide); return false end

	_showing_rows, _showing_opts = rows, draw_opts
	if not arm_expiry(group, section, revision) then return false end
	return drawn
end

--- Draws the newest requested preview, now that its timer fired.
local function flush_pending()
	_pending_timer = nil
	local request = _pending
	_pending = nil
	if not request then return end
	_last_draw_ms = Monotonic.now_ms()
	if M.show(request.candidates, request.kind) ~= true then return end
	if request.on_drawn then
		local ok, err = pcall(request.on_drawn, request.candidates)
		if not ok then Logger.warn(LOG, "Preview draw observer failed: %s", tostring(err)) end
	end
end

--- Requests a preview from the keyboard path. It is drawn on the loop's next
--- turn, or [tooltip] preview_render_throttle_ms after the last draw when that is
--- later; a request made meanwhile only replaces what that draw shows. The rows on screen stay until that draw
--- replaces them, so a word being typed never hides and re-shows the bubble.
--- A request with nothing to show hides the preview at once.
--- @param candidates table Array of { trigger, replacement, group, fires }.
--- @param kind string "star" | "autocorrect" | "ai" — which toggle gates it.
--- @param on_drawn function|nil Called with the candidates once they are drawn.
--- @return boolean offered True when the preview will be drawn.
function M.request(candidates, kind, on_drawn)
	local offered = _style ~= nil and not (kind and _enabled[kind] == false)
		and Renderer.is_available() and plan(candidates, kind) ~= nil
	if not offered then
		M.hide()
		return false
	end
	_pending = { candidates = candidates, kind = kind, on_drawn = on_drawn }
	if _pending_timer then return true end
	local called, handle = pcall(Scheduler.after,
		DrawThrottle.wait_ms(Monotonic.now_ms(), _last_draw_ms, RENDER_THROTTLE_MS) / 1000, flush_pending)
	if not called or type(handle) ~= "table" or handle.armed ~= true then
		Logger.error(LOG, "Preview draw could not be scheduled: %s", tostring(handle))
		_pending = nil
		M.hide()
		return false
	end
	_pending_timer = handle
	return true
end

--- Does the first preview's one-time work while nobody types (tooltip/prewarm.lua).
--- @return boolean started False with every preview off or nothing to draw with.
function M.prewarm()
	if not _style or not (_enabled.star or _enabled.autocorrect or _enabled.ai) then return false end
	if not Renderer.is_available() then return false end
	Prewarm.start({
		function() Renderer.paint_offscreen(PREWARM_ROWS, { style = _style }) end,
		Renderer.realize_window,
	})
	return true
end

--- Hides the preview.
function M.hide()
	cancel_pending()
	if _surface_guard.debt or _surface_guard.cleanup_busy or _surface_guard.render_busy then return M.retry_render_cleanup() end
	_revision = _revision + 1
	local revision = _revision
	-- The pending expiry goes with it, so a bubble hidden by the next keystroke
	-- does not leave a timer that fires over the top of its replacement.
	cancel_expiry()
	if revision ~= _revision then return end
	local was_showing = _showing_rows ~= nil
	_showing_rows = nil
	_showing_opts = nil
	if not was_showing then return true end
	_surface_guard.debt = { renderer = Renderer, hide = Renderer.hide, owner = M }
	return M.retry_render_cleanup()
end

--- Forgets the rows another owner drew over: the preview is gone from the
--- window, so neither its expiry nor its hide may withdraw what replaced it.
function M.note_covered()
	cancel_pending()
	local before = _revision
	if not M.retry_render_cleanup() or before ~= _revision then return false end
	_revision = _revision + 1
	local revision = _revision
	cancel_expiry()
	if revision ~= _revision then return end
	_showing_rows = nil
	_showing_opts = nil
end

--- Draws the rows on screen again alone, once a suggestion shown together with
--- them is withdrawn. Its expiry stays armed as it was.
--- @return boolean drawn
function M.redraw()
	local before = _revision
	if not M.retry_render_cleanup() or before ~= _revision or not _showing_rows or not _showing_opts then return false end
	local revision = _revision
	local hide = Renderer.hide
	_surface_guard.render_busy = true
	local called, drawn = pcall(Renderer.show, _showing_rows, _showing_opts)
	_surface_guard.render_busy = false
	if not rawequal(package.loaded["core.ui.ui.tooltip.preview"], M) then
		_surface_guard.debt = _surface_guard.debt or { renderer = Renderer, hide = hide, owner = M }
		return false
	end
	if revision ~= _revision then return false end
	if not called or drawn ~= true then failed_render(hide); return false end
	return true
end

--- Whether this preview's rows are on screen or requested and about to be:
--- what the keyboard path asks, as the draw lags it by the throttle window.
--- @return boolean
function M.is_offered()
	return _pending ~= nil or _showing_rows ~= nil
end

--- @return boolean
function M.is_visible()
	return Renderer.is_visible()
end

--- Whether this preview's rows are on screen: set when it draws, cleared when
--- it hides or is covered. Unlike is_visible(), never true for the AI rows alone.
--- @return boolean
function M.is_showing()
	return _showing_rows ~= nil
end

--- The rows on screen, for a suggestion shown together with them.
--- @return table|nil rows A copy, nil when the preview is not showing.
function M.showing_rows()
	if not _showing_rows then return nil end
	local copy = {}
	for index, row in ipairs(_showing_rows) do copy[index] = row end
	return copy
end

--- Tears the window down.
function M.destroy()
	cancel_pending()
	local before = _revision
	if not M.retry_render_cleanup() or before ~= _revision then return false end
	local revision = _revision + 1
	M.note_covered()
	if revision ~= _revision then return false end
	local called, destroyed = pcall(Renderer.destroy)
	if not called or destroyed ~= true or revision ~= _revision then return false end
	_on_expire = nil
	_on_hidden = nil
	_on_render_failed = nil
	return true
end

return M
