--------------------------------------------------------------------------------------------------
-- ui.lua - BubbleWrap's window: a row for each job, a bubble picker, and how each cast went.
-- Part of BubbleWrap, by Linktri @ Asura. MIT License.
--------------------------------------------------------------------------------------------------
local ui = require('linkui')   -- shared window toolkit (copy of the LinkUI library)
local core = require('core')

local UI = {}

-- Layout (pixels from the window's top-left corner)
local PAD, GAP, ROW_H = 8, 4, 22
local JOB_W, WHO_W, SPELL_W, STAT_W, SMALL_W = 56, 136, 100, 220, 24
local W = 2 * PAD + JOB_W + WHO_W + SPELL_W + STAT_W + 2 * SMALL_W + 5 * GAP
local X_JOB = PAD
local X_WHO = X_JOB + JOB_W + GAP
local X_SPELL = X_WHO + WHO_W + GAP
local X_STAT = X_SPELL + SPELL_W + GAP
local X_UP = X_STAT + STAT_W + GAP
local X_DEL = X_UP + SMALL_W + GAP
local Y_PROF = 26
local Y_ACT = Y_PROF + ROW_H + GAP
local Y_HEAD = Y_ACT + ROW_H + GAP
local Y_ROWS = Y_HEAD + ROW_H
local ME = core.MAX_ROWS + 1                    -- the last row is you: cast last
local Y_INFO = Y_ROWS + ME * (ROW_H + 2) + 2
local Y_PICK = Y_INFO + ROW_H
local COLS, LINES = 7, 5
local PICK_W = math.floor((W - 2 * PAD - (COLS - 1) * GAP) / COLS)
local Y_HELP = Y_PICK + LINES * (ROW_H + GAP)
local HELP_H = 78

local C = ui.palette({
	armed = {255, 150, 118, 36},   -- the box you're picking for
	warn  = {255, 120, 52, 52},
	bad   = {255, 74, 54, 70},     -- debuff bubbles
})
local WHITE, DIM, GOLD, GREEN, RED, BLUE = ui.WHITE, ui.DIM, ui.GOLD, ui.GREEN, ui.RED, ui.BLUE

local ctx, input, render, button
-- picked = {i, slot = 'job' or 'spell'}
local state = {open = false, picked = nil, typing = nil, del_armed = false}

local function S() return ctx.settings() end
local function window_h() return S().show_help and (Y_HELP + HELP_H + PAD) or (Y_HELP + PAD - GAP) end
local wheel, right_click
local win = ui.window{
	pos = function() return S().pos end,
	save = function() S():save() end,
	width = W, height = window_h, title_h = ROW_H,
	font = function() return S().font, S().font_size end,
	render = function() render() end,
	on_wheel = function(x, y, delta) return wheel(x, y, delta) end,
	on_right = function() right_click() end,
}

--------------------------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------------------------
local function unpick() state.picked, state.del_armed = nil, false end
local function changed() ctx.save_plans(); render() end
local function busy()
	if ctx.run() then ctx.msg('Busy casting. Click Stop first.') return true end
	return state.typing ~= nil
end

local function show_plan(name) S().plan = name; S():save(); unpick(); render() end

local function go_plan(delta)
	if busy() then return end
	local _, k = ctx.plan()
	show_plan(ctx.plans()[(k - 1 + delta) % #ctx.plans() + 1].name)
end

local function start_typing(mode)
	if busy() then return end
	unpick()
	state.typing = mode
	input:start(mode == 'rename' and ctx.plan().name or '')
	render()
end

local function finish_typing(text)
	local mode, cur = state.typing, ctx.plan()
	state.typing = nil
	input:stop()
	local name = core.clean_name(text)
	local other = name and core.find(ctx.plans(), name)
	if not name then ctx.msg('Plan names can use letters, numbers, spaces, - and _ (24 at most).') render() return end
	if other and not (mode == 'rename' and other == cur) then
		ctx.msg('You already have a plan named "' .. other.name .. '".')
		render()
		return
	end
	if mode == 'rename' then cur.name = name
	else
		local p = {name = name, rows = {}}
		if mode == 'copy' then
			p.me = cur.me
			for i, r in ipairs(cur.rows) do p.rows[i] = {job = r.job, spell = r.spell, who = r.who} end
		end
		ctx.plans()[#ctx.plans() + 1] = p
	end
	ctx.save_plans()
	show_plan(name)
end

local function cancel_typing()
	if not state.typing then return end
	input:stop()
	state.typing = nil
	render()
end

local function delete_plan()
	if busy() then return end
	if not state.del_armed then unpick(); state.del_armed = true render() return end
	local p, k = ctx.plan()
	table.remove(ctx.plans(), k)
	if #ctx.plans() == 0 then ctx.plans()[1] = {name = 'My Plan', rows = {}} end
	ctx.save_plans()
	ctx.msg('Deleted "' .. p.name .. '".')
	show_plan(ctx.plans()[math.min(k, #ctx.plans())].name)
end

local function fill()
	if busy() then return end
	unpick()
	local n = core.fill(ctx.plan(), ctx.party())
	if n == 0 then ctx.msg('No new jobs to add. If someone is missing, their job isn\'t known yet: click an empty Job box to add it.') end
	changed()
end

local function pick(i, slot)
	if busy() then return end
	local rows, s = ctx.plan().rows, state.picked
	state.del_armed = false
	if i ~= ME and i > #rows then i, slot = #rows + 1, 'job' end   -- empty row: choose its job first
	if s and s.i == i and s.slot == slot then state.picked = nil else state.picked = {i = i, slot = slot} end
	render()
end

local function clear_box(i, slot)
	if busy() then return end
	unpick()
	local p = ctx.plan()
	if i == ME then p.me = nil; ctx.clear(p)
	elseif p.rows[i] then
		ctx.clear(p.rows[i])
		if slot == 'who' then p.rows[i].who = nil elseif slot == 'spell' then p.rows[i].spell = nil end
	end
	changed()
end

local function click_who(i)
	local r = ctx.plan().rows[i]
	if not r then pick(i, 'job') return end
	if busy() then return end
	unpick()
	ctx.clear(r)
	r.who = core.next_who(r, ctx.party())
	render()
end

local function move_up(i)
	if busy() then return end
	unpick()
	local rows = ctx.plan().rows
	if i > 1 and rows[i] then rows[i], rows[i - 1] = rows[i - 1], rows[i] changed() end
end

local function remove(i)
	if busy() then return end
	unpick()
	table.remove(ctx.plan().rows, i)
	changed()
end

-- What picker button n stands for right now: a job, a spell, 'None', or nothing
local function choice(n)
	local s = state.picked
	if s and s.slot == 'job' then return core.JOBS[n] end
	if core.SPELLS[n] then return core.SPELLS[n][1] end
	if n == #core.SPELLS + 1 then return 'None' end
end

local function choose(n)
	if busy() then return end
	local s, c, p = state.picked, choice(n), ctx.plan()
	if not s then ctx.msg('Click a Bubble box first, then a bubble.') return end
	if s.slot == 'job' then
		local r = p.rows[s.i]
		if not r then r = {}; p.rows[s.i] = r end
		r.job, r.who = c, nil
		ctx.clear(r)
		state.picked = {i = s.i, slot = 'spell'}
	else
		local v = c ~= 'None' and c or nil
		if s.i == ME then p.me = v; ctx.clear(p) else p.rows[s.i].spell = v; ctx.clear(p.rows[s.i]) end
		-- move on to the next row that still needs a bubble
		state.picked = nil
		if v and s.i ~= ME then
			for i = s.i + 1, #p.rows do if not p.rows[i].spell then state.picked = {i = i, slot = 'spell'} break end end
		end
	end
	changed()
end

--------------------------------------------------------------------------------------------------
-- Build
--------------------------------------------------------------------------------------------------
local built = false
local function build()
	if built then return end
	built = true
	local small = S().font_size - 1
	local function add(...) return win:add(...) end
	local function typing() return state.typing ~= nil end
	local function idle() return not state.typing end
	local function resting() return not ctx.run() end

	add('bg', 0, 0, W, 10, {color = C.window, label = false})
	add('title', 0, 0, W, ROW_H, {color = C.bar, text = WHITE .. 'BubbleWrap' .. DIM .. '   lobby bubbles for Sheol Gaol\\cr'})
	add('otbtn', W - 86, 2, 30, ROW_H - 4, {text = 'Btn', center = true, on_click = function() UI.button_command() end})
	add('helpbtn', W - 52, 2, 22, ROW_H - 4, {text = '?', text_dy = 1, on_click = function()
		S().show_help = not S().show_help; S():save(); render() end})
	add('close', W - 26, 2, 22, ROW_H - 4, {text = 'X', text_dy = 1, on_click = function() UI.close() end})

	-- Plan row
	add('prev', PAD, Y_PROF, 22, ROW_H, {text = '<', visible = idle, on_click = function() go_plan(-1) end})
	add('name', PAD + 24, Y_PROF, 270, ROW_H, {color = C.slot, on_click = function() if idle() then start_typing('rename') end end})
	add('next', PAD + 296, Y_PROF, 22, ROW_H, {text = '>', visible = idle, on_click = function() go_plan(1) end})
	add('new', PAD + 326, Y_PROF, 48, ROW_H, {text = 'New', visible = idle, on_click = function() start_typing('new') end})
	add('rename', PAD + 378, Y_PROF, 66, ROW_H, {text = 'Rename', visible = idle, on_click = function() start_typing('rename') end})
	add('copy', PAD + 448, Y_PROF, 48, ROW_H, {text = 'Copy', visible = idle, on_click = function() start_typing('copy') end})
	add('delete', PAD + 500, Y_PROF, 62, ROW_H, {text = 'Delete', visible = idle, on_click = delete_plan})
	add('ok', PAD + 326, Y_PROF, 48, ROW_H, {color = C.go, text = 'OK', visible = typing, on_click = function() finish_typing(input.text or '') end})
	add('cancel', PAD + 378, Y_PROF, 66, ROW_H, {text = 'Cancel', visible = typing, on_click = cancel_typing})

	-- Action row
	add('start', PAD, Y_ACT, 80, ROW_H, {color = C.go, text = 'Start', center = true, visible = resting,
		on_click = function() if not state.typing then unpick(); ctx.start() end end})
	add('stop', PAD, Y_ACT, 80, ROW_H, {color = C.warn, text = 'Stop', center = true,
		visible = function() return ctx.run() ~= nil end, on_click = function() ctx.stop() end})
	add('retry', PAD + 84, Y_ACT, 56, ROW_H, {text = 'Retry', visible = function() return resting() and UI.any_failed() end,
		on_click = function() if not state.typing then unpick(); ctx.start(true) end end})
	add('autosub', W - PAD - 276, Y_ACT, 150, ROW_H, {on_click = function()
		if busy() then return end
		S().auto_sub = not S().auto_sub; S():save(); render() end})
	add('fill', W - PAD - 122, Y_ACT, 122, ROW_H, {text = 'Add My Party', center = true, on_click = fill})

	-- Rows
	for _, h in ipairs({{'Job', X_JOB, JOB_W}, {'Who', X_WHO, WHO_W}, {'Bubble', X_SPELL, SPELL_W}, {'Status', X_STAT, STAT_W}}) do
		add('h_' .. h[1], h[2], Y_HEAD, h[3], ROW_H, {color = C.window, text = DIM .. h[1] .. '\\cr'})
	end
	for i = 1, ME do
		local y, me = Y_ROWS + (i - 1) * (ROW_H + 2), i == ME
		local function full() return me or ctx.plan().rows[i] ~= nil end
		add('job' .. i, X_JOB, y, JOB_W, ROW_H, {color = me and C.entry or C.slot, text = me and (GOLD .. 'GEO\\cr') or nil,
			on_click = not me and function() pick(i, 'job') end or nil})
		add('who' .. i, X_WHO, y, WHO_W, ROW_H, {color = C.entry, text = me and (GOLD .. 'You (cast last)\\cr') or nil, visible = full,
			on_click = not me and function() click_who(i) end or nil, on_right = not me and function() clear_box(i, 'who') end or nil})
		add('spell' .. i, X_SPELL, y, SPELL_W, ROW_H, {color = C.slot, visible = full,
			on_click = function() pick(i, 'spell') end, on_right = function() clear_box(i, 'spell') end})
		add('stat' .. i, X_STAT, y, STAT_W, ROW_H, {color = C.entry, size = small, visible = full})
		if not me then
			add('up' .. i, X_UP, y, SMALL_W, ROW_H, {text = '^', center = true, visible = function() return i > 1 and full() end,
				on_click = function() move_up(i) end})
			add('del' .. i, X_DEL, y, SMALL_W, ROW_H, {text = 'x', center = true, visible = full, on_click = function() remove(i) end})
		end
	end
	add('info', PAD, Y_INFO, W - 2 * PAD, ROW_H, {color = C.window, size = small})

	for n = 1, COLS * LINES do
		local col, line = (n - 1) % COLS, math.floor((n - 1) / COLS)
		add('pick' .. n, PAD + col * (PICK_W + GAP), Y_PICK + line * (ROW_H + GAP), PICK_W, ROW_H, {text = '', size = small,
			visible = function() return choice(n) ~= nil end, on_click = function() choose(n) end})
	end

	add('help', PAD, Y_HELP, W - 2 * PAD, HELP_H, {color = C.help, size = small, visible = function() return S().show_help end, text =
		DIM .. 'Click Add My Party, then pick a bubble for each job. Right-click a box to clear it.\n' ..
		'Bubbles go up from top to bottom. Put the most important one lowest: it lasts longest.\n' ..
		'Stand by the Pilgrim Moogle and click Start. Your subjob changes to reset Entrust.\n' ..
		'Wrong person, or no job found? Click the Who box to pick someone.\n' ..
		'Job changes remove your own buffs. Get songs and rolls after this.  [?] hides this.\\cr'})
end

function UI.any_failed()
	local p = ctx.plan()
	for i = 1, #p.rows + 1 do
		local r = ctx.result(p.rows[i] or p)
		if r and r.state == 'fail' then return true end
	end
	return false
end

--------------------------------------------------------------------------------------------------
-- Render
--------------------------------------------------------------------------------------------------
local STATE_COLOR = {wait = DIM, work = GOLD, fail = RED, skip = DIM}

local function status(key, who, spell)
	local r = ctx.result(key)
	if r and r.state == 'done' then return GREEN .. 'Up ' .. core.clock(os.time() - r.at) .. ' ago' end
	if r then return (STATE_COLOR[r.state] or DIM) .. ui.short(r.text, 32) end
	if not spell then return DIM .. 'no bubble picked' end
	if not who then return DIM .. 'not in party' end
	return WHITE .. 'ready'
end

render = function()
	if not state.open then return end
	local p, k = ctx.plan()
	local got, s, run = core.match(p.rows, ctx.party()), state.picked, ctx.run()
	local function color(id, base) win:set_color(win:get(id), win:hover_color(win:get(id), base)) end

	win:get('bg').box:size(W, window_h())
	if state.typing then
		win:set_text('name', GOLD .. (state.typing == 'rename' and 'Name: ' or 'New: ') .. (input.text or '') .. '_\\cr')
	else
		win:set_text('name', ('%s%d/%d  %s%s\\cr'):format(DIM, k, #ctx.plans(), WHITE, p.name))
	end
	win:set_color(win:get('name'), state.typing and C.focus or win:hover_color(win:get('name'), C.slot))
	win:set_text('delete', state.del_armed and (GOLD .. 'Sure?\\cr') or 'Delete')
	color('delete', state.del_armed and C.warn or C.button)
	win:set_text('autosub', 'Change Subjob: ' .. (S().auto_sub and GREEN .. 'On' or DIM .. 'Off') .. '\\cr')
	color('start', C.go); color('ok', C.go); color('stop', C.warn)

	for i = 1, ME do
		local me, r = i == ME, p.rows[i]
		local spell = me and p.me or r and r.spell
		if not me then
			win:set_text('job' .. i, r and (WHITE .. r.job .. '\\cr') or (DIM .. (i == #p.rows + 1 and '+ job' or '') .. '\\cr'))
			color('job' .. i, s and s.i == i and s.slot == 'job' and C.armed or r and C.filled or C.slot)
			if r then
				local m = got[r]
				win:set_text('who' .. i, m and ((r.who and BLUE or WHITE) .. ui.short(m.name, 17) .. '\\cr') or (DIM .. '-\\cr'))
				color('who' .. i, C.entry); color('up' .. i); color('del' .. i)
			end
		end
		win:set_text('spell' .. i, spell and ((core.SPELL[spell].debuff and RED or GREEN) .. spell .. '\\cr') or (DIM .. 'pick\\cr'))
		color('spell' .. i, s and s.i == i and s.slot == 'spell' and C.armed or spell and C.filled or C.slot)
		if me or r then win:set_text('stat' .. i, status(me and p or r, me or got[r], spell) .. '\\cr') end
	end

	-- The line above the picker: what's happening, or what the bubble under the mouse does
	local hot = (win.hovered or ''):match('^pick(%d+)$')
	local about = hot and core.SPELL[choice(tonumber(hot)) or '']
	local info
	if state.typing then info = GOLD .. 'Type a name, then Enter or OK. Esc or Cancel cancels.'
	elseif about then info = WHITE .. ('Indi-%s: %s. %d MP.'):format(about.name, about.about, about.mp)
	elseif run then info = GOLD .. run.text
	elseif s and s.slot == 'job' then info = GOLD .. 'Pick a job:'
	elseif s then info = GOLD .. 'Pick a bubble for ' .. (s.i == ME and 'yourself' or p.rows[s.i].job) .. ':'
	elseif ctx.job() ~= 'GEO' then info = DIM .. 'You can edit plans on any job. Be on GEO to start.'
	elseif not ctx.place() then info = DIM .. 'Start works in the Odyssey lobby (or by a Nomad Moogle, to practice).'
	else info = GREEN .. 'In place. Click Start when your party is ready.' end
	win:set_text('info', info .. '\\cr')

	local now = s and (s.i == ME and p.me or p.rows[s.i] and p.rows[s.i][s.slot])
	for n = 1, COLS * LINES do
		local c = choice(n)
		if c then
			local sp = core.SPELL[c]
			win:set_text('pick' .. n, (s and WHITE or DIM) .. c .. '\\cr')
			color('pick' .. n, s and now == c and C.active or (not s or s.slot ~= 'job') and sp and sp.debuff and C.bad or C.button)
		end
	end
	for _, id in ipairs({'helpbtn', 'close', 'prev', 'next', 'new', 'rename', 'copy', 'cancel', 'otbtn', 'fill', 'retry', 'autosub'}) do color(id) end
	win:set_text('otbtn', (S().show_button and GOLD or DIM) .. 'Btn\\cr')
	win:apply_visibility()
end

--------------------------------------------------------------------------------------------------
-- Open, close, input
--------------------------------------------------------------------------------------------------
function UI.init(c)
	ctx = c
	input = ui.text_input{max = 24, on_enter = finish_typing,
		on_cancel = function() state.typing = nil; render() end, on_change = function() render() end}
	button = ui.launcher{
		name = 'BubbleWrap', label = 'Bub', default_x = 760,
		pos = function() return S().button end, set_pos = function(p) S().button = p end,
		enabled = function() return S().show_button end,
		on_click = function() UI.toggle() end, save = function() S():save() end,
	}
end

function UI.open() build(); state.open = true; unpick(); win:open(); render() end
function UI.close()
	if not state.open then return end
	state.open, state.typing = false, nil
	unpick()
	input:stop()
	win:close()
end
function UI.toggle() if state.open then UI.close() else UI.open() end end
function UI.is_open() return state.open end
function UI.render() if state.open then render() end end
function UI.win() return win end   -- for tests
function UI.build_button() button:refresh() end
function UI.button_command(sub)
	if (sub or ''):lower() == 'reset' then button:reset() ctx.msg('Button moved back to your button row.') return end
	S().show_button = not S().show_button
	S():save()
	button:refresh()
	ctx.msg('Button ' .. (S().show_button and 'shown.' or 'hidden. //bw still opens the window; //bw button brings it back.'))
	UI.render()
end

right_click = function() if state.typing then cancel_typing() else unpick(); render() end end

wheel = function(_, y, delta)
	local _, oy = win:origin()
	if y >= oy + Y_PROF and y < oy + Y_PROF + ROW_H and not state.typing then go_plan(delta > 0 and -1 or 1) end
	return true
end

function UI.mouse(kind, x, y, delta)
	if button:mouse(kind, x, y, delta) then return true end
	if not state.open then return false end
	if state.typing and kind == 1 and not win:inside(x, y) then cancel_typing() end
	return win:mouse(kind, x, y, delta)
end

function UI.keyboard(dik, down)
	if not state.open or not state.typing then return false end
	return input:key(dik, down)
end

return UI
