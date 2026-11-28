-- Client side of ai_bridge: answers state queries and runs UI/test actions
-- that the server forwards from the AI agent.

-- some natives return 1/0 instead of true/false
local function bool(value)
    return value == true or value == 1
end

ESX.RegisterClientCallback("ai_bridge:getClientState", function(cb)
    local ped = PlayerPedId()
    local vehicle = GetVehiclePedIsIn(ped, false)
    local coords = GetEntityCoords(ped)

    cb({
        health = GetEntityHealth(ped),
        maxHealth = GetEntityMaxHealth(ped),
        armor = GetPedArmour(ped),
        dead = bool(IsPedDeadOrDying(ped, true)),
        coords = { x = coords.x, y = coords.y, z = coords.z, heading = GetEntityHeading(ped) },
        inVehicle = vehicle ~= 0,
        vehicleModel = vehicle ~= 0 and GetDisplayNameFromVehicleModel(GetEntityModel(vehicle)) or nil,
        vehiclePlate = vehicle ~= 0 and GetVehicleNumberPlateText(vehicle) or nil,
        selectedWeapon = GetSelectedPedWeapon(ped),
        nuiFocused = bool(IsNuiFocused()),
        pauseMenu = bool(IsPauseMenuActive()),
        playerLoaded = ESX.IsPlayerLoaded(),
        fps = math.floor(1.0 / GetFrameTime()),
    })
end)

-- Note: the F8 console cannot be captured from a client script (no RegisterConsoleListener
-- on the client). The MCP server reads the local CitizenFX_log file instead (read_client_log).

local handlers = {}

--- Prints a marker line to the F8 console (used to check the client log is flushed).
function handlers.console_marker(args)
    print(("[ai_bridge] marker %s"):format(tostring(args.text or GetGameTimer())))
end

function handlers.open_inventory()
    if GetResourceState("esx_inventory") ~= "started" then
        return ESX.ShowNotification("[AI] esx_inventory is not running", "error")
    end

    exports.esx_inventory:ShowInventory()
end

function handlers.close_ui()
    SetNuiFocus(false, false)
    pcall(ESX.CloseContext)
    pcall(ESX.UI.Menu.CloseAll)
end

function handlers.heal()
    local ped = PlayerPedId()
    SetEntityHealth(ped, GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
end

--- Runs a client command as if the player typed it (e.g. "e dance").
function handlers.run_client_command(args)
    if type(args.command) == "string" and args.command ~= "" then
        ExecuteCommand(args.command)
    end
end

ESX.SecureNetEvent("ai_bridge:client", function(action, args)
    local handler = handlers[action]

    if handler then
        handler(type(args) == "table" and args or {})
    end
end)
