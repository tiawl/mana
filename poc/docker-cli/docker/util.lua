-- Shared helpers for the mana docker-cli POC (FFI-backed where useful).

local Util = {}

--- Sleep for approximately `seconds` using libc usleep (avoids busy loops).
function Util.sleep(seconds)
   local usec = math.floor((tonumber(seconds) or 0) * 1e6)
   if usec <= 0 then return end
   -- Cap individual sleeps to 2s to stay responsive.
   if usec > 2000000 then usec = 2000000 end
   local ok = pcall(function()
      mana.ffi.namespace("libc")
      mana.ffi.cdef("libc", [[ int usleep(unsigned int usec); ]])
      pcall(mana.ffi.bind, "libc")
      local uint_t = mana.ffi.ctype("libc", "unsigned int")
      local n = mana.ffi.int_cast(uint_t, usec)
      mana.ffi.call(mana.ffi.C.libc.usleep, n)
   end)
   if not ok then
      -- Fallback: coarse busy-wait based on os.clock (no FFI available).
      local target = os.clock() + (usec / 1e6)
      while os.clock() < target do end
   end
end

local function fd_is_tty(fd_num)
   local ok, result = pcall(function()
      mana.ffi.namespace("libc")
      mana.ffi.cdef("libc", [[ int isatty(int fd); ]])
      pcall(mana.ffi.bind, "libc")
      local int_t = mana.ffi.ctype("libc", "int")
      local fd = mana.ffi.int_cast(int_t, fd_num)
      local r = mana.ffi.call(mana.ffi.C.libc.isatty, fd)
      return mana.ffi.number_from_int(r) ~= 0
   end)
   return ok and result or false
end

--- True when stdout is a TTY (libc isatty on fd 1).
function Util.stdout_is_tty()
   return fd_is_tty(1)
end

--- True when stderr is a TTY (libc isatty on fd 2).
function Util.stderr_is_tty()
   return fd_is_tty(2)
end

--- True when stdin is a TTY (libc isatty on fd 0).
function Util.stdin_is_tty()
   return fd_is_tty(0)
end

--- Read a small text file; returns nil on failure.
function Util.read_file(path)
   local f = io.open(path, "rb")
   if not f then return nil end
   local data = f:read("*a")
   f:close()
   return data
end

----------------------------------------------------------------------
-- REST response unwrapping
----------------------------------------------------------------------

--- REST helpers may return the decoded object, or a one-element array wrapper.
function Util.unwrap_json(res)
   if type(res) == "table" and res[1] ~= nil
      and res.Id == nil and res.id == nil and res.ID == nil
      and res.ExitCode == nil and res.Running == nil then
      if type(res[1]) == "table" then
         return res[1]
      end
   end
   return res
end

--- Extract an Id/id/ID string from a create/exec response (or array wrapper).
function Util.extract_id(res)
   res = Util.unwrap_json(res)
   if type(res) == "table" then
      local id = res.Id or res.id or res.ID
      if type(id) == "string" and id ~= "" then
         return id
      end
   elseif type(res) == "string" and res ~= "" then
      return res
   end
   return nil
end

--- True when `v` is a non-array JSON object table.
function Util.is_json_map(v)
   if type(v) ~= "table" then
      return false
   end
   -- Array-like if it has a numeric [1] and no string keys of interest is heuristic;
   -- treat as map when pairs yields at least one string key or is empty object.
   local has_string_key = false
   local has_array_index = false
   for k, _ in pairs(v) do
      if type(k) == "string" then
         has_string_key = true
      elseif type(k) == "number" then
         has_array_index = true
      end
   end
   if has_string_key then
      return true
   end
   if not has_array_index then
      return true -- empty table counts as map
   end
   return false
end

return Util
