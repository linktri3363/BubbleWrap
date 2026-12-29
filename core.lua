--------------------------------------------------------------------------------------------------
-- core.lua - BubbleWrap's rules: the Indi- spells, saved plans, and who each bubble goes to.
-- No Windower calls in here, so all of it can be tested outside the game.
-- Part of BubbleWrap, by Linktri @ Asura. MIT License.
--------------------------------------------------------------------------------------------------
local core = {}

core.JOBS = {'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG',
	'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN'}
core.JOB_ID = {}
for id, job in ipairs(core.JOBS) do core.JOB_ID[job] = id end

core.MAX_ROWS = 5            -- a full party, minus you

-- {name, spell ID, MP, what it does}. Buffs first, then debuffs.
core.SPELLS = {
	{'Haste', 771, 100, 'Haste'},
	{'Refresh', 770, 63, 'MP back over time'},
	{'Regen', 768, 37, 'HP back over time'},
	{'Fury', 779, 70, 'Attack up'},
	{'Precision', 783, 25, 'Accuracy up'},
	{'Acumen', 781, 91, 'Magic Attack up'},
	{'Focus', 785, 49, 'Magic Accuracy up'},
	{'Barrier', 780, 59, 'Defense up'},
	{'Fend', 782, 80, 'Magic Defense up'},
	{'Voidance', 784, 17, 'Evasion up'},
	{'Attunement', 786, 38, 'Magic Evasion up'},
	{'STR', 772, 63, 'STR up'},
	{'DEX', 773, 63, 'DEX up'},
	{'VIT', 774, 63, 'VIT up'},
	{'AGI', 775, 63, 'AGI up'},
	{'INT', 776, 63, 'INT up'},
	{'MND', 777, 63, 'MND up'},
	{'CHR', 778, 63, 'CHR up'},
	{'Frailty', 788, 147, 'enemy Defense down', true},
	{'Malaise', 790, 174, 'enemy Magic Defense down', true},
	{'Torpor', 792, 101, 'enemy Evasion down', true},
	{'Languor', 794, 124, 'enemy Magic Evasion down', true},
	{'Wilt', 787, 161, 'enemy Attack down', true},
	{'Fade', 789, 186, 'enemy Magic Attack down', true},
	{'Slip', 791, 112, 'enemy Accuracy down', true},
	{'Vex', 793, 136, 'enemy Magic Accuracy down', true},
	{'Slow', 795, 94, 'slows enemies', true},
	{'Paralysis', 796, 107, 'paralyzes enemies', true},
	{'Gravity', 797, 174, 'weighs enemies down', true},
	{'Poison', 769, 12, 'poisons enemies', true},
}
core.SPELL = {}
for _, s in ipairs(core.SPELLS) do
	core.SPELL[s[1]] = {name = s[1], id = s[2], mp = s[3], about = s[4], debuff = s[5] or false}
end

-- Subjobs used to reset Entrust, best first (the ones that keep your MP up)
core.SWAP_JOBS = {'RDM', 'WHM', 'BLM', 'SCH', 'SMN', 'DRK', 'WAR', 'NIN', 'DNC', 'MNK', 'THF'}

function core.swap_job(main, sub, levels, home)
	if home and home ~= sub and home ~= main then return home end
	for _, j in ipairs(core.SWAP_JOBS) do
		if j ~= main and j ~= sub and (levels[j] or 0) > 0 then return j end
	end
end

function core.clean_name(s)
	s = (s or ''):gsub('^%s+', ''):gsub('%s+$', ''):gsub('%s+', ' ')
	if s == '' or #s > 24 or s:find('[^%w %-_]') then return nil end
	return s
end

function core.find(plans, name)
	name = (name or ''):lower()
	for k, p in ipairs(plans) do if p.name:lower() == name then return p, k end end
	return nil
end

function core.clock(sec)
	sec = math.max(0, math.floor(sec))
	return ('%d:%02d'):format(math.floor(sec / 60), sec % 60)
end

--------------------------------------------------------------------------------------------------
-- Saved plans. A plan is {name, me = spell or nil, rows = {{job, spell}, ...}}, in casting order.
--   [Ongo]
--   me=Acumen
--   SCH=Refresh
--------------------------------------------------------------------------------------------------
function core.encode(plans)
	local out = {}
	for _, p in ipairs(plans) do
		out[#out + 1] = '[' .. p.name .. ']'
		if p.me then out[#out + 1] = 'me=' .. p.me end
		for _, r in ipairs(p.rows) do out[#out + 1] = r.job .. '=' .. (r.spell or '') end
	end
	return table.concat(out, '\n') .. '\n'
end

function core.decode(s)
	local plans, cur = {}, nil
	for line in ((s or '') .. '\n'):gmatch('(.-)\r?\n') do
		local head = core.clean_name(line:match('^%s*%[(.-)%]%s*$'))
		if head then
			cur = nil
			if not core.find(plans, head) then cur = {name = head, rows = {}}; plans[#plans + 1] = cur end
		elseif cur then
			local k, v = line:match('^%s*(%a+)%s*=%s*(%a*)%s*$')
			if k == 'me' then cur.me = core.SPELL[v] and v or nil
			elseif k and core.JOB_ID[k] and #cur.rows < core.MAX_ROWS then
				cur.rows[#cur.rows + 1] = {job = k, spell = core.SPELL[v] and v or nil}
			end
		end
	end
	return plans
end

--------------------------------------------------------------------------------------------------
-- Who gets each row. party = {{name, job (or nil)}, ...} without you, in party order.
-- Picks you made by hand (row.who) come first. Two rows with the same job go to two different people.
-- Returns {[row] = member}.
--------------------------------------------------------------------------------------------------
function core.match(rows, party)
	local got, used = {}, {}
	for _, r in ipairs(rows) do
		if r.who then
			for _, m in ipairs(party) do
				if m.name == r.who and not used[m.name] then got[r] = m; used[m.name] = true break end
			end
		end
	end
	for _, r in ipairs(rows) do
		if not got[r] then
			for _, m in ipairs(party) do
				if m.job == r.job and not used[m.name] then got[r] = m; used[m.name] = true break end
			end
		end
	end
	return got
end

-- Next choice when a Who box is clicked: automatic -> each party member -> automatic
function core.next_who(row, party)
	local at = 0
	for k, m in ipairs(party) do if m.name == row.who then at = k end end
	local m = party[at + 1]
	return m and m.name or nil
end

-- Add a row for everyone whose job isn't in the plan yet. Returns how many were added.
function core.fill(plan, party)
	local got, taken, n = core.match(plan.rows, party), {}, 0
	for _, m in pairs(got) do taken[m.name] = true end
	for _, m in ipairs(party) do
		if m.job and not taken[m.name] and #plan.rows < core.MAX_ROWS then
			plan.rows[#plan.rows + 1] = {job = m.job}
			n = n + 1
		end
	end
	return n
end

return core
