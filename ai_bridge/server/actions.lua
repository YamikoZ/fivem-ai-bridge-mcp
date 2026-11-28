-- Actions the AI agent can call through POST /ai_bridge/rpc { action, params }.
-- Every action validates its params and returns a plain table (sent back as JSON).

Bridge = Bridge or {}
Bridge.Actions = {}

local Actions = Bridge.Actions

local function fail(message)
    error({ bridgeError = message }, 0)
end

local function getPlayer(params)
    local id = tonumber(params.player)

    if not id then
        fail("param 'player' (server id) is required")
    end

    local xPlayer = ESX.GetPlayerFromId(id)

    if not xPlayer then
        fail(("player %s is not online or not loaded"):format(id))
    end

    return xPlayer
end

local function positiveInt(value, name)
    local n = tonumber(value)

    if not n or n ~= n or n <= 0 or n ~= math.floor(n) then
        fail(("param '%s' must be a positive integer"):format(name))
    end

    return n
end

local function requireString(value, name)
    if type(value) ~= "string" or value == "" then
        fail(("param '%s' must be a non-empty string"):format(name))
    end

    return value
end

local function summarizePlayer(xPlayer)
    local job = xPlayer.getJob()

    return {
        player = xPlayer.source,
        name = xPlayer.getName(),
        identifier = xPlayer.identifier,
        group = xPlayer.getGroup(),
        job = { name = job.name, label = job.label, grade = job.grade, gradeLabel = job.grade_label, onDuty = job.onDuty },
        accounts = xPlayer.getAccounts(true),
        ping = GetPlayerPing(xPlayer.source),
        -- esx_death may be missing or replaced by a script without IsDead: never let this break the call
        dead = (function()
            if GetResourceState("esx_death") ~= "started" then return nil end
            local ok, v = pcall(function() return exports.esx_death:IsDead(xPlayer.source) end)
            if ok then return v end
            return GetEntityHealth(GetPlayerPed(xPlayer.source)) <= 100
        end)(),
    }
end

local function playerDetail(xPlayer)
    local data = summarizePlayer(xPlayer)
    local inventory = {}

    for _, item in ipairs(xPlayer.getInventory()) do
        if item.count > 0 then
            inventory[#inventory + 1] = { name = item.name, label = item.label, count = item.count, weight = item.weight, limit = item.limit }
        end
    end

    data.inventory = inventory
    data.weight = xPlayer.getWeight()
    data.maxWeight = xPlayer.getMaxWeight()
    data.loadout = xPlayer.getLoadout(true)
    data.coords = xPlayer.getCoords(true, true)
    data.metadata = xPlayer.getMeta()

    return data
end

-------------------------------------------------------------------------------
-- Read-only
-------------------------------------------------------------------------------

function Actions.server_status()
    local resources, started = GetNumResources(), 0

    for i = 0, resources - 1 do
        local name = GetResourceByFindIndex(i)

        if name and GetResourceState(name) == "started" then
            started = started + 1
        end
    end

    return {
        hostname = GetConvar("sv_projectName", GetConvar("sv_hostname", "unknown")),
        players = #GetPlayers(),
        loadedPlayers = #ESX.GetExtendedPlayers(),
        maxPlayers = GetConvarInt("sv_maxclients", 0),
        resourcesStarted = started,
        resourcesTotal = resources,
        esxVersion = GetResourceMetadata("es_extended", "version", 0),
        esxEdition = GetResourceMetadata("es_extended", "edition", 0),
        gameBuild = GetConvar("sv_enforceGameBuild", "unknown"),
        locale = GetConvar("esx:locale", "en"),
        serverTime = os.date("%Y-%m-%d %H:%M:%S"),
    }
end

function Actions.list_players()
    local players = {}

    for _, xPlayer in pairs(ESX.GetExtendedPlayers()) do
        players[#players + 1] = summarizePlayer(xPlayer)
    end

    table.sort(players, function(a, b) return a.player < b.player end)

    return { players = players }
end

function Actions.get_player(params)
    return playerDetail(getPlayer(params))
end

function Actions.list_items(params)
    local filter = type(params.search) == "string" and params.search:lower() or nil
    local items = {}

    for name, item in pairs(ESX.GetItems()) do
        if not filter or name:lower():find(filter, 1, true) or tostring(item.label):lower():find(filter, 1, true) then
            items[#items + 1] = { name = name, label = item.label, weight = item.weight, limit = item.limit or -1 }
        end
    end

    table.sort(items, function(a, b) return a.name < b.name end)

    return { count = #items, items = items }
end

function Actions.list_jobs()
    local jobs = {}

    for name, job in pairs(ESX.GetJobs()) do
        local grades = {}

        for grade, data in pairs(job.grades) do
            grades[#grades + 1] = { grade = tonumber(grade), name = data.name, label = data.label, salary = data.salary }
        end

        table.sort(grades, function(a, b) return a.grade < b.grade end)
        jobs[#jobs + 1] = { name = name, label = job.label, type = job.type, grades = grades }
    end

    table.sort(jobs, function(a, b) return a.name < b.name end)

    return { jobs = jobs }
end

function Actions.get_events(params)
    return Bridge.GetEvents(params.since, params.limit)
end

function Actions.list_resources(params)
    local filter = type(params.search) == "string" and params.search:lower() or nil
    local list = {}

    for i = 0, GetNumResources() - 1 do
        local name = GetResourceByFindIndex(i)

        if name and (not filter or name:lower():find(filter, 1, true)) then
            list[#list + 1] = { name = name, state = GetResourceState(name) }
        end
    end

    table.sort(list, function(a, b) return a.name < b.name end)

    return { resources = list }
end

--- Asks the player's game client for live state (health, vehicle, weapon, UI).
function Actions.get_client_state(params)
    local xPlayer = getPlayer(params)
    local ok, state = pcall(ESX.AwaitClientCallback, xPlayer.source, "ai_bridge:getClientState")

    if not ok or type(state) ~= "table" then
        fail("client did not answer (is the player fully loaded?)")
    end

    return state
end

-------------------------------------------------------------------------------
-- Economy / inventory
-------------------------------------------------------------------------------

local function accountName(params)
    local account = requireString(params.account or "money", "account")
    local accounts = ESX.GetConfig("Accounts") or {}

    if not accounts[account] then
        local valid = {}
        for name in pairs(accounts) do valid[#valid + 1] = name end
        fail(("unknown account '%s' (valid: %s)"):format(account, table.concat(valid, ", ")))
    end

    return account
end

function Actions.give_money(params)
    local xPlayer = getPlayer(params)
    local account = accountName(params)
    local amount = positiveInt(params.amount, "amount")

    xPlayer.addAccountMoney(account, amount, "AI bridge")

    return { ok = true, account = account, balance = xPlayer.getAccount(account).money }
end

function Actions.remove_money(params)
    local xPlayer = getPlayer(params)
    local account = accountName(params)
    local amount = positiveInt(params.amount, "amount")
    local removed = xPlayer.removeAccountMoney(account, amount, "AI bridge")

    return { ok = removed == true, account = account, balance = xPlayer.getAccount(account).money }
end

function Actions.set_money(params)
    local xPlayer = getPlayer(params)
    local account = accountName(params)
    local amount = tonumber(params.amount)

    if not amount or amount < 0 then
        fail("param 'amount' must be a number >= 0")
    end

    xPlayer.setAccountMoney(account, math.floor(amount), "AI bridge")

    return { ok = true, account = account, balance = xPlayer.getAccount(account).money }
end

function Actions.give_item(params)
    local xPlayer = getPlayer(params)
    local item = requireString(params.item, "item")
    local count = positiveInt(params.count or 1, "count")

    local itemData = ESX.GetItems()[item]

    if not itemData then
        fail(("unknown item '%s' (use list_items)"):format(item))
    end

    local limit = tonumber(itemData.limit) or -1
    local current = xPlayer.getInventoryItem(item).count

    if not params.ignoreLimit then
        local canCarry, reason = xPlayer.canCarryItem(item, count)

        if not canCarry and reason == "limit" then
            fail(("item limit reached: player has %s/%s %s, cannot add %s; pass ignoreLimit=true to force"):format(current, limit, item, count))
        end

        if not canCarry and reason == "weight" and not params.ignoreWeight then
            fail(("too heavy: weight %s/%s, %sx %s adds %s; pass ignoreWeight=true to force"):format(
                xPlayer.getWeight(), xPlayer.getMaxWeight(), count, item, (itemData.weight or 0) * count))
        end
    end

    if xPlayer.addInventoryItem(item, count, params.ignoreLimit == true) == false then
        fail("addInventoryItem refused the item (see server log)")
    end

    return { ok = true, item = item, count = xPlayer.getInventoryItem(item).count, limit = limit }
end

function Actions.remove_item(params)
    local xPlayer = getPlayer(params)
    local item = requireString(params.item, "item")
    local count = positiveInt(params.count or 1, "count")
    local removed = xPlayer.removeInventoryItem(item, count)
    local entry = xPlayer.getInventoryItem(item)

    return { ok = removed == true, item = item, count = entry and entry.count or 0 }
end

function Actions.clear_inventory(params)
    local xPlayer = getPlayer(params)

    for itemName in pairs(xPlayer.getInventory(true)) do
        xPlayer.setInventoryItem(itemName, 0)
    end

    return { ok = true }
end

function Actions.give_weapon(params)
    local xPlayer = getPlayer(params)
    local weapon = requireString(params.weapon, "weapon"):upper()
    local ammo = tonumber(params.ammo) or 100

    if not ESX.GetWeapon(weapon) then
        fail(("unknown weapon '%s'"):format(weapon))
    end

    if xPlayer.hasWeapon(weapon) then
        xPlayer.addWeaponAmmo(weapon, ammo)
        return { ok = true, weapon = weapon, note = "player already had the weapon, ammo added" }
    end

    xPlayer.addWeapon(weapon, ammo)

    return { ok = true, weapon = weapon, ammo = ammo }
end

function Actions.remove_weapon(params)
    local xPlayer = getPlayer(params)
    local weapon = requireString(params.weapon, "weapon"):upper()

    return { ok = xPlayer.removeWeapon(weapon) == true, weapon = weapon }
end

-------------------------------------------------------------------------------
-- Player management
-------------------------------------------------------------------------------

function Actions.set_job(params)
    local xPlayer = getPlayer(params)
    local job = requireString(params.job, "job")
    local grade = tonumber(params.grade) or 0

    if not ESX.DoesJobExist(job, grade) then
        fail(("job '%s' grade %s does not exist (use list_jobs)"):format(job, grade))
    end

    xPlayer.setJob(job, grade)

    return { ok = true, job = xPlayer.getJob().name, grade = xPlayer.getJob().grade }
end

function Actions.set_group(params)
    local xPlayer = getPlayer(params)
    local group = requireString(params.group, "group")

    if xPlayer.setGroup(group) == false then
        fail(("group '%s' is not in Config.ValidGroups"):format(group))
    end

    return { ok = true, group = xPlayer.getGroup() }
end

function Actions.teleport(params)
    local xPlayer = getPlayer(params)
    local x, y, z = tonumber(params.x), tonumber(params.y), tonumber(params.z)

    if params.toPlayer then
        local target = getPlayer({ player = params.toPlayer })
        local c = target.getCoords(true)
        x, y, z = c.x, c.y, c.z
    end

    if not x or not y or not z then
        fail("give x, y, z or toPlayer")
    end

    if xPlayer.setCoords({ x = x, y = y, z = z, heading = tonumber(params.heading) or 0.0 }) == false then
        fail("teleport rejected (invalid coordinates or player ped missing)")
    end

    return { ok = true, coords = xPlayer.getCoords(true, true) }
end

function Actions.revive(params)
    local xPlayer = getPlayer(params)

    if GetResourceState("esx_death") ~= "started" then
        fail("esx_death is not running")
    end

    local result = exports.esx_death:Revive(xPlayer.source, "ai_bridge")

    return { ok = true, result = result }
end

function Actions.heal(params)
    local xPlayer = getPlayer(params)
    TriggerClientEvent("ai_bridge:client", xPlayer.source, "heal", {})

    return { ok = true }
end

function Actions.kick(params)
    local xPlayer = getPlayer(params)
    local reason = type(params.reason) == "string" and params.reason or "Kicked by admin"

    xPlayer.kick(reason)

    return { ok = true }
end

function Actions.save_player(params)
    local xPlayer = getPlayer(params)
    local p = promise.new()

    exports.es_extended:SavePlayer(xPlayer.source, function(success)
        p:resolve(success)
    end)

    return { ok = Citizen.Await(p) == true }
end

-------------------------------------------------------------------------------
-- Messaging / UI on the game client
-------------------------------------------------------------------------------

function Actions.notify(params)
    local xPlayer = getPlayer(params)
    local message = requireString(params.message, "message")

    xPlayer.showNotification(message, params.type or "info")

    return { ok = true }
end

function Actions.announce(params)
    local message = requireString(params.message, "message")

    TriggerClientEvent("chat:addMessage", -1, { args = { "^1ANNOUNCEMENT", message } })

    return { ok = true }
end

local CLIENT_ACTIONS <const> = {
    open_inventory = true,
    close_ui = true,
    run_client_command = true,
    console_marker = true,
}


--- Runs a UI/test action on the player's own game client (e.g. open the inventory).
function Actions.client_action(params)
    local xPlayer = getPlayer(params)
    local action = requireString(params.action, "action")

    if not CLIENT_ACTIONS[action] then
        local valid = {}
        for name in pairs(CLIENT_ACTIONS) do valid[#valid + 1] = name end
        fail(("unknown client action '%s' (valid: %s)"):format(action, table.concat(valid, ", ")))
    end

    TriggerClientEvent("ai_bridge:client", xPlayer.source, action, params.args or {})

    return { ok = true, sent = action }
end

-------------------------------------------------------------------------------
-- Server console
-------------------------------------------------------------------------------

function Actions.run_command(params)
    local command = requireString(params.command, "command")

    if #command > 512 then
        fail("command too long")
    end

    -- Restarting/stopping this resource from inside its own HTTP handler crashes
    -- FXServer (native SIGSEGV), and quit would kill the server. Check every
    -- ';'-separated part of the command.
    local self = GetCurrentResourceName():lower()

    -- "quit" = safe server restart: reply first, warn players, save everyone, then quit from a separate
    -- thread. txAdmin starts the server again by itself (without txAdmin the server just stops).
    -- Set `set ai_bridge_allow_quit 0` to refuse it.
    local onlyVerb = command:lower():match("^%s*(%S+)")
    if (onlyVerb == "quit" or onlyVerb == "exit") and not command:find("[;\n]") then
        if GetConvarInt("ai_bridge_allow_quit", 1) ~= 1 then
            fail("server restart through the bridge is disabled (ai_bridge_allow_quit 0)")
        end
        if Bridge.restartPending then
            fail("a server restart is already on its way")
        end
        Bridge.restartPending = true

        local delay = GetConvarInt("ai_bridge_restart_delay", 10)
        local text = GetConvar("ai_bridge_restart_message", "Server restart in %d seconds"):format(delay)
        TriggerClientEvent("chat:addMessage", -1, { args = { "^1SERVER", text } })
        TriggerClientEvent("esx:showNotification", -1, text, "warning", 8000)

        CreateThread(function()
            Wait(delay * 1000)
            ExecuteCommand("saveall")
            Wait(3000)
            print("[ai_bridge] server restart requested through the bridge: quitting (txAdmin restarts it)")
            ExecuteCommand("quit \"Server restart\"")
        end)

        return { ok = true, command = command, note = ("restart in %d s: players warned, saveall, then quit; txAdmin starts the server again"):format(delay) }
    end

    for part in command:gmatch("[^;\n]+") do
        local verb, target = part:lower():match("^%s*(%S+)%s*(%S*)")

        if verb == "quit" or verb == "exit" then
            fail("quit/exit only works as a command on its own (it becomes a safe restart)")
        end

        if (verb == "restart" or verb == "stop" or verb == "ensure" or verb == "start") and (target == self or target == "[custom]") then
            fail(("'%s %s' would restart the bridge itself and crash the server; restart it from the server console instead"):format(verb, target))
        end
    end

    ExecuteCommand(command)

    return { ok = true, command = command, note = "output goes to the server console/log; use read_log to see it" }
end

function Actions.restart_resource(params)
    local name = requireString(params.resource, "resource")

    if not name:match("^[%w_%-]+$") then
        fail("invalid resource name")
    end

    if GetResourceState(name) == "missing" then
        fail(("resource '%s' does not exist"):format(name))
    end

    if name == GetCurrentResourceName() then
        fail("ai_bridge cannot restart itself through the bridge")
    end

    ExecuteCommand(("ensure %s"):format(name))
    Wait(500)

    return { ok = true, resource = name, state = GetResourceState(name) }
end
