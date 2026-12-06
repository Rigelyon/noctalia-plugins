--!nonstrict
-- storage.luau — Persistent JSON history store in pluginDataDir().

local storage = {}

function storage.historyPath(dataDir)
  if type(dataDir) ~= "string" or dataDir == "" then
    return nil
  end
  return dataDir .. "/history.json"
end

function storage.loadHistory(dataDir)
  local path = storage.historyPath(dataDir)
  if not path then
    return {}
  end
  if not noctalia.fileExists(path) then
    return {}
  end

  local raw, err = noctalia.readFile(path)
  if err or type(raw) ~= "string" or raw == "" then
    return {}
  end

  local decoded, jsonErr = noctalia.json.decode(raw)
  if jsonErr or type(decoded) ~= "table" then
    noctalia.log("screen_toolkit: failed to decode history.json: " .. tostring(jsonErr))
    return {}
  end

  local list = type(decoded.items) == "table" and decoded.items or decoded
  local out = {}
  for _, item in ipairs(list) do
    if type(item) == "table" and type(item.id) == "string" and type(item.kind) == "string" then
      table.insert(out, item)
    end
  end
  return out
end

function storage.saveHistory(dataDir, history)
  local path = storage.historyPath(dataDir)
  if not path then
    return false, "no_data_dir"
  end

  noctalia.mkdirAll(dataDir)
  local payload = {
    version = 1,
    items = type(history) == "table" and history or {},
  }
  local encoded, jsonErr = noctalia.json.encode(payload, true)
  if jsonErr or not encoded then
    noctalia.log("screen_toolkit: failed to encode history.json: " .. tostring(jsonErr))
    return false, jsonErr
  end

  local ok, writeErr = noctalia.writeFile(path, encoded)
  if not ok then
    noctalia.log("screen_toolkit: failed to write history.json: " .. tostring(writeErr))
    return false, writeErr
  end
  return true, nil
end

return storage
