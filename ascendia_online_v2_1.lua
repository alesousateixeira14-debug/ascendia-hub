--[[
    ═══════════════════════════════════════════════════════════
     ASCENDIA ONLINE — ZYON HUB v2.1  (fixed)
    ═══════════════════════════════════════════════════════════
     • Auto Quest  → pega, teleporta pro mob da missão, mata, entrega
     • Auto Farm   → teleporta instantâneo pro mob da QUEST
     • Auto Miniboss / Boss / Raid
     • Auto All Skill → todas as skills MENOS transformações
     • Menu de Teleport (waypoints + NPC da quest + coord manual)
     • Safety embutido (jitter, cooldowns, limites humanos)
     • ESP · Noclip · Speed · Anti-AFK · aba Debug
    ─────────────────────────────────────────────────────────
     EXECUTOR REAL: sem libs externas, tudo em pcall,
     getgenv/setclipboard/keypress só com checagem, PC + mobile.
     Sem `goto` (Luau não suporta).
    ═══════════════════════════════════════════════════════════
]]

--═══════════════════════════════════════════════════════════
-- 0. COMPAT / EXECUTOR REAL
--═══════════════════════════════════════════════════════════
local function safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then warn("[Zyon] " .. tostring(err)) end
    return ok, err
end

local GENV = (type(getgenv) == "function") and getgenv() or {}

local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local TweenService      = game:GetService("TweenService")
local Workspace         = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui        = game:GetService("StarterGui")
local VirtualInputMgr   = game:GetService("VirtualInputManager")

local LP = Players.LocalPlayer

local function notify(t, x)
    safe(function()
        StarterGui:SetCore("SendNotification", { Title = t or "Zyon Hub", Text = tostring(x or ""), Duration = 4 })
    end)
    warn("[Zyon] " .. tostring(t) .. ": " .. tostring(x))
end

--═══════════════════════════════════════════════════════════
-- 1. CONFIG
--═══════════════════════════════════════════════════════════
local Config = {
    AutoQuest = false, QuestTP = true, AutoTurnIn = true,
    AutoFarm = false, FarmMode = "Nearest", FarmRange = 50, QuestFarmOnly = true,
    AutoMiniBoss = false, BossOnly = false,
    AutoAllSkill = true, SkipTransform = true, SkillGap = 0.55,
    AutoAttack = true, AutoLoot = false,
    Noclip = false, WalkSpeed = 16, JumpPower = 50, AntiAFK = true,
    ESP = false, ESPBoss = false, ESPPlayers = false,
    SafetyOn = true, TPCooldown = 0.6, AttackMin = 0.28, AttackMax = 0.42,
    Jitter = true, MaxSkillsBeat = 2,
}

--═══════════════════════════════════════════════════════════
-- 2. SAFETY / HUMANIZAÇÃO
--═══════════════════════════════════════════════════════════
local S = { lastTP = 0, lastAtk = 0, skillSlot = {}, skillsBeat = 0, beatAt = 0 }

local function humanGap(min, max)
    if not Config.Jitter or not Config.SafetyOn then return min end
    if max < min then max = min end
    return min + math.random() * (max - min)
end
local function wantTP()
    if not Config.SafetyOn then return true end
    return (tick() - S.lastTP) >= Config.TPCooldown
end
local function markTP() S.lastTP = tick() end
local function wantAtk()
    if not Config.SafetyOn then return true end
    return (tick() - S.lastAtk) >= humanGap(Config.AttackMin, Config.AttackMax)
end
local function markAtk() S.lastAtk = tick() end
local function skillBudgetOK()
    if not Config.SafetyOn then return true end
    if tick() - S.beatAt > 1 then S.beatAt = tick(); S.skillsBeat = 0 end
    if S.skillsBeat >= Config.MaxSkillsBeat then return false end
    S.skillsBeat = S.skillsBeat + 1
    return true
end

--═══════════════════════════════════════════════════════════
-- 3. CHARACTER
--═══════════════════════════════════════════════════════════
local function getChar() return LP.Character or LP.CharacterAdded:Wait() end
local function getHRP() local c = getChar(); return c and c:FindFirstChild("HumanoidRootPart") end
local function getHum() local c = getChar(); return c and c:FindFirstChildOfClass("Humanoid") end
local function isAlive(m)
    if not m or not m:IsA("Model") then return false end
    local h = m:FindFirstChildOfClass("Humanoid")
    return h and h.Health > 0 and m:FindFirstChild("HumanoidRootPart") ~= nil
end
local function rootOf(m)
    if not m then return nil end
    return m:FindFirstChild("HumanoidRootPart") or m:FindFirstChildWhichIsA("BasePart")
end
local function dist(a, b)
    if not a or not b then return math.huge end
    return (a.Position - b.Position).Magnitude
end

--═══════════════════════════════════════════════════════════
-- 4. INPUT (fallbacks de executor real)
--═══════════════════════════════════════════════════════════
local function pressKey(keycode)
    if type(keypress) == "function" and type(keyrelease) == "function" then
        safe(function()
            keypress(keycode)
            task.wait(0.05)
            keyrelease(keycode)
        end)
        return true
    end
    safe(function()
        VirtualInputMgr:SendKeyEvent(true, keycode, false, game)
        task.wait(0.05)
        VirtualInputMgr:SendKeyEvent(false, keycode, false, game)
    end)
    return true
end

local function clickMouse()
    if type(mouse1click) == "function" then
        safe(mouse1click)
        return
    end
    safe(function()
        VirtualInputMgr:SendMouseButtonEvent(0, 0, 0, true, game, 1)
        task.wait(0.04)
        VirtualInputMgr:SendMouseButtonEvent(0, 0, 0, false, game, 1)
    end)
end

--═══════════════════════════════════════════════════════════
-- 5. TELEPORT
--═══════════════════════════════════════════════════════════
local function teleportTo(pos, instant, force)
    local hrp = getHRP()
    if not hrp then return false end
    if not force and not wantTP() then return false end
    local target = CFrame.new(pos + Vector3.new(0, 3, 0))
    if instant then
        hrp.CFrame = target
    else
        local tw = TweenService:Create(hrp, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { CFrame = target })
        tw:Play(); tw.Completed:Wait()
    end
    markTP()
    return true
end

--═══════════════════════════════════════════════════════════
-- 6. REMOTES
--═══════════════════════════════════════════════════════════
local REMOTE_CACHE = {}
local REMOTE_SETS = {
    attack = { "attack", "hit", "damage", "combat", "slash", "melee", "swing", "punch", "damageplayer" },
    skill  = { "skill", "ability", "cast", "spell", "use", "activate", "skillkey" },
    quest  = { "quest", "mission", "task", "accept", "complete", "turnin", "dialogue" },
    loot   = { "pickup", "loot", "collect", "grab", "item", "drop", "pickupitem" },
}
local function scanRemote(folder, kw)
    for _, v in ipairs(folder:GetChildren()) do
        if v:IsA("RemoteEvent") or v:IsA("RemoteFunction") then
            local n = string.lower(v.Name)
            for _, k in ipairs(kw) do
                if n:find(k) then return v end
            end
        end
    end
    return nil
end
local function getRemote(kind)
    if REMOTE_CACHE[kind] then return REMOTE_CACHE[kind] end
    local r = scanRemote(ReplicatedStorage, REMOTE_SETS[kind] or {})
        or scanRemote(Workspace, REMOTE_SETS[kind] or {})
    REMOTE_CACHE[kind] = r
    return r
end
local function fireRemote(kind, ...)
    local r = getRemote(kind)
    if not r then return false end
    return safe(function(...)
        if r:IsA("RemoteFunction") then r:InvokeServer(...)
        else r:FireServer(...) end
    end, ...)
end

--═══════════════════════════════════════════════════════════
-- 7. SKILLS (todas MENOS transformações)
--═══════════════════════════════════════════════════════════
local TRANSFORM_HINTS = {
    "transform", "transformation", "awaken", "awakening", "awake",
    "form", "mode", "state", "ultimate form", "final form",
    "bankai", "sage mode", "kcm", "sisui",
}
local function isTransformSkill(name)
    local n = string.lower(tostring(name or ""))
    for _, h in ipairs(TRANSFORM_HINTS) do
        if n:find(h) then return true end
    end
    return false
end

local function detectSkills()
    local skills = {}
    safe(function()
        local pg = LP:FindFirstChild("PlayerGui")
        if not pg then return end
        for _, gui in ipairs(pg:GetDescendants()) do
            if gui:IsA("ImageButton") or gui:IsA("TextButton") then
                local txt = ""
                safe(function() txt = gui.Text or "" end)
                local n = gui.Name .. " " .. txt
                local slot = gui:GetAttribute("Slot") or gui:GetAttribute("SlotIndex") or gui:GetAttribute("Key")
                if slot and not isTransformSkill(n) then
                    table.insert(skills, { slot = tonumber(slot) or #skills + 1, name = n })
                end
            end
        end
    end)
    if #skills == 0 then
        for i = 1, 6 do table.insert(skills, { slot = i, name = "skill" .. i }) end
    end
    return skills
end

local SKILLS = detectSkills()

local function useSkill(slot)
    local code = Enum.KeyCode[tostring(slot)]
    if code then pressKey(code) end
    fireRemote("skill", slot)
end

local function castAllSkills()
    if not Config.AutoAllSkill then return end
    if not skillBudgetOK() then return end
    for _, s in ipairs(SKILLS) do
        if not (Config.SkipTransform and isTransformSkill(s.name)) then
            local now = tick()
            local last = S.skillSlot[s.slot] or 0
            if (now - last) >= (Config.SkillGap + math.random() * 0.15) then
                S.skillSlot[s.slot] = now
                useSkill(s.slot)
                task.wait(0.05)
            end
        end
    end
end

--═══════════════════════════════════════════════════════════
-- 8. ATAQUE
--═══════════════════════════════════════════════════════════
local function clickAttack(target)
    if not Config.AutoAttack then return end
    if not wantAtk() then return end
    if target and isAlive(target) then
        if fireRemote("attack", target) then markAtk(); return end
    end
    clickMouse()
    markAtk()
end

--═══════════════════════════════════════════════════════════
-- 9. MOB / BOSS (sem goto — Luau não suporta)
--═══════════════════════════════════════════════════════════
local BOSS_HINTS = { "boss", "mini", "raid", "world", "elite", "king", "lord", "dragon", "titan", "guardian" }
local MOB_HINTS  = {
    "mob", "enemy", "monster", "hostile", "slime", "golem", "bandit", "wolf",
    "zombie", "guard", "raider", "beast", "cultist", "wraith", "scorpion",
    "spider", "skeleton", "orc", "troll", "goblin", "fiend", "phantom",
}
local SAFE_NPC = { "quest", "mission", "merchant", "shop", "npc", "guide", "vendor", "elder" }

local function hasHint(name, hints)
    local n = string.lower(tostring(name or ""))
    for _, h in ipairs(hints) do
        if n:find(h) then return true end
    end
    return false
end

local function isBoss(m)
    if hasHint(m.Name, BOSS_HINTS) then return true end
    local p = m.Parent
    if p and hasHint(p.Name, BOSS_HINTS) then return true end
    return m:GetAttribute("IsBoss") ~= nil or m:GetAttribute("Boss") ~= nil
end

local function isMob(m)
    if not m or not m:IsA("Model") then return false end
    if m == LP.Character then return false end
    if not isAlive(m) then return false end
    if hasHint(m.Name, SAFE_NPC) then return false end
    if hasHint(m.Name, MOB_HINTS) then return true end
    if m:GetAttribute("Hostile") ~= nil or m:GetAttribute("IsEnemy") ~= nil then return true end
    local p = m.Parent
    if p and hasHint(p.Name, MOB_HINTS) then return true end
    local h = m:FindFirstChildOfClass("Humanoid")
    if h and not Players:GetPlayerFromCharacter(m) then return true end
    return false
end

local function scanMobs(parent, out, filter)
    for _, v in ipairs(parent:GetChildren()) do
        if v:IsA("Model") then
            if isMob(v) and (not filter or filter(v)) then
                table.insert(out, v)
            else
                scanMobs(v, out, filter)
            end
        elseif v:IsA("Folder") then
            scanMobs(v, out, filter)
        end
    end
end

local function getAllMobs() local o = {}; safe(scanMobs, Workspace, o, nil); return o end
local function getBosses()  local o = {}; safe(scanMobs, Workspace, o, isBoss); return o end

--═══════════════════════════════════════════════════════════
-- 10. QUEST (lê a UI do jogo)
--═══════════════════════════════════════════════════════════
local Quest = { active = false, target = "", need = 0, done = 0 }

local function readQuestUI()
    local found = nil
    safe(function()
        local pg = LP:FindFirstChild("PlayerGui")
        if not pg then return end
        for _, gui in ipairs(pg:GetDescendants()) do
            if gui:IsA("TextLabel") or gui:IsA("TextButton") then
                local t = ""
                safe(function() t = gui.Text or "" end)
                if t ~= "" and #t < 120 then
                    local lt = string.lower(t)
                    local isStatus = lt:find("hp") or lt:find("health") or lt:find("mana")
                        or lt:find("exp") or lt:find("stamina") or lt:find("shield")
                    if not isStatus then
                        local name, n, d = t:match("^(.-)%s*(%d+)%s*/%s*(%d+)%s*$")
                        if name and #name > 1 and not hasHint(name, { "quest", "level", "floor" }) then
                            found = { target = name, done = tonumber(n), need = tonumber(d) }
                            break
                        end
                        local cnt, nm = t:match("(%d+)%s*[xX]%s*([%w%s'%-]+)")
                        if cnt and nm and #nm > 2 then
                            found = { target = nm:gsub("%s+$", ""), done = 0, need = tonumber(cnt) }
                        end
                    end
                end
            end
        end
    end)
    return found
end

local function updateQuest()
    local ui = readQuestUI()
    if ui then
        Quest.active = true; Quest.target = ui.target
        Quest.done = ui.done; Quest.need = ui.need
    else
        Quest.active = false; Quest.target = ""; Quest.done = 0; Quest.need = 0
    end
end

local function findQuestMob()
    if not Quest.active or Quest.target == "" then return nil end
    local want = string.lower(Quest.target)
    local my = getHRP()
    if not my then return nil end
    local best, bestD = nil, math.huge
    for _, m in ipairs(getAllMobs()) do
        local n = string.lower(m.Name)
        if n:find(want) or (#want > 3 and want:find(n)) then
            local r = rootOf(m)
            if r then
                local d = dist(my.Position, r.Position)
                if d < bestD then best, bestD = m, d end
            end
        end
    end
    return best
end

local function findQuestNPC()
    local my = getHRP()
    if not my then return nil end
    local best, bestD = nil, math.huge
    safe(function()
        for _, v in ipairs(Workspace:GetDescendants()) do
            if v:IsA("Model") and v ~= LP.Character and isAlive(v) then
                if hasHint(v.Name, { "quest", "mission", "npc", "giver", "board" }) then
                    local r = rootOf(v)
                    if r then
                        local d = dist(my.Position, r.Position)
                        if d < bestD then best, bestD = v, d end
                    end
                end
            end
        end
    end)
    return best
end

--═══════════════════════════════════════════════════════════
-- 11. FARM (escolha de alvo)
--═══════════════════════════════════════════════════════════
local function pickTarget()
    local my = getHRP()
    if not my then return nil end

    if Config.QuestFarmOnly or Config.AutoQuest then
        local qm = findQuestMob()
        if qm then return qm end
    end

    if Config.AutoMiniBoss then
        for _, b in ipairs(getBosses()) do
            local r = rootOf(b)
            if r and dist(my.Position, r.Position) <= Config.FarmRange * 2 then
                return b
            end
        end
    end

    local inR = {}
    for _, m in ipairs(getAllMobs()) do
        local ok = true
        if Config.BossOnly and not isBoss(m) then ok = false end
        if ok then
            local r = rootOf(m)
            if r and dist(my.Position, r.Position) <= Config.FarmRange then
                table.insert(inR, m)
            end
        end
    end
    if #inR == 0 then return nil end

    if Config.FarmMode == "Nearest" then
        table.sort(inR, function(a, b)
            return dist(my.Position, rootOf(a).Position) < dist(my.Position, rootOf(b).Position)
        end)
        return inR[1]
    end
    local best, bv = nil, Config.FarmMode == "HighestHP" and -math.huge or math.huge
    for _, m in ipairs(inR) do
        local h = m:FindFirstChildOfClass("Humanoid")
        if h then
            if Config.FarmMode == "HighestHP" then
                if h.Health > bv then best, bv = m, h.Health end
            else
                if h.Health < bv then best, bv = m, h.Health end
            end
        end
    end
    return best or inR[1]
end

--═══════════════════════════════════════════════════════════
-- 12. AUTO QUEST (ciclo completo)
--═══════════════════════════════════════════════════════════
local function questMoveTo(pos)
    local hrp = getHRP()
    if not hrp then return false end
    if dist(hrp.Position, pos) > 8 then
        return teleportTo(pos, true, true) -- TP da quest é forçado
    end
    return true
end

local function questTurnIn()
    if not Config.AutoTurnIn then return end
    local npc = findQuestNPC()
    if not npc then return end
    local nr = rootOf(npc)
    if not nr then return end
    if questMoveTo(nr.Position) then task.wait(0.4) end
    fireRemote("quest", "complete", npc)
    fireRemote("quest", "turnin", npc)
    fireRemote("quest", npc)
    local cd = npc:FindFirstChildWhichIsA("ClickDetector")
    if cd then safe(function() cd:FireClick() end) end
end

local function questAccept()
    local npc = findQuestNPC()
    if not npc then return end
    local nr = rootOf(npc)
    if not nr then return end
    if questMoveTo(nr.Position) then task.wait(0.4) end
    fireRemote("quest", "accept", npc)
    fireRemote("quest", npc)
    local cd = npc:FindFirstChildWhichIsA("ClickDetector")
    if cd then safe(function() cd:FireClick() end) end
end

local questTick = 0
local function autoQuestLoop(dt)
    if not Config.AutoQuest then return end
    questTick = questTick + dt
    if questTick < 1.5 then return end
    questTick = 0

    updateQuest()

    if not Quest.active then questAccept(); return end
    if Quest.need > 0 and Quest.done >= Quest.need then questTurnIn(); return end

    local qm = findQuestMob()
    if qm and Config.QuestTP then
        local r = rootOf(qm)
        if r then
            local hrp = getHRP()
            if hrp and dist(hrp.Position, r.Position) > 14 then
                teleportTo(r.Position, true, true)
                task.wait(0.1)
            end
        end
    end
end

--═══════════════════════════════════════════════════════════
-- 13. LOOT
--═══════════════════════════════════════════════════════════
local function autoLoot()
    if not Config.AutoLoot then return end
    local hrp = getHRP()
    if not hrp then return end
    safe(function()
        for _, v in ipairs(Workspace:GetDescendants()) do
            if v:IsA("BasePart") then
                local n = string.lower(v.Name)
                if n:find("drop") or n:find("coin") or n:find("orb")
                    or n:find("loot") or n:find("shard") or n:find("item") then
                    if dist(hrp.Position, v.Position) <= Config.FarmRange then
                        fireRemote("loot", v)
                    end
                end
            end
        end
    end)
end

--═══════════════════════════════════════════════════════════
-- 14. ESP
--═══════════════════════════════════════════════════════════
local espCache = {}
local function clearESP()
    for _, e in ipairs(espCache) do safe(function() e:Destroy() end) end
    espCache = {}
end
local function addESP(model, color, label)
    if not model then return end
    local hl = Instance.new("Highlight")
    hl.FillColor = color; hl.OutlineColor = Color3.new(1, 1, 1)
    hl.FillTransparency = 0.6; hl.OutlineTransparency = 0
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Parent = model
    table.insert(espCache, hl)
    if label then
        local bb = Instance.new("BillboardGui")
        bb.Size = UDim2.new(0, 180, 0, 40)
        bb.StudsOffset = Vector3.new(0, 3.2, 0)
        bb.AlwaysOnTop = true
        local tl = Instance.new("TextLabel")
        tl.Size = UDim2.new(1, 0, 1, 0); tl.BackgroundTransparency = 1
        tl.Text = label; tl.TextColor3 = color
        tl.TextStrokeTransparency = 0; tl.Font = Enum.Font.GothamBold
        tl.TextScaled = true; tl.Parent = bb
        local head = model:FindFirstChild("Head") or rootOf(model)
        if head then bb.Parent = head end
        table.insert(espCache, bb)
    end
end
local function refreshESP()
    clearESP()
    if not (Config.ESP or Config.ESPBoss or Config.ESPPlayers) then return end
    for _, m in ipairs(getAllMobs()) do
        if Config.ESPBoss and isBoss(m) then
            addESP(m, Color3.fromRGB(255, 60, 60), "👑 " .. m.Name)
        elseif Config.ESP then
            addESP(m, Color3.fromRGB(255, 220, 60), m.Name)
        end
    end
    if Config.ESPPlayers then
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LP and p.Character and isAlive(p.Character) then
                addESP(p.Character, Color3.fromRGB(80, 160, 255), p.Name)
            end
        end
    end
end

--═══════════════════════════════════════════════════════════
-- 15. NOCLIP / ANTI-AFK / STATS
--═══════════════════════════════════════════════════════════
local noclipConn
local function setNoclip(on)
    if noclipConn then noclipConn:Disconnect(); noclipConn = nil end
    if not on then return end
    noclipConn = RunService.Stepped:Connect(function()
        local c = LP.Character
        if not c then return end
        for _, p in ipairs(c:GetDescendants()) do
            if p:IsA("BasePart") and p.CanCollide then p.CanCollide = false end
        end
    end)
end

local afkConn
local function setAntiAFK(on)
    if afkConn then afkConn:Disconnect(); afkConn = nil end
    if not on then return end
    local vu = game:GetService("VirtualUser")
    afkConn = LP.Idled:Connect(function()
        safe(function()
            vu:CaptureController()
            vu:ClickButton2(Vector2.new(0, 0))
        end)
    end)
end

local function applyStats()
    local h = getHum()
    if not h then return end
    h.WalkSpeed = Config.WalkSpeed
    h.JumpPower = Config.JumpPower
    h.UseJumpPower = true
end

--═══════════════════════════════════════════════════════════
-- 16. WAYPOINTS
--═══════════════════════════════════════════════════════════
local function detectWaypoints()
    local wps = {}
    safe(function()
        for _, v in ipairs(Workspace:GetDescendants()) do
            if v:IsA("BasePart") then
                local n = string.lower(v.Name)
                if n:find("spawn") or n:find("town") or n:find("village")
                    or n:find("hub") or n:find("lobby") or n:find("floor")
                    or n:find("dungeon") or n:find("arena") or n:find("camp")
                    or n:find("portal") or n:find("shrine") or n:find("safe") then
                    table.insert(wps, { name = v.Name, pos = v.Position })
                end
            elseif v:IsA("Model") then
                local n = string.lower(v.Name)
                if n:find("spawn") or n:find("town") or n:find("portal") then
                    local r = rootOf(v)
                    if r then table.insert(wps, { name = v.Name, pos = r.Position }) end
                end
            end
        end
    end)
    local seen, out = {}, {}
    for _, w in ipairs(wps) do
        if not seen[w.name] then seen[w.name] = true; table.insert(out, w) end
    end
    return out
end

local WAYPOINTS = detectWaypoints()

--═══════════════════════════════════════════════════════════
-- 17. DIAGNÓSTICO
--═══════════════════════════════════════════════════════════
local function buildDiagnosis()
    local L = {}
    local execName = "desconhecido"
    if type(identifyexecutor) == "function" then
        local ok, a, b = pcall(identifyexecutor)
        if ok then execName = tostring(a or "") .. (b and (" " .. tostring(b)) or "") end
    end
    table.insert(L, "Executor: " .. execName)
    local ra, rs, rq = getRemote("attack"), getRemote("skill"), getRemote("quest")
    table.insert(L, "Atk remote: " .. (ra and ra.Name or "NÃO achou"))
    table.insert(L, "Skill remote: " .. (rs and rs.Name or "NÃO achou"))
    table.insert(L, "Quest remote: " .. (rq and rq.Name or "NÃO achou"))
    table.insert(L, "Mobs no mapa: " .. #getAllMobs())
    table.insert(L, "Bosses: " .. #getBosses())
    table.insert(L, "Skills: " .. #SKILLS .. " (" .. (Config.SkipTransform and "sem transformação" or "com tudo") .. ")")
    updateQuest()
    table.insert(L, "Quest UI: " .. (Quest.active and (Quest.target .. " " .. Quest.done .. "/" .. Quest.need) or "não leu"))
    table.insert(L, "NPC quest: " .. (findQuestNPC() and "achou" or "não achou"))
    table.insert(L, "Waypoints: " .. #WAYPOINTS)
    table.insert(L, "keypress: " .. (type(keypress) == "function" and "sim" or "não (usa VIM)"))
    table.insert(L, "mouse1click: " .. (type(mouse1click) == "function" and "sim" or "não (usa VIM)"))
    return table.concat(L, "\n")
end

--═══════════════════════════════════════════════════════════
-- 18. GUI
--═══════════════════════════════════════════════════════════
local function createWindow()
    if GENV.ZyonAscendia then safe(function() GENV.ZyonAscendia:Destroy() end) end

    local gui = Instance.new("ScreenGui")
    gui.Name = "ZyonAscendia"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local ok = pcall(function() gui.Parent = game:GetService("CoreGui") end)
    if not ok or not gui.Parent then
        gui.Parent = LP:WaitForChild("PlayerGui")
    end

    local main = Instance.new("Frame")
    main.Size = UDim2.new(0, 580, 0, 420)
    main.Position = UDim2.new(0.5, -290, 0.5, -210)
    main.BackgroundColor3 = Color3.fromRGB(16, 16, 22)
    main.BorderSizePixel = 0
    main.ClipsDescendants = true
    main.Parent = gui
    Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(120, 90, 255); stroke.Thickness = 1.5; stroke.Parent = main

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -44, 0, 40)
    title.Position = UDim2.new(0, 14, 0, 0)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.GothamBlack; title.TextSize = 17
    title.TextColor3 = Color3.new(1, 1, 1)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Text = "ZYON HUB  ·  ASCENDIA ONLINE"
    title.Parent = main

    local close = Instance.new("TextButton")
    close.Size = UDim2.new(0, 28, 0, 28)
    close.Position = UDim2.new(1, -36, 0, 6)
    close.BackgroundColor3 = Color3.fromRGB(220, 70, 70)
    close.Text = "X"; close.TextColor3 = Color3.new(1, 1, 1)
    close.Font = Enum.Font.GothamBold; close.TextSize = 14
    close.Parent = main
    Instance.new("UICorner", close).CornerRadius = UDim.new(0, 6)

    local tabs = { "Quest", "Farm", "Skills", "Teleport", "Player", "Visual", "Safety", "Debug" }
    local tabBtns, pages = {}, {}

    local tabBar = Instance.new("Frame")
    tabBar.Size = UDim2.new(1, -20, 0, 30)
    tabBar.Position = UDim2.new(0, 10, 0, 44)
    tabBar.BackgroundTransparency = 1
    tabBar.Parent = main
    local tlay = Instance.new("UIListLayout")
    tlay.FillDirection = Enum.FillDirection.Horizontal
    tlay.Padding = UDim.new(0, 4); tlay.Parent = tabBar

    for i, name in ipairs(tabs) do
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(0, 66, 1, 0)
        b.BackgroundColor3 = (i == 1) and Color3.fromRGB(120, 90, 255) or Color3.fromRGB(32, 32, 42)
        b.Text = name; b.TextColor3 = Color3.new(1, 1, 1)
        b.Font = Enum.Font.GothamSemibold; b.TextSize = 11
        b.Parent = tabBar
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
        tabBtns[i] = b

        local page = Instance.new("ScrollingFrame")
        page.Size = UDim2.new(1, -20, 1, -90)
        page.Position = UDim2.new(0, 10, 0, 82)
        page.BackgroundTransparency = 1; page.BorderSizePixel = 0
        page.ScrollBarThickness = 4
        page.AutomaticCanvasSize = Enum.AutomaticSize.Y
        page.CanvasSize = UDim2.new(0, 0, 0, 0)
        page.Visible = (i == 1); page.Parent = main
        local pl = Instance.new("UIListLayout")
        pl.Padding = UDim.new(0, 6); pl.SortOrder = Enum.SortOrder.LayoutOrder; pl.Parent = page
        pages[i] = page

        b.MouseButton1Click:Connect(function()
            for j, p in ipairs(pages) do p.Visible = (j == i) end
            for j, bb in ipairs(tabBtns) do
                bb.BackgroundColor3 = (j == i) and Color3.fromRGB(120, 90, 255) or Color3.fromRGB(32, 32, 42)
            end
        end)
    end

    local function toggle(parent, label, key, order)
        local f = Instance.new("Frame")
        f.Size = UDim2.new(1, 0, 0, 34); f.BackgroundColor3 = Color3.fromRGB(26, 26, 36)
        f.LayoutOrder = order; f.Parent = parent
        Instance.new("UICorner", f).CornerRadius = UDim.new(0, 6)
        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, -60, 1, 0); l.Position = UDim2.new(0, 12, 0, 0)
        l.BackgroundTransparency = 1; l.Font = Enum.Font.Gotham; l.TextSize = 13
        l.TextColor3 = Color3.fromRGB(230, 230, 230)
        l.TextXAlignment = Enum.TextXAlignment.Left; l.Text = label; l.Parent = f
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(0, 44, 0, 22); b.Position = UDim2.new(1, -56, 0.5, -11)
        b.Font = Enum.Font.GothamBold; b.TextSize = 12; b.Parent = f
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
        local function paint()
            local on = Config[key]
            b.Text = on and "ON" or "OFF"
            b.BackgroundColor3 = on and Color3.fromRGB(60, 190, 110) or Color3.fromRGB(90, 90, 100)
        end
        paint()
        b.MouseButton1Click:Connect(function()
            Config[key] = not Config[key]; paint()
            if key == "Noclip" then setNoclip(Config.Noclip) end
            if key == "AntiAFK" then setAntiAFK(Config.AntiAFK) end
            if key == "ESP" or key == "ESPBoss" or key == "ESPPlayers" then refreshESP() end
        end)
        return f
    end

    local function slider(parent, label, key, min, max, order, float)
        local f = Instance.new("Frame")
        f.Size = UDim2.new(1, 0, 0, 46); f.BackgroundColor3 = Color3.fromRGB(26, 26, 36)
        f.LayoutOrder = order; f.Parent = parent
        Instance.new("UICorner", f).CornerRadius = UDim.new(0, 6)
        local l = Instance.new("TextLabel")
        l.Size = UDim2.new(1, -60, 0, 20); l.Position = UDim2.new(0, 12, 0, 5)
        l.BackgroundTransparency = 1; l.Font = Enum.Font.Gotham; l.TextSize = 12
        l.TextColor3 = Color3.fromRGB(230, 230, 230)
        l.TextXAlignment = Enum.TextXAlignment.Left; l.Text = label; l.Parent = f
        local val = Instance.new("TextLabel")
        val.Size = UDim2.new(0, 56, 0, 20); val.Position = UDim2.new(1, -68, 0, 5)
        val.BackgroundTransparency = 1; val.Font = Enum.Font.GothamBold
        val.TextSize = 13; val.TextColor3 = Color3.fromRGB(160, 130, 255)
        val.Text = tostring(Config[key]); val.Parent = f
        local track = Instance.new("Frame")
        track.Size = UDim2.new(1, -24, 0, 8); track.Position = UDim2.new(0, 12, 0, 30)
        track.BackgroundColor3 = Color3.fromRGB(50, 50, 62); track.Parent = f
        Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)
        local fill = Instance.new("Frame")
        local rel0 = math.clamp((Config[key] - min) / (max - min), 0, 1)
        fill.Size = UDim2.new(rel0, 0, 1, 0)
        fill.BackgroundColor3 = Color3.fromRGB(120, 90, 255); fill.Parent = track
        Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)
        local knob = Instance.new("TextButton")
        knob.Size = UDim2.new(0, 16, 0, 16); knob.Position = UDim2.new(1, -8, 0.5, -8)
        knob.BackgroundColor3 = Color3.new(1, 1, 1); knob.Text = ""; knob.Parent = fill
        Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)
        local drag = false
        local function upd(x)
            local rel = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
            local raw = min + rel * (max - min)
            local v
            if float then
                v = math.floor(raw * 100 + 0.5) / 100
            else
                v = math.floor(raw + 0.5)
            end
            Config[key] = v
            fill.Size = UDim2.new(rel, 0, 1, 0)
            val.Text = tostring(v)
            if key == "WalkSpeed" or key == "JumpPower" then applyStats() end
        end
        knob.MouseButton1Down:Connect(function() drag = true end)
        UserInputService.InputEnded:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then drag = false end
        end)
        UserInputService.InputChanged:Connect(function(i)
            if drag and i.UserInputType == Enum.UserInputType.MouseMovement then upd(i.Position.X) end
        end)
        track.MouseButton1Click:Connect(function(p) upd(p.X) end)
        return f
    end

    local function button(parent, label, fn, order, color)
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, 0, 0, 34)
        b.BackgroundColor3 = color or Color3.fromRGB(120, 90, 255)
        b.Text = label; b.TextColor3 = Color3.new(1, 1, 1)
        b.Font = Enum.Font.GothamSemibold; b.TextSize = 13
        b.LayoutOrder = order; b.Parent = parent
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
        b.MouseButton1Click:Connect(fn)
        return b
    end

    -- QUEST
    toggle(pages[1], "Auto Quest (ciclo completo)", "AutoQuest", 1)
    toggle(pages[1], "Teleport pro mob da missão", "QuestTP", 2)
    toggle(pages[1], "Auto entregar (turn-in)", "AutoTurnIn", 3)
    button(pages[1], "Atualizar quest agora", function()
        updateQuest()
        notify("Quest", Quest.active and (Quest.target .. " (" .. Quest.done .. "/" .. Quest.need .. ")") or "Nenhuma quest lida")
    end, 4, Color3.fromRGB(60, 150, 220))
    button(pages[1], "Aceitar quest agora", function() questAccept() end, 5, Color3.fromRGB(60, 190, 110))

    -- FARM
    toggle(pages[2], "Auto Farm", "AutoFarm", 1)
    toggle(pages[2], "Só o mob da missão", "QuestFarmOnly", 2)
    toggle(pages[2], "Auto Miniboss/Boss", "AutoMiniBoss", 3)
    toggle(pages[2], "Só bosses (ignora mobs)", "BossOnly", 4)
    slider(pages[2], "Raio de farm", "FarmRange", 10, 200, 5)
    toggle(pages[2], "Auto Loot", "AutoLoot", 6)

    -- SKILLS
    toggle(pages[3], "Auto All Skill", "AutoAllSkill", 1)
    toggle(pages[3], "NÃO usar transformações", "SkipTransform", 2)
    slider(pages[3], "Gap entre skills (s)", "SkillGap", 0.1, 5, 3, true)
    button(pages[3], "Detectar skills de novo", function()
        SKILLS = detectSkills()
        notify("Skills", #SKILLS .. " skill(s) detectada(s)")
    end, 4, Color3.fromRGB(60, 150, 220))
    button(pages[3], "Testar todas as skills", function()
        task.spawn(function()
            for _, s in ipairs(SKILLS) do
                if not (Config.SkipTransform and isTransformSkill(s.name)) then
                    useSkill(s.slot); task.wait(0.3)
                end
            end
        end)
    end, 5, Color3.fromRGB(60, 190, 110))

    -- TELEPORT
    button(pages[4], "📍 Teleportar pro NPC da quest", function()
        local npc = findQuestNPC()
        if npc and rootOf(npc) then teleportTo(rootOf(npc).Position, true, true)
        else notify("Teleport", "NPC de quest não encontrado") end
    end, 1, Color3.fromRGB(60, 190, 110))
    button(pages[4], "⚔️ Teleportar pro mob da quest", function()
        updateQuest()
        local qm = findQuestMob()
        if qm and rootOf(qm) then teleportTo(rootOf(qm).Position, true, true)
        else notify("Teleport", "Mob da quest não encontrado") end
    end, 2, Color3.fromRGB(60, 190, 110))
    button(pages[4], "🔄 Detectar waypoints", function()
        WAYPOINTS = detectWaypoints()
        notify("Teleport", #WAYPOINTS .. " waypoint(s)")
    end, 3, Color3.fromRGB(60, 150, 220))

    local wpFrame = Instance.new("Frame")
    wpFrame.Size = UDim2.new(1, 0, 0, 0)
    wpFrame.AutomaticSize = Enum.AutomaticSize.Y
    wpFrame.BackgroundTransparency = 1
    wpFrame.LayoutOrder = 4
    wpFrame.Parent = pages[4]
    local wpLay = Instance.new("UIListLayout")
    wpLay.Padding = UDim.new(0, 4); wpLay.Parent = wpFrame

    local function rebuildWaypoints()
        for _, c in ipairs(wpFrame:GetChildren()) do
            if c:IsA("TextButton") then c:Destroy() end
        end
        for i, w in ipairs(WAYPOINTS) do
            local b = Instance.new("TextButton")
            b.Size = UDim2.new(1, 0, 0, 28)
            b.BackgroundColor3 = Color3.fromRGB(34, 34, 46)
            b.Text = "📍 " .. w.name
            b.TextColor3 = Color3.fromRGB(230, 230, 230)
            b.Font = Enum.Font.Gotham; b.TextSize = 12
            b.LayoutOrder = i; b.Parent = wpFrame
            Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
            b.MouseButton1Click:Connect(function()
                teleportTo(w.pos, true, false)
            end)
        end
    end
    rebuildWaypoints()

    local xin = Instance.new("TextBox")
    xin.Size = UDim2.new(0.31, 0, 0, 30); xin.Position = UDim2.new(0, 0, 0, 0)
    xin.BackgroundColor3 = Color3.fromRGB(34, 34, 46)
    xin.PlaceholderText = "X"; xin.Text = ""
    xin.TextColor3 = Color3.new(1, 1, 1); xin.Font = Enum.Font.Gotham
    xin.TextSize = 13; xin.LayoutOrder = 5; xin.Parent = pages[4]
    Instance.new("UICorner", xin).CornerRadius = UDim.new(0, 6)
    local yin = xin:Clone(); yin.PlaceholderText = "Y"; yin.Position = UDim2.new(0.34, 0, 0, 0); yin.Parent = pages[4]
    local zin = xin:Clone(); zin.PlaceholderText = "Z"; zin.Position = UDim2.new(0.68, 0, 0, 0); zin.Parent = pages[4]
    button(pages[4], "📍 Teleportar pra coord digitada", function()
        local x, y, z = tonumber(xin.Text), tonumber(yin.Text), tonumber(zin.Text)
        if x and y and z then teleportTo(Vector3.new(x, y, z), true, true)
        else notify("Teleport", "X, Y e Z precisam ser números") end
    end, 6, Color3.fromRGB(60, 190, 110))

    -- PLAYER
    toggle(pages[5], "Noclip", "Noclip", 1)
    toggle(pages[5], "Anti-AFK", "AntiAFK", 2)
    slider(pages[5], "Velocidade (WalkSpeed)", "WalkSpeed", 16, 200, 3)
    slider(pages[5], "Pulo (JumpPower)", "JumpPower", 50, 200, 4)
    button(pages[5], "Resetar personagem", function()
        local h = getHum(); if h then h.Health = 0 end
    end, 5, Color3.fromRGB(220, 80, 80))

    -- VISUAL
    toggle(pages[6], "ESP de mobs", "ESP", 1)
    toggle(pages[6], "ESP de bosses", "ESPBoss", 2)
    toggle(pages[6], "ESP de jogadores", "ESPPlayers", 3)
    button(pages[6], "Atualizar ESP", refreshESP, 4, Color3.fromRGB(60, 150, 220))

    -- SAFETY
    toggle(pages[7], "Safety / low-profile", "SafetyOn", 1)
    toggle(pages[7], "Jitter (delay humano)", "Jitter", 2)
    slider(pages[7], "Cooldown de teleport (s)", "TPCooldown", 0.1, 5, 3, true)
    slider(pages[7], "Ataque mínimo (s)", "AttackMin", 0.1, 2, 4, true)
    slider(pages[7], "Ataque máximo (s)", "AttackMax", 0.1, 2, 5, true)
    slider(pages[7], "Skills por segundo", "MaxSkillsBeat", 1, 8, 6)
    local warn = Instance.new("TextLabel")
    warn.Size = UDim2.new(1, 0, 0, 64); warn.BackgroundTransparency = 1
    warn.Font = Enum.Font.Gotham; warn.TextSize = 12
    warn.TextColor3 = Color3.fromRGB(255, 180, 80)
    warn.TextWrapped = true; warn.TextXAlignment = Enum.TextXAlignment.Left
    warn.LayoutOrder = 7
    warn.Text = "⚠️ Nenhum script é 100% anti-ban. Use valores moderados e evite conta principal."
    warn.Parent = pages[7]

    -- DEBUG
    local diagBox = Instance.new("TextLabel")
    diagBox.Size = UDim2.new(1, 0, 0, 300)
    diagBox.BackgroundColor3 = Color3.fromRGB(10, 10, 14)
    diagBox.Font = Enum.Font.Code
    diagBox.TextSize = 12
    diagBox.TextColor3 = Color3.fromRGB(120, 255, 160)
    diagBox.TextWrapped = true
    diagBox.TextXAlignment = Enum.TextXAlignment.Left
    diagBox.TextYAlignment = Enum.TextYAlignment.Top
    diagBox.Text = "Clique em 'Rodar diagnóstico'."
    diagBox.LayoutOrder = 1
    diagBox.Parent = pages[8]
    Instance.new("UICorner", diagBox).CornerRadius = UDim.new(0, 6)
    Instance.new("UIPadding", diagBox)

    button(pages[8], "🔬 Rodar diagnóstico", function()
        diagBox.Text = buildDiagnosis()
        notify("Diagnóstico", "Ver na aba Debug")
    end, 2, Color3.fromRGB(60, 150, 220))
    button(pages[8], "🔄 Re-escanear tudo", function()
        REMOTE_CACHE = {}
        SKILLS = detectSkills()
        WAYPOINTS = detectWaypoints()
        refreshESP()
        diagBox.Text = buildDiagnosis()
        notify("Zyon", "Re-escaneado")
    end, 3, Color3.fromRGB(60, 190, 110))
    button(pages[8], "Esconder / Mostrar (F4)", function()
        main.Visible = not main.Visible
    end, 4)

    -- arrastar
    local dragging, dStart, sPos
    title.Active = true; main.Active = true
    title.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true; dStart = i.Position; sPos = main.Position
        end
    end)
    UserInputService.InputChanged:Connect(function(i)
        if dragging and i.UserInputType == Enum.UserInputType.MouseMovement then
            local d = i.Position - dStart
            main.Position = UDim2.new(sPos.X.Scale, sPos.X.Offset + d.X, sPos.Y.Scale, sPos.Y.Offset + d.Y)
        end
    end)
    UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end)
    close.MouseButton1Click:Connect(function() main.Visible = false end)
    UserInputService.InputBegan:Connect(function(i, gpe)
        if gpe then return end
        if i.KeyCode == Enum.KeyCode.F4 then main.Visible = not main.Visible end
    end)

    GENV.ZyonAscendia = gui
    return gui
end

--═══════════════════════════════════════════════════════════
-- 19. LOOP PRINCIPAL
--═══════════════════════════════════════════════════════════
local farmT, questT, lootT, espT, skillT = 0, 0, 0, 0, 0

RunService.Heartbeat:Connect(function(dt)
    if Config.AutoQuest then
        questT = questT + dt
        if questT >= 1.0 then questT = 0; autoQuestLoop(dt) end
    end

    if Config.AutoFarm or Config.AutoMiniBoss then
        farmT = farmT + dt
        if farmT >= humanGap(Config.AttackMin, Config.AttackMax) then
            farmT = 0
            local target = pickTarget()
            if target then
                local hrp, r = getHRP(), rootOf(target)
                if hrp and r then
                    if dist(hrp.Position, r.Position) > (Config.FarmRange * 0.5) then
                        teleportTo(r.Position, true, false)
                    end
                    clickAttack(target)
                end
            end
        end
    end

    if Config.AutoAllSkill then
        skillT = skillT + dt
        local gap = Config.SkillGap + (Config.Jitter and math.random() * 0.15 or 0)
        if skillT >= gap then
            skillT = 0
            local target = pickTarget()
            if target and isAlive(target) then castAllSkills() end
        end
    end

    if Config.AutoLoot then
        lootT = lootT + dt
        if lootT >= 1.0 then lootT = 0; autoLoot() end
    end

    if Config.ESP or Config.ESPBoss or Config.ESPPlayers then
        espT = espT + dt
        if espT >= 5.0 then espT = 0; refreshESP() end
    end
end)

--═══════════════════════════════════════════════════════════
-- 20. INICIO (com captura de erro)
--═══════════════════════════════════════════════════════════
local bootOk, bootErr = pcall(function()
    LP.CharacterAdded:Connect(function()
        task.wait(1); applyStats()
        if Config.Noclip then setNoclip(true) end
    end)
    setAntiAFK(Config.AntiAFK)
    task.wait(1)
    applyStats()
    SKILLS = detectSkills()
    WAYPOINTS = detectWaypoints()
    createWindow()
end)

if bootOk then
    notify("Zyon Hub", "Carregado · F4 abre/fecha · aba Debug mostra diagnóstico")
else
    notify("Zyon Hub", "ERRO ao carregar: " .. tostring(bootErr))
end
