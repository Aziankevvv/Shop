-- Read-only connection check for the shop's inventory setup.
local ok, cfg = pcall(dofile, 'shop_config.lua')
if not ok or type(cfg) ~= 'table' then
  print('Cannot load shop_config.lua: ' .. tostring(cfg))
  return
end

local function inspect(name, stock)
  local inv = peripheral.wrap(name)
  print((stock and 'Stock: ' or 'Output: ') .. name)
  if not inv then print('  NOT FOUND'); return nil end
  local missing = {}
  local required = stock and {'list', 'pushItems'} or {'list', 'size'}
  for _, method in ipairs(required) do
    if type(inv[method]) ~= 'function' then missing[#missing + 1] = method end
  end
  if stock and type(inv.getItemMeta) ~= 'function' and type(inv.getItemDetail) ~= 'function' then
    missing[#missing + 1] = 'getItemMeta/getItemDetail'
  end
  if #missing > 0 then print('  Missing: ' .. table.concat(missing, ', ')) end
  if type(inv.list) == 'function' then
    local success, items = pcall(inv.list)
    if success and type(items) == 'table' then
      local slots, total = 0, 0
      for _, item in pairs(items) do
        slots = slots + 1
        total = total + (tonumber(item.count) or 0)
      end
      print('  ' .. slots .. ' occupied slots, ' .. total .. ' items')
      if not stock and slots > 0 then print('  Empty output before purchasing') end
    else
      print('  Cannot read inventory: ' .. tostring(items))
    end
  end
  return inv
end

print('SHOP CONNECTION CHECK')
print('No items moved; no bank contact.')
local outputName = cfg.output
if type(outputName) ~= 'string' or type(cfg.stocks) ~= 'table' then
  print('Invalid stock/output configuration')
  return
end
inspect(outputName, false)
for _, name in ipairs(cfg.stocks) do
  local inv = inspect(name, true)
  if inv then
    if type(inv.getTransferLocations) ~= 'function' then
      print('  Transfer locations unavailable')
    else
      local success, locations = pcall(inv.getTransferLocations)
      if not success or type(locations) ~= 'table' then
        print('  Transfer location check failed: ' .. tostring(locations))
      else
        local found = false
        for _, location in pairs(locations) do
          if location == outputName then found = true end
        end
        if found then
          print('  Output is listed as a target')
          print('  Actual transfer is not tested')
        else
          print('  OUTPUT NOT IN TARGET LIST')
          local count = 0
          for _, location in pairs(locations) do
            count = count + 1
            if count <= 5 then print('  Target: ' .. tostring(location)) end
          end
          if count == 0 then print('  No targets reported') end
          if count > 5 then print('  ... ' .. (count - 5) .. ' more targets') end
        end
      end
    end
  end
end
if fs.exists('/shop_open_purchase') or fs.exists('/shop_open_purchase.bak') or fs.exists('/shop_open_purchase.new') then
  print('OPEN PURCHASE: check bank and delivery')
end
