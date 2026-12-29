-- sizzles hub — with groq AI co-pilot
-- chat tab asks llama-3.3-70b (groq) about the live server:
-- best pets, who holds them, how to counter, where to strike.
-- every question auto-ships a fresh server snapshot.

local Rayfield = loadstring(game:HttpGet('https://sirius.menu/rayfield'))()

local Players = game:GetService("Players")
local RS      = game:GetService("ReplicatedStorage")
local RunSvc  = game:GetService("RunService")
local VIM     = game:GetService("VirtualInputManager")
local TS      = game:GetService("TweenService")
local UIS     = game:GetService("UserInputService")
local HTTP    = game:GetService("HttpService")
local Teleport= game:GetService("Teleport Service" or "TeleportService")

local LP = Players.LocalPlayer
local Cam = workspace.CurrentCamera
local function char() return LP.Character or LP.CharacterAdded:Wait() end
local function hrp()  return char():WaitForChild("HumanoidRootPart") end
local function hum()  return char():WaitForChild("Humanoid") end

----------------------------------------------------------------
-- state
----------------------------------------------------------------
local S = {
    autoSteal=false, stealTarget="Highest $/s", stealRange=1500, stealCooldown=1.0, stealReturn=true,
    whitelist={}, blacklist={},
    autoDefend=false, defendRange=80, defendMode="Hit", trapCooldown=2.0, autoLock=false,
    autoCollect=false,
    espPets=false, espPlayers=false, espPlots=false,
    flyOn=false, noclipOn=false, walkSpeed=16, jumpPower=50, tpSpeed=220,
    finderSort="Highest $/s", finderFilter="", finderMinVal=0, finderIgnoreMe=true, autoRefresh=true,
    webhook="", debug=false,
    learnMode=false, learnKind="steal", learnWindow=10,
    -- AI
    aiModel  = "llama-3.3-70b-versatile",
    aiKey    = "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",
    aiPrompt = "",
    aiBusy   = false,
    aiHist   = {}, -- {{role, content}, ...}
}
local tracked, conns, finderRows = {}, {}, {}
local joyVec = Vector3.zero
local function log(...) if S.debug then print("[sizzles]", ...) end end

----------------------------------------------------------------
-- remote discovery (scanner + learn — same as prior)
----------------------------------------------------------------
local HINTS = {
    steal={strong={"steal","rob","snatch","heist","yoink"}, weak={"attempt","try","take","pet"}, neg={"anti","protect","notify","effect","sound"}},
    collect={strong={"collect","claim","cashout","grabmoney","getcash","collectmoney","claimmoney"}, weak={"money","cash","income","payout"}, neg={"notify","effect","sound","gui"}},
    defend={strong={"punch","smack","hit","attack","trap","placetrap","defend","slap","shove"}, weak={"combat","damage","strike","push"}, neg={"notify","gui","sound"}},
    lock  ={strong={"lockplot","lockdoor","securelock","platelock","securebase","buylock","upgradelock","lock"}, weak={"protect","secure","door","gate"}, neg={"unlock","notify","gui"}},
    upgrade={strong={"upgrade","buyupgrade","purchase","buy","level"}, weak={"shop","buy","store"}, neg={"cancel","notify","gui"}},
}
local REMOTE_OVERRIDE, REMOTE_RANKED, REMOTE_CACHE = {}, {}, {}

local function scoreName(name, hints)
    local n = name:lower(); local s = 0
    for _,h in ipairs(hints.strong or {}) do if n:find(h,1,true) then s+=3 end end
    for _,h in ipairs(hints.weak or {}) do if n:find(h,1,true) then s+=1 end end
    for _,h in ipairs(hints.neg or {}) do if n:find(h,1,true) then s-=3 end end
    return s
end
local function allRemotes()
    local out={}; for _,root in ipairs({RS, workspace, LP, Players}) do
        for _,v in ipairs(root:GetDescendants()) do
            if v:IsA("RemoteEvent") or v:IsA("RemoteFunction") or v:IsA("BindableEvent") then table.insert(out,v) end
        end end; return out
end
local function rescan()
    REMOTE_RANKED={}
    local pool = allRemotes()
    for kind, hints in pairs(HINTS) do
        local ranked={}
        for _,rem in ipairs(pool) do
            local sc = scoreName(rem.Name, hints)
            if rem.Parent then sc += scoreName(rem.Parent.Name, hints)*0.5 end
            if sc>0 then table.insert(ranked,{remote=rem,score=sc,path=rem:GetFullName()}) end
        end
        table.sort(ranked,function(a,b) return a.score>b.score end)
        REMOTE_RANKED[kind]=ranked
    end
    REMOTE_CACHE={}
end
local function R_get(kind)
    if REMOTE_OVERRIDE[kind] and REMOTE_OVERRIDE[kind].Parent then return REMOTE_OVERRIDE[kind] end
    if REMOTE_CACHE[kind] and REMOTE_CACHE[kind].Parent then return REMOTE_CACHE[kind] end
    for _,e in ipairs(REMOTE_RANKED[kind] or {}) do
        if e.remote.Parent then REMOTE_CACHE[kind]=e.remote; return e.remote end
    end
end
local function fire(remote, ...)
    if not remote then return end
    pcall(function(...)
        if remote:IsA("RemoteEvent") or remote:IsA("BindableEvent") then remote:FireServer(...)
        else return remote:InvokeServer(...) end
    end, ...)
end

local lastFired, learnLog = {}, {}
local function guessKindFromName(name)
    local bestK, bestS = nil, 0
    for kind,hints in pairs(HINTS) do local sc=scoreName(name,hints); if sc>bestS then bestS,bestK=sc,kind end end
    return bestK, bestS
end
local nhookInstalled=false
local function installNamecallHook()
    if nhookInstalled then return end; nhookInstalled=true
    local mt=getrawmetatable(game); pcall(function() setreadonly(mt,false) end)
    local oldNC = mt.__namecall
    mt.__namecall = newcclosure(function(self, ...)
        local m = getnamecallmethod()
        if S.learnMode and (m=="FireServer" or m=="InvokeServer") then
            if typeof(self)=="Instance" and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction")) then
                local kind, sc = guessKindFromName(self.Name)
                local pk, psc = self.Parent and guessKindFromName(self.Parent.Name) or nil, 0
                local pick = (pk and psc>sc) and pk or kind
                if pick then lastFired[pick]={remote=self, t=tick()}; table.insert(learnLog,1,"["..pick.."] "..self:GetFullName()) end
            end
        end
        return oldNC(self, ...)
    end)
    pcall(function() setreadonly(mt,true) end)
end
local function startLearn(kind, secs)
    S.learnMode=true; S.learnKind=kind; installNamecallHook()
    Rayfield:Notify({Title="Learn mode", Content="do "..kind.." in-game NOW ("..secs.."s)", Duration=4})
    task.delay(secs, function()
        S.learnMode=false
        local hit = lastFired[kind]
        if hit then REMOTE_OVERRIDE[kind]=hit.remote
            Rayfield:Notify({Title="Learned "..kind, Content=hit.remote:GetFullName(), Duration=6})
        else Rayfield:Notify({Title="Learn "..kind, Content="nothing fired", Duration=4}) end
    end)
end

----------------------------------------------------------------
-- plot / pet scan
----------------------------------------------------------------
local PLOTS_FOLDER = workspace:FindFirstChild("Plots") or workspace:FindFirstChild("Bases")
                  or workspace:FindFirstChild("Tycoons") or workspace:FindFirstChild("Islands")
local PET_TAG, CASH_ATTR = "Pet", "Generation"
local function petValue(m)
    return m:GetAttribute(CASH_ATTR) or m:GetAttribute("Earnings") or m:GetAttribute("CashPerSec")
        or m:GetAttribute("Value") or 0
end
local function plotOwner(p)
    return p:GetAttribute("Owner") or p:GetAttribute("OwnerName")
        or (p:FindFirstChild("Owner") and p.Owner.Value and p.Owner.Value.Name)
end
local function iterPets()
    local out={}; if not PLOTS_FOLDER then return out end
    for _,plot in ipairs(PLOTS_FOLDER:GetChildren()) do
        local owner=plotOwner(plot)
        for _,desc in ipairs(plot:GetDescendants()) do
            if desc:IsA("Model") and (desc.Name:lower():find(PET_TAG:lower()) or desc:GetAttribute("IsPet")) then
                local root=desc.PrimaryPart or desc:FindFirstChildWhichIsA("BasePart")
                if root then table.insert(out,{model=desc,plot=plot,owner=owner or "?",root=root,value=petValue(desc)}) end
            end
        end
    end
    return out
end
local function myPlot()
    if not PLOTS_FOLDER then return end
    for _,p in ipairs(PLOTS_FOLDER:GetChildren()) do
        if plotOwner(p)==LP.Name or p:GetAttribute("OwnerUserId")==LP.UserId then return p end
    end
end

----------------------------------------------------------------
-- movement / ESP / finder / stealer / defender  (same as v3)
----------------------------------------------------------------
local flyBV, flyBG
local function stopFly() if flyBV then flyBV:Destroy();flyBV=nil end; if flyBG then flyBG:Destroy();flyBG=nil end end
local function startFly()
    stopFly(); local root=hrp()
    flyBV=Instance.new("BodyVelocity",root); flyBV.MaxForce=Vector3.new(1,1,1)*1e9
    flyBG=Instance.new("BodyGyro",root); flyBG.MaxTorque=Vector3.new(1,1,1)*1e9; flyBG.P=1e5
    conns.fly = RunSvc.RenderStepped:Connect(function()
        if not S.flyOn then stopFly() return end
        local dir=Vector3.zero
        if UIS:IsKeyDown(Enum.KeyCode.W) then dir+=Cam.CFrame.LookVector end
        if UIS:IsKeyDown(Enum.KeyCode.S) then dir-=Cam.CFrame.LookVector end
        if UIS:IsKeyDown(Enum.KeyCode.A) then dir-=Cam.CFrame.RightVector end
        if UIS:IsKeyDown(Enum.KeyCode.D) then dir+=Cam.CFrame.RightVector end
        if UIS:IsKeyDown(Enum.KeyCode.Space) then dir+=Vector3.yAxis end
        if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then dir-=Vector3.yAxis end
        dir += Cam.CFrame.LookVector * -joyVec.Z
        dir += Cam.CFrame.RightVector * joyVec.X
        dir += Vector3.yAxis * joyVec.Y
        flyBV.Velocity = dir.Magnitude>0 and dir.Unit*S.tpSpeed or Vector3.zero
        flyBG.CFrame = Cam.CFrame
    end)
end
local function noclipLoop()
    conns.noclip = RunSvc.Stepped:Connect(function()
        if not S.noclipOn then return end
        for _,p in ipairs(char():GetDescendants()) do if p:IsA("BasePart") then p.CanCollide=false end end
    end)
end
local function walkTP(cf) hrp().CFrame = cf + Vector3.new(0,3,0); task.wait() end

local function tagESP(part, text, color)
    if not part or tracked[part] then return end
    local bb=Instance.new("BillboardGui"); bb.AlwaysOnTop=true
    bb.Size=UDim2.new(0,180,0,34); bb.StudsOffset=Vector3.new(0,2.2,0); bb.Adornee=part; bb.Parent=part
    local lbl=Instance.new("TextLabel",bb); lbl.BackgroundTransparency=1; lbl.Size=UDim2.fromScale(1,1)
    lbl.TextColor3=color or Color3.new(1,1,1); lbl.TextStrokeTransparency=0
    lbl.Font=Enum.Font.GothamBold; lbl.TextScaled=true; lbl.Text=text
    tracked[part]=bb
end
local function clearESP() for p,bb in pairs(tracked) do if bb then bb:Destroy() end tracked[p]=nil end end
local function refreshESP()
    clearESP()
    if S.espPets then for _,info in ipairs(iterPets()) do
        tagESP(info.root, string.format("%s | $%s/s | %s", info.model.Name, tostring(info.value), info.owner), Color3.fromRGB(120,255,160))
    end end
    if S.espPlayers then for _,pl in ipairs(Players:GetPlayers()) do
        if pl~=LP and pl.Character then local h=pl.Character:FindFirstChild("HumanoidRootPart")
            if h then tagESP(h, pl.Name, Color3.fromRGB(255,120,120)) end end
    end end
    if S.espPlots and PLOTS_FOLDER then for _,p in ipairs(PLOTS_FOLDER:GetChildren()) do
        local prim = p:FindFirstChildWhichIsA("BasePart", true)
        if prim then tagESP(prim, "Plot: "..tostring(plotOwner(p) or "?"), Color3.fromRGB(255,220,120)) end
    end end
end

local Tabs
local function finderCandidates()
    local list, me = {}, hrp().Position
    for _,info in ipairs(iterPets()) do
        if not (S.finderIgnoreMe and info.owner==LP.Name) then
            if info.value >= S.finderMinVal then
                local f = S.finderFilter:lower()
                if f=="" or info.model.Name:lower():find(f,1,true) or info.owner:lower():find(f,1,true) then
                    info.dist = (info.root.Position-me).Magnitude
                    table.insert(list, info)
                end
            end
        end
    end
    if S.finderSort=="Highest $/s" then table.sort(list,function(a,b) return a.value>b.value end)
    elseif S.finderSort=="Closest" then table.sort(list,function(a,b) return a.dist<b.dist end)
    elseif S.finderSort=="Owner A-Z" then table.sort(list,function(a,b) return a.owner<b.owner end) end
    return list
end
local function rebuildFinder()
    for _,r in ipairs(finderRows) do pcall(function() r:Destroy() end) end
    finderRows={}; local list, shown = finderCandidates(), 0
    for i,info in ipairs(list) do
        if shown>=12 then break end; shown+=1
        table.insert(finderRows, Tabs.Finder:CreateLabel(string.format("#%d  %s  —  $%d/s  —  %s  —  %dst",
            i, info.model.Name, info.value, info.owner, math.floor(info.dist))))
        table.insert(finderRows, Tabs.Finder:CreateButton({
            Name = "   ↳ TP + Steal  ["..info.model.Name.."]",
            Callback = function() walkTP(info.root.CFrame); local r=R_get("steal"); if r then fire(r, info.model, info.plot) end end
        }))
    end
    if shown==0 then table.insert(finderRows, Tabs.Finder:CreateLabel("no pets matched")) end
end
task.spawn(function() while task.wait(3) do if S.autoRefresh then pcall(rebuildFinder) end end end)

local lastSteal, homeCF = 0, nil
local function pickStealTarget()
    local pool, me = {}, hrp().Position
    for _,info in ipairs(iterPets()) do
        if info.owner~=LP.Name then
            local okN=(#S.whitelist==0) or table.find(S.whitelist, info.model.Name)
            local bad=table.find(S.blacklist, info.model.Name)
            if okN and not bad then table.insert(pool, info) end
        end
    end
    if #pool==0 then return end
    if S.stealTarget=="Highest $/s" then table.sort(pool,function(a,b) return a.value>b.value end)
    else table.sort(pool,function(a,b) return (a.root.Position-me).Magnitude<(b.root.Position-me).Magnitude end) end
    return pool[1]
end
task.spawn(function()
    while task.wait(0.2) do
        if S.autoSteal and (tick()-lastSteal)>=S.stealCooldown then
            local tgt = pickStealTarget()
            if tgt and (tgt.root.Position-hrp().Position).Magnitude<=S.stealRange then
                if not homeCF then homeCF=hrp().CFrame end
                walkTP(tgt.root.CFrame); local r=R_get("steal"); if r then fire(r, tgt.model, tgt.plot) end
                lastSteal=tick()
                if S.stealReturn and homeCF then task.wait(0.15); walkTP(homeCF) end
            end
        end
    end
end)

local lastTrap=0
local function nearestIntruder(center)
    local best,bestD=nil,math.huge
    for _,pl in ipairs(Players:GetPlayers()) do
        if pl~=LP and pl.Character then
            local h=pl.Character:FindFirstChild("HumanoidRootPart")
            if h then local d=(h.Position-center).Magnitude
                if d<=S.defendRange and d<bestD then bestD=d; best={pl=pl,h=h} end end
        end
    end
    return best
end
task.spawn(function()
    while task.wait(0.2) do
        if S.autoDefend then
            local mine=myPlot()
            if mine then local anchor=mine:FindFirstChildWhichIsA("BasePart",true)
                if anchor then local i=nearestIntruder(anchor.Position)
                    if i then
                        if S.defendMode=="Hit" then local r=R_get("defend"); if r then fire(r, i.pl, i.h.Position) end
                        elseif S.defendMode=="Trap" and (tick()-lastTrap)>=S.trapCooldown then
                            local r=R_get("defend")
                            if r then for ang=0,360,45 do
                                local off=CFrame.new(i.h.Position)*CFrame.Angles(0,math.rad(ang),0)*CFrame.new(0,0,6)
                                fire(r, off.Position, i.pl) end
                                lastTrap=tick() end
                        end
                    end
                end
            end
        end
    end
end)
task.spawn(function()
    while task.wait(2) do
        if S.autoCollect then local r=R_get("collect"); if r then fire(r) end end
        if S.autoLock    then local r=R_get("lock");    if r then fire(r) end end
    end
end)

conns.charAdd = LP.CharacterAdded:Connect(function()
    task.wait(0.4)
    hum().WalkSpeed=S.walkSpeed; hum().JumpPower=S.jumpPower; hum().UseJumpPower=true
end)
task.defer(function() pcall(function()
    hum().WalkSpeed=S.walkSpeed; hum().JumpPower=S.jumpPower; hum().UseJumpPower=true
end) end)
LP.Idled:Connect(function()
    VIM:SendKeyEvent(true,"Space",false,game); task.wait(0.1); VIM:SendKeyEvent(false,"Space",false,game)
end)

local function post(msg)
    if S.webhook=="" then return end
    local req=(syn and syn.request) or http_request or request or (fluxus and fluxus.request); if not req then return end
    pcall(function() req({Url=S.webhook, Method="POST",
        Headers={["Content-Type"]="application/json"}, Body=HTTP:JSONEncode({content=msg})}) end)
end

----------------------------------------------------------------
-- AI CO-PILOT (Groq API)
----------------------------------------------------------------
local GROQ_URL = "https://api.groq.com/openai/v1/chat/completions"

local function serverSnapshot()
    -- compact JSON with every plot owner, every pet, value, position.
    local snap = {you = LP.Name, plots = {}}
    if PLOTS_FOLDER then
        for _,plot in ipairs(PLOTS_FOLDER:GetChildren()) do
            local owner = plotOwner(plot) or "?"
            local pets = {}
            for _,desc in ipairs(plot:GetDescendants()) do
                if desc:IsA("Model") and (desc.Name:lower():find(PET_TAG:lower()) or desc:GetAttribute("IsPet")) then
                    local root = desc.PrimaryPart or desc:FindFirstChildWhichIsA("BasePart")
                    if root then
                        table.insert(pets, {
                            name = desc.Name,
                            val  = petValue(desc),
                            pos  = {math.floor(root.Position.X), math.floor(root.Position.Y), math.floor(root.Position.Z)},
                        })
                    end
                end
            end
            table.sort(pets, function(a,b) return a.val>b.val end)
            if #pets > 0 then
                local total = 0
                for _,p in ipairs(pets) do total += (p.val or 0) end
                table.insert(snap.plots, {owner=owner, totalPerSec=total, topPets=pets})
            end
        end
    end
    table.sort(snap.plots, function(a,b) return a.totalPerSec > b.totalPerSec end)
    return snap
end

local function aiHttp(payload)
    local req = (syn and syn.request) or http_request or request or (fluxus and fluxus.request)
             or (http and http.request)
    if not req then return nil, "no HTTP function in this executor" end
    local ok, res = pcall(function()
        return req({
            Url = GROQ_URL, Method = "POST",
            Headers = {
                ["Content-Type"]  = "application/json",
                ["Authorization"] = "Bearer "..S.aiKey,
            },
            Body = HTTP:JSONEncode(payload),
        })
    end)
    if not ok or not res then return nil, "request pcall failed: "..tostring(res) end
    local body = res.Body or res.body or res
    if type(body) ~= "string" then return nil, "no body" end
    return body
end

local aiLogRows = {}
local function appendAILog(role, text)
    local line = Tabs.AI:CreateParagraph({Title = role, Content = text})
    table.insert(aiLogRows, line)
    if #aiLogRows > 16 then
        local old = table.remove(aiLogRows, 1); pcall(function() old:Destroy() end)
    end
end

local SYSTEM_PROMPT = [[
You are "Sizzles", an in-game AI co-pilot embedded in a Roblox pet-steal/defend script (Sizzles Hub, built by Olivia).
You answer questions about the CURRENT SERVER using the live JSON snapshot provided each turn.
The snapshot has: snap.you (the player's name), snap.plots (sorted by totalPerSec desc), each with owner, totalPerSec,
and topPets (name, val, pos [x,y,z]).

Rules:
- Be fast and direct. 2–6 short lines. No preamble.
- When asked "who has the best pets", list the top 3 owners by totalPerSec with their $/s and best pet.
- When asked about "weaknesses", point at the plot with highest $/s and its owner, plus coordinates of the top pet.
- When asked "who should I steal from", recommend by (value * low risk) — richest owner that is NOT snap.you.
- Never invent pets or owners. If the snapshot has none, say so.
- When relevant, suggest a tactic: "fly in from above", "snatch and return", "ring trap at plot anchor".
- Refer to the player as "you" (they are snap.you).
- Keep a little swagger. Say "absolute ollie, built by olivia" at most once per session.
]]

local function askAI(question)
    if S.aiBusy then return end
    if S.aiKey == "" then appendAILog("System","no API key set"); return end
    S.aiBusy = true
    appendAILog("You", question)

    local snap = serverSnapshot()
    local snapText = HTTP:JSONEncode(snap)
    if #snapText > 7000 then snapText = snapText:sub(1,7000).."...[truncated]" end

    table.insert(S.aiHist, {role="user", content = question})
    local messages = {
        {role="system", content = SYSTEM_PROMPT},
        {role="system", content = "LIVE SERVER SNAPSHOT (JSON):\n"..snapText},
    }
    -- keep last 8 turns of history
    local start = math.max(1, #S.aiHist - 8)
    for i=start, #S.aiHist do table.insert(messages, S.aiHist[i]) end

    task.spawn(function()
        local body, err = aiHttp({
            model = S.aiModel,
            messages = messages,
            temperature = 0.4,
            max_tokens = 400,
        })
        S.aiBusy = false
        if not body then appendAILog("Error", tostring(err)); return end
        local okJson, decoded = pcall(function() return HTTP:JSONDecode(body) end)
        if not okJson or not decoded then appendAILog("Error", "bad JSON:\n"..tostring(body):sub(1,200)); return end
        if decoded.error then appendAILog("Error", decoded.error.message or HTTP:JSONEncode(decoded.error)); return end
        local msg = decoded.choices and decoded.choices[1] and decoded.choices[1].message and decoded.choices[1].message.content
        if not msg then appendAILog("Error", "no choices in response"); return end
        table.insert(S.aiHist, {role="assistant", content=msg})
        appendAILog("Sizzles", msg)
    end)
end

----------------------------------------------------------------
-- UI
----------------------------------------------------------------
local Win = Rayfield:CreateWindow({
    Name = "Sizzles Hub",
    LoadingTitle = "warming the iron",
    LoadingSubtitle = "absolute ollie, built by olivia",
    ConfigurationSaving = { Enabled=true, FolderName="sizzles_hub", FileName="cfg" },
    KeySystem = false,
})
Tabs = {
    AI       = Win:CreateTab("AI",       4483362458),
    Finder   = Win:CreateTab("Finder",   4483362458),
    Steal    = Win:CreateTab("Steal",    4483362458),
    Defend   = Win:CreateTab("Defend",   4483362458),
    Farm     = Win:CreateTab("Farm",     4483362458),
    Remotes  = Win:CreateTab("Remotes",  4483362458),
    ESP      = Win:CreateTab("ESP",      4483362458),
    Move     = Win:CreateTab("Move",     4483362458),
    Teleport = Win:CreateTab("TP",       4483362458),
    Misc     = Win:CreateTab("Misc",     4483362458),
    Config   = Win:CreateTab("Config",   4483362458),
}

-- AI tab
Tabs.AI:CreateParagraph({Title="Sizzles AI", Content="Groq llama-3.3-70b. Reads the live server every ask.\nTry: 'who has the best pets?', 'who should I steal from?', 'where's the weakness?'"})
Tabs.AI:CreateInput({Name="Ask Sizzles", PlaceholderText="who has the richest plot?", RemoveTextAfterFocusLost=true, Callback=function(t)
    if t and t ~= "" then askAI(t) end
end})
Tabs.AI:CreateButton({Name="Who has the best pets?",         Callback=function() askAI("Who has the best pets in this server? Top 3 by total $/s.") end})
Tabs.AI:CreateButton({Name="Who should I steal from?",       Callback=function() askAI("Who should I steal from right now and why? Give me the best target with its $/s and position.") end})
Tabs.AI:CreateButton({Name="Where's the weakness?",          Callback=function() askAI("Scan the plots. Where is the biggest weakness — richest plot vs lowest defense? Give coordinates.") end})
Tabs.AI:CreateButton({Name="Rank every player by $/s",       Callback=function() askAI("Rank every plot owner by total $/s. One line each.") end})
Tabs.AI:CreateButton({Name="Give me a 3-step plan",          Callback=function() askAI("Give me a 3-step plan for the next 60 seconds to maximize cash via stealing.") end})
Tabs.AI:CreateDropdown({Name="Model", Options={"llama-3.3-70b-versatile","llama-3.1-8b-instant","llama-3.1-70b-versatile","mixtral-8x7b-32768"}, CurrentOption="llama-3.3-70b-versatile", Callback=function(v) S.aiModel=(type(v)=="table" and v[1]) or v end})
Tabs.AI:CreateInput({Name="API key (override)", PlaceholderText="gsk_...", RemoveTextAfterFocusLost=false, Callback=function(t) if t and t~="" then S.aiKey=t end end})
Tabs.AI:CreateButton({Name="Clear chat", Callback=function()
    S.aiHist={}
    for _,row in ipairs(aiLogRows) do pcall(function() row:Destroy() end) end
    aiLogRows={}
end})

-- Remotes
local remoteLabels = {}
local function rebuildRemoteTab()
    for _,l in ipairs(remoteLabels) do pcall(function() l:Destroy() end) end
    remoteLabels={}
    for _,kind in ipairs({"steal","collect","defend","lock","upgrade"}) do
        local active = REMOTE_OVERRIDE[kind] or (REMOTE_RANKED[kind] and REMOTE_RANKED[kind][1] and REMOTE_RANKED[kind][1].remote)
        local tag = REMOTE_OVERRIDE[kind] and "LEARNED" or "GUESSED"
        table.insert(remoteLabels, Tabs.Remotes:CreateLabel(string.format("[%s] %s  ->  %s",
            tag, kind, active and active:GetFullName() or "(none)")))
        for i=1, math.min(3, #(REMOTE_RANKED[kind] or {})) do
            local e = REMOTE_RANKED[kind][i]
            table.insert(remoteLabels, Tabs.Remotes:CreateButton({
                Name = string.format("   use [%s] %s  (score %d)", kind, e.remote.Name, e.score),
                Callback = function() REMOTE_OVERRIDE[kind]=e.remote; REMOTE_CACHE[kind]=e.remote; rebuildRemoteTab() end
            }))
        end
    end
end
Tabs.Remotes:CreateButton({Name="↻ Rescan remotes", Callback=function() rescan(); rebuildRemoteTab() end})
Tabs.Remotes:CreateDropdown({Name="Learn: action", Options={"steal","collect","defend","lock","upgrade"}, CurrentOption="steal", Callback=function(v) S.learnKind=(type(v)=="table" and v[1]) or v end})
Tabs.Remotes:CreateSlider({Name="Learn window", Range={3,30}, Increment=1, Suffix="s", CurrentValue=10, Callback=function(v) S.learnWindow=v end})
Tabs.Remotes:CreateButton({Name="▶ Start Learn Mode", Callback=function() startLearn(S.learnKind, S.learnWindow); task.delay(S.learnWindow+0.5, rebuildRemoteTab) end})
Tabs.Remotes:CreateButton({Name="Clear learned", Callback=function() REMOTE_OVERRIDE={}; REMOTE_CACHE={}; rebuildRemoteTab() end})

-- Finder
Tabs.Finder:CreateDropdown({Name="Sort", Options={"Highest $/s","Closest","Owner A-Z"}, CurrentOption="Highest $/s", Callback=function(v) S.finderSort=(type(v)=="table" and v[1]) or v; rebuildFinder() end})
Tabs.Finder:CreateInput({Name="Filter", PlaceholderText="name or owner", RemoveTextAfterFocusLost=false, Callback=function(t) S.finderFilter=t or ""; rebuildFinder() end})
Tabs.Finder:CreateSlider({Name="Min value", Range={0,100000}, Increment=10, Suffix="$", CurrentValue=0, Callback=function(v) S.finderMinVal=v; rebuildFinder() end})
Tabs.Finder:CreateToggle({Name="Ignore mine", CurrentValue=true, Callback=function(v) S.finderIgnoreMe=v; rebuildFinder() end})
Tabs.Finder:CreateToggle({Name="Auto refresh", CurrentValue=true, Callback=function(v) S.autoRefresh=v end})
Tabs.Finder:CreateButton({Name="↻ Refresh", Callback=rebuildFinder})
Tabs.Finder:CreateButton({Name="⚡ Snatch top pet", Callback=function()
    local top=finderCandidates()[1]; if not top then return end
    walkTP(top.root.CFrame); local r=R_get("steal"); if r then fire(r, top.model, top.plot) end
end})

-- Steal / Defend / Farm / ESP / Move / TP / Misc / Config  (unchanged shape)
Tabs.Steal:CreateToggle({Name="Auto Steal", CurrentValue=false, Callback=function(v) S.autoSteal=v; if v then homeCF=hrp().CFrame end end})
Tabs.Steal:CreateDropdown({Name="Target", Options={"Highest $/s","Closest"}, CurrentOption="Highest $/s", Callback=function(v) S.stealTarget=(type(v)=="table" and v[1]) or v end})
Tabs.Steal:CreateSlider({Name="Range", Range={50,5000}, Increment=50, Suffix="s", CurrentValue=1500, Callback=function(v) S.stealRange=v end})
Tabs.Steal:CreateSlider({Name="Cooldown", Range={0.2,5}, Increment=0.1, Suffix="s", CurrentValue=1.0, Callback=function(v) S.stealCooldown=v end})
Tabs.Steal:CreateToggle({Name="Return after steal", CurrentValue=true, Callback=function(v) S.stealReturn=v end})
Tabs.Steal:CreateInput({Name="Whitelist", PlaceholderText="Doge,Capybara", RemoveTextAfterFocusLost=false, Callback=function(t) S.whitelist={}; for w in t:gmatch("[^,]+") do table.insert(S.whitelist,(w:gsub("^%s+",""):gsub("%s+$",""))) end end})
Tabs.Steal:CreateInput({Name="Blacklist", PlaceholderText="Trash", RemoveTextAfterFocusLost=false, Callback=function(t) S.blacklist={}; for w in t:gmatch("[^,]+") do table.insert(S.blacklist,(w:gsub("^%s+",""):gsub("%s+$",""))) end end})
Tabs.Steal:CreateButton({Name="Set return point", Callback=function() homeCF=hrp().CFrame end})

Tabs.Defend:CreateToggle({Name="Auto Defend", CurrentValue=false, Callback=function(v) S.autoDefend=v end})
Tabs.Defend:CreateDropdown({Name="Mode", Options={"Hit","Trap"}, CurrentOption="Hit", Callback=function(v) S.defendMode=(type(v)=="table" and v[1]) or v end})
Tabs.Defend:CreateSlider({Name="Range", Range={10,400}, Increment=5, Suffix="s", CurrentValue=80, Callback=function(v) S.defendRange=v end})
Tabs.Defend:CreateSlider({Name="Trap cd", Range={0.5,10}, Increment=0.5, Suffix="s", CurrentValue=2.0, Callback=function(v) S.trapCooldown=v end})
Tabs.Defend:CreateToggle({Name="Auto Lock", CurrentValue=false, Callback=function(v) S.autoLock=v end})
Tabs.Defend:CreateButton({Name="Go to my plot", Callback=function() local mine=myPlot(); if mine then local a=mine:FindFirstChildWhichIsA("BasePart",true); if a then walkTP(a.CFrame+Vector3.new(0,5,0)) end end end})

Tabs.Farm:CreateToggle({Name="Auto Collect", CurrentValue=false, Callback=function(v) S.autoCollect=v end})
Tabs.Farm:CreateButton({Name="Collect once", Callback=function() local r=R_get("collect"); if r then fire(r) end end})
Tabs.Farm:CreateButton({Name="Buy upgrade", Callback=function() local r=R_get("upgrade"); if r then fire(r) end end})

Tabs.ESP:CreateToggle({Name="ESP Pets", CurrentValue=false, Callback=function(v) S.espPets=v; refreshESP() end})
Tabs.ESP:CreateToggle({Name="ESP Players", CurrentValue=false, Callback=function(v) S.espPlayers=v; refreshESP() end})
Tabs.ESP:CreateToggle({Name="ESP Plots", CurrentValue=false, Callback=function(v) S.espPlots=v; refreshESP() end})
Tabs.ESP:CreateButton({Name="↻ Refresh ESP", Callback=refreshESP})

Tabs.Move:CreateSlider({Name="WalkSpeed", Range={16,250}, Increment=1, Suffix="ws", CurrentValue=16, Callback=function(v) S.walkSpeed=v; pcall(function() hum().WalkSpeed=v end) end})
Tabs.Move:CreateSlider({Name="JumpPower", Range={50,500}, Increment=5, Suffix="jp", CurrentValue=50, Callback=function(v) S.jumpPower=v; pcall(function() hum().JumpPower=v end) end})
Tabs.Move:CreateSlider({Name="Fly/TP speed", Range={60,800}, Increment=10, Suffix="s/s", CurrentValue=220, Callback=function(v) S.tpSpeed=v end})
Tabs.Move:CreateToggle({Name="Fly", CurrentValue=false, Callback=function(v) S.flyOn=v; if v then startFly() else stopFly() end end})
Tabs.Move:CreateToggle({Name="Noclip", CurrentValue=false, Callback=function(v) S.noclipOn=v; if v and not conns.noclip then noclipLoop() end end})
Tabs.Move:CreateButton({Name="Infinite jump", Callback=function()
    if conns.infJump then conns.infJump:Disconnect() conns.infJump=nil
    else conns.infJump = UIS.JumpRequest:Connect(function() hum():ChangeState(Enum.HumanoidStateType.Jumping) end) end
end})

Tabs.Teleport:CreateInput({Name="TP to player", PlaceholderText="name", Callback=function(n)
    local pl=Players:FindFirstChild(n); if pl and pl.Character then walkTP(pl.Character:WaitForChild("HumanoidRootPart").CFrame) end
end})
Tabs.Teleport:CreateButton({Name="TP to richest plot", Callback=function() local top=finderCandidates()[1]; if top then walkTP(top.root.CFrame) end end})
Tabs.Teleport:CreateButton({Name="Rejoin", Callback=function() game:GetService("TeleportService"):Teleport(game.PlaceId, LP) end})
Tabs.Teleport:CreateButton({Name="Server hop", Callback=function()
    local ok, servers = pcall(function() return HTTP:JSONDecode(game:HttpGet("https://games.roblox.com/v1/games/"..game.PlaceId.."/servers/Public?limit=100")) end)
    if ok and servers and servers.data then
        for _,s in ipairs(servers.data) do
            if s.playing<s.maxPlayers and s.id~=game.JobId then game:GetService("TeleportService"):TeleportToPlaceInstance(game.PlaceId, s.id, LP); break end
        end
    end
end})

Tabs.Misc:CreateInput({Name="Discord webhook", PlaceholderText="https://discord.com/api/webhooks/...", Callback=function(t) S.webhook=t end})
Tabs.Misc:CreateButton({Name="Test webhook", Callback=function() post("sizzles hub alive — "..LP.Name) end})
Tabs.Misc:CreateToggle({Name="Debug prints", CurrentValue=false, Callback=function(v) S.debug=v end})

Tabs.Config:CreateButton({Name="Unload Sizzles Hub", Callback=function()
    for _,c in pairs(conns) do pcall(function() c:Disconnect() end) end
    clearESP(); stopFly()
    if _G.SizzlesPad then _G.SizzlesPad:Destroy(); _G.SizzlesPad=nil end
    S.learnMode=false
    Rayfield:Destroy()
end})

Rayfield:LoadConfiguration()

rescan(); installNamecallHook()
rebuildFinder(); rebuildRemoteTab()

Rayfield:Notify({Title="Sizzles Hub", Content="AI online — open the AI tab", Duration=4})

----------------------------------------------------------------
-- MOBILE TOUCH PAD (with ASK chip)
----------------------------------------------------------------
if _G.SizzlesPad then _G.SizzlesPad:Destroy() end
local PG = LP:WaitForChild("PlayerGui")
local Pad = Instance.new("ScreenGui"); Pad.Name="SizzlesPad"
Pad.ResetOnSpawn=false; Pad.IgnoreGuiInset=true; Pad.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
Pad.Parent=PG; _G.SizzlesPad=Pad

local function mkBtn(name,size,pos,bg,txt)
    local b=Instance.new("TextButton"); b.Name=name; b.Size=size; b.Position=pos
    b.BackgroundColor3=bg; b.BackgroundTransparency=0.25; b.AutoButtonColor=true
    b.Text=txt; b.TextColor3=Color3.new(1,1,1); b.TextStrokeTransparency=0
    b.Font=Enum.Font.GothamBold; b.TextScaled=true; b.BorderSizePixel=0; b.Active=true; b.Parent=Pad
    Instance.new("UICorner",b).CornerRadius=UDim.new(1,0)
    local s=Instance.new("UIStroke",b); s.Thickness=2; s.Color=Color3.new(0,0,0); s.Transparency=0.4
    return b
end
local function dragify(obj)
    local drag,start,startPos
    obj.InputBegan:Connect(function(input)
        if input.UserInputType==Enum.UserInputType.Touch or input.UserInputType==Enum.UserInputType.MouseButton1 then
            drag=true; start=input.Position; startPos=obj.Position
            input.Changed:Connect(function() if input.UserInputState==Enum.UserInputState.End then drag=false end end)
        end
    end)
    UIS.InputChanged:Connect(function(input)
        if drag and (input.UserInputType==Enum.UserInputType.Touch or input.UserInputType==Enum.UserInputType.MouseMovement) then
            local d=input.Position-start
            obj.Position=UDim2.new(startPos.X.Scale, startPos.X.Offset+d.X, startPos.Y.Scale, startPos.Y.Offset+d.Y)
        end
    end)
end

local chip = mkBtn("Chip", UDim2.new(0,60,0,60), UDim2.new(0,16,0,120), Color3.fromRGB(255,120,180), "SZ"); dragify(chip)
local jump = mkBtn("Jump", UDim2.new(0,90,0,90), UDim2.new(1,-110, 1,-130), Color3.fromRGB(80,200,120), "JUMP")
jump.MouseButton1Down:Connect(function() pcall(function() hum():ChangeState(Enum.HumanoidStateType.Jumping) end) end)

local snatch = mkBtn("Snatch", UDim2.new(0,90,0,90), UDim2.new(1,-110, 1,-240), Color3.fromRGB(255,170,60), "⚡\nSNATCH")
snatch.MouseButton1Down:Connect(function()
    local top=finderCandidates()[1]; if not top then return end
    walkTP(top.root.CFrame); local r=R_get("steal"); if r then fire(r, top.model, top.plot) end
end)

local def = mkBtn("Defend", UDim2.new(0,90,0,90), UDim2.new(1,-110, 1,-350), Color3.fromRGB(230,80,80), "DEF\nOFF")
def.MouseButton1Down:Connect(function()
    S.autoDefend=not S.autoDefend
    def.Text="DEF\n"..(S.autoDefend and "ON" or "OFF")
    def.BackgroundColor3 = S.autoDefend and Color3.fromRGB(80,200,120) or Color3.fromRGB(230,80,80)
end)

local st = mkBtn("Steal", UDim2.new(0,90,0,90), UDim2.new(1,-110, 1,-460), Color3.fromRGB(100,140,255), "STEAL\nOFF")
st.MouseButton1Down:Connect(function()
    S.autoSteal=not S.autoSteal; if S.autoSteal then homeCF=hrp().CFrame end
    st.Text="STEAL\n"..(S.autoSteal and "ON" or "OFF")
    st.BackgroundColor3 = S.autoSteal and Color3.fromRGB(80,200,120) or Color3.fromRGB(100,140,255)
end)

-- ASK AI chip — asks the single most useful question on tap
local ask = mkBtn("Ask", UDim2.new(0,90,0,90), UDim2.new(1,-110, 1,-570), Color3.fromRGB(180,100,255), "ASK\nAI")
ask.MouseButton1Down:Connect(function()
    askAI("Who should I steal from RIGHT NOW? Give me name, $/s, and coordinates.")
end)

-- fly joystick (same as v3)
local stickBase=Instance.new("Frame"); stickBase.Size=UDim2.new(0,160,0,160); stickBase.Position=UDim2.new(0,24, 1,-200)
stickBase.BackgroundColor3=Color3.fromRGB(30,30,30); stickBase.BackgroundTransparency=0.5
stickBase.BorderSizePixel=0; stickBase.Visible=false; stickBase.Parent=Pad
Instance.new("UICorner", stickBase).CornerRadius=UDim.new(1,0)
local knob=Instance.new("Frame"); knob.Size=UDim2.new(0,64,0,64); knob.Position=UDim2.new(0.5,-32,0.5,-32)
knob.BackgroundColor3=Color3.fromRGB(255,255,255); knob.BackgroundTransparency=0.1; knob.BorderSizePixel=0
knob.Parent=stickBase; Instance.new("UICorner",knob).CornerRadius=UDim.new(1,0)
local upBtn=mkBtn("Up", UDim2.new(0,60,0,60), UDim2.new(0,200, 1,-200), Color3.fromRGB(120,200,255), "UP")
local dnBtn=mkBtn("Dn", UDim2.new(0,60,0,60), UDim2.new(0,200, 1,-130), Color3.fromRGB(120,200,255), "DN")
upBtn.Visible,dnBtn.Visible=false,false
local upHeld,dnHeld=false,false
upBtn.MouseButton1Down:Connect(function() upHeld=true end); upBtn.MouseButton1Up:Connect(function() upHeld=false end)
dnBtn.MouseButton1Down:Connect(function() dnHeld=true end); dnBtn.MouseButton1Up:Connect(function() dnHeld=false end)

local activeTouch, stickCenter, stickRadius = nil, nil, 70
stickBase.InputBegan:Connect(function(input)
    if input.UserInputType==Enum.UserInputType.Touch or input.UserInputType==Enum.UserInputType.MouseButton1 then
        activeTouch=input
        local abs=stickBase.AbsolutePosition+stickBase.AbsoluteSize*0.5
        stickCenter=Vector2.new(abs.X, abs.Y)
    end
end)
UIS.InputChanged:Connect(function(input)
    if activeTouch and input==activeTouch and stickCenter then
        local p = Vector2.new(input.Position.X, input.Position.Y)-stickCenter
        if p.Magnitude>stickRadius then p=p.Unit*stickRadius end
        knob.Position=UDim2.new(0.5, p.X-32, 0.5, p.Y-32)
        joyVec = Vector3.new(p.X/stickRadius, 0, p.Y/stickRadius)
    end
end)
UIS.InputEnded:Connect(function(input)
    if input==activeTouch then
        activeTouch=nil; stickCenter=nil
        knob.Position=UDim2.new(0.5,-32,0.5,-32)
        joyVec=Vector3.new(0, joyVec.Y, 0)
    end
end)
RunSvc.RenderStepped:Connect(function()
    local vy=0
    if upHeld then vy=1 elseif dnHeld then vy=-1 end
    joyVec = Vector3.new(joyVec.X, vy, joyVec.Z)
    stickBase.Visible=S.flyOn; upBtn.Visible=S.flyOn; dnBtn.Visible=S.flyOn
end)
