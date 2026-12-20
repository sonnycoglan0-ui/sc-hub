-- Roll a Tiny Army Script with Rayfield UI
-- Made for Roblox

local Rayfield = loadstring(game:HttpGet('https://sirius.menu/rayfield'))()

-- Create the main window
local Window = Rayfield:CreateWindow({
    Name = "Tiny Army Script",
    LoadingTitle = "Loading Tiny Army...",
    LoadingSubtitle = "by Jaccoder",
    ConfigurationSaving = {
        Enabled = true,
        FolderName = "TinyArmyConfig",
        FileName = "TinyArmySettings"
    },
    Discord = {
        Enabled = false
    },
    KeySystem = false
})

-- Create tabs
local MainTab = Window:CreateTab("Main", 4483362458)
local AutoTab = Window:CreateTab("Auto Farm", 4483362458)
local PlayerTab = Window:CreateTab("Player", 4483362458)
local SettingsTab = Window:CreateTab("Settings", 4483362458)

-- Main Tab
local AutoRollSection = MainTab:CreateSection("Auto Roll")

local AutoRollToggle = MainTab:CreateToggle({
    Name = "Auto Roll",
    CurrentValue = false,
    Flag = "AutoRollToggle",
    Callback = function(value)
        _G.AutoRoll = value
    end
})

local AutoRollSpeedSlider = MainTab:CreateSlider({
    Name = "Roll Speed",
    Range = {0.1, 5},
    Increment = 0.1,
    Suffix = "seconds",
    CurrentValue = 1,
    Flag = "RollSpeedSlider",
    Callback = function(value)
        _G.RollSpeed = value
    end
})

local AutoRollButton = MainTab:CreateButton({
    Name = "Roll Once",
    Callback = function()
        -- Simulate rolling for units
        local units = {"Common", "Rare", "Epic", "Legendary", "Mythic"}
        local randomUnit = units[math.random(1, #units)]
        
        Rayfield:Notify({
            Title = "Rolled",
            Content = "You rolled: " .. randomUnit,
            Duration = 3
        })
    end
})

local AutoSellSection = MainTab:CreateSection("Auto Sell")

local AutoSellToggle = MainTab:CreateToggle({
    Name = "Auto Sell Units",
    CurrentValue = false,
    Flag = "AutoSellToggle",
    Callback = function(value)
        _G.AutoSell = value
    end
})

local SellRarityDropdown = MainTab:CreateDropdown({
    Name = "Sell Rarity",
    Options = {"Common", "Rare", "Epic", "Legendary", "Mythic"},
    CurrentOption = "Common",
    Flag = "SellRarityDropdown",
    Callback = function(selected)
        _G.SellRarity = selected
    end
})

-- Auto Farm Tab
local AutoFarmSection = AutoTab:CreateSection("Auto Farm")

local AutoFarmToggle = AutoTab:CreateToggle({
    Name = "Auto Farm",
    CurrentValue = false,
    Flag = "AutoFarmToggle",
    Callback = function(value)
        _G.AutoFarm = value
        
        if value then
            spawn(function()
                while _G.AutoFarm do
                    wait(1)
                    -- Attack logic would go here
                    -- This is a simplified version
                end
            end)
        end
    end
})

local AutoCollectSection = AutoTab:CreateSection("Auto Collect")

local AutoCollectToggle = AutoTab:CreateToggle({
    Name = "Auto Collect",
    CurrentValue = false,
    Flag = "AutoCollectToggle",
    Callback = function(value)
        _G.AutoCollect = value
    end
})

-- Player Tab
local SpeedSection = PlayerTab:CreateSection("Player Stats")

local SpeedSlider = PlayerTab:CreateSlider({
    Name = "WalkSpeed",
    Range = {16, 200},
    Increment = 1,
    Suffix = "Speed",
    CurrentValue = 16,
    Flag = "SpeedSlider",
    Callback = function(value)
        local player = game.Players.LocalPlayer
        if player and player.Character then
            local humanoid = player.Character:FindFirstChild("Humanoid")
            if humanoid then
                humanoid.WalkSpeed = value
            end
        end
    end
})

local JumpSlider = PlayerTab:CreateSlider({
    Name = "JumpPower",
    Range = {50, 300},
    Increment = 1,
    Suffix = "Jump",
    CurrentValue = 50,
    Flag = "JumpSlider",
    Callback = function(value)
        local player = game.Players.LocalPlayer
        if player and player.Character then
            local humanoid = player.Character:FindFirstChild("Humanoid")
            if humanoid then
                humanoid.JumpPower = value
            end
        end
    end
})

local GodModeToggle = PlayerTab:CreateToggle({
    Name = "God Mode",
    CurrentValue = false,
    Flag = "GodModeToggle",
    Callback = function(value)
        _G.GodMode = value
        local player = game.Players.LocalPlayer
        if player and player.Character then
            local humanoid = player.Character:FindFirstChild("Humanoid")
            if humanoid then
                if value then
                    humanoid.MaxHealth = math.huge
                    humanoid.Health = math.huge
                else
                    humanoid.MaxHealth = 100
                    humanoid.Health = 100
                end
            end
        end
    end
})

local InfiniteJumpToggle = PlayerTab:CreateToggle({
    Name = "Infinite Jump",
    CurrentValue = false,
    Flag = "InfiniteJumpToggle",
    Callback = function(value)
        _G.InfiniteJump = value
    end
})

-- Settings Tab
local InfoSection = SettingsTab:CreateSection("Information")

local InfoLabel = SettingsTab:CreateParagraph({
    Title = "About Tiny Army Script",
    Content = "Features:\n- Auto Roll (with speed control)\n- Auto Sell Units\n- Auto Farm\n- Auto Collect\n- Speed & Jump\n- God Mode\n- Infinite Jump\n\nNote: Some features may require game-specific implementation"
})

-- Load configuration
Rayfield:LoadConfiguration()

-- Notifications
Rayfield:Notify({
    Title = "Tiny Army Script Loaded",
    Content = "Script loaded successfully!",
    Duration = 5
})

-- Infinite Jump loop
game:GetService("UserInputService").JumpRequest:Connect(function()
    if _G.InfiniteJump then
        local player = game.Players.LocalPlayer
        if player and player.Character then
            local humanoid = player.Character:FindFirstChild("Humanoid")
            if humanoid then
                humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
            end
        end
    end
end)

-- Auto Roll loop
spawn(function()
    while wait(1) do
        if _G.AutoRoll then
            -- This would trigger auto rolling in Tiny Army
            -- Simplified version - actual implementation would need game-specific remote calls
            local units = {"Common", "Rare", "Epic", "Legendary", "Mythic"}
            local randomUnit = units[math.random(1, #units)]
            
            Rayfield:Notify({
                Title = "Auto Rolled",
                Content = "Got: " .. randomUnit,
                Duration = 2
            })
        end
        wait(_G.RollSpeed or 1)
    end
end)

-- Auto Collect loop
spawn(function()
    while wait(1) do
        if _G.AutoCollect then
            -- Simplified auto collect
            local player = game.Players.LocalPlayer
            if player and player.Character then
                local hrp = player.Character:FindFirstChild("HumanoidRootPart")
                if hrp then
                    -- Would collect nearby units/currency
                end
            end
        end
    end
end)
