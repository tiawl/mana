-- BuildKit progress UI for docker builder build (official-CLI-like).
-- Used via mana report callback; activated with reset(tag) around a build.

local util = require("docker.util")

local M = {}

local build_ui = {
   active = false,
   tty = false,
   lines_drawn = 0,
   vertices = {},
   by_key = {},
   by_step = {},
   total_ms = 0,
   vertex_done = 0,
   vertex_total = 0,
   image_id = nil,
   tag = nil,
   finished = false,
}

local function format_duration_ms(ms)
   if ms == nil then return "0.0s" end
   local n = tonumber(ms)
   if not n then return "0.0s" end
   if n < 0 then n = 0 end
   return string.format("%.1fs", n / 1000)
end

local function progress_line(prefix, text, duration)
   local left = prefix .. text
   local dur = duration or ""
   local width = 100
   if #left + 1 + #dur < width then
      return left .. string.rep(" ", width - #left - #dur) .. dur
   end
   return left .. " " .. dur
end

local function normalize_ref(tag)
   if not tag or tag == "" then return nil end
   local ref = tag
   if not ref:find(":", 1, true) then
      ref = ref .. ":latest"
   end
   if not ref:find("/", 1, true) then
      ref = "docker.io/library/" .. ref
   end
   return ref
end

local function ensure_vertex(key, name, step)
   local v = build_ui.by_key[key]
   if v then
      if name and name ~= "" then v.name = name end
      if step then
         v.step = step
         build_ui.by_step[step] = v
         if step > build_ui.vertex_total then build_ui.vertex_total = step end
      end
      return v
   end
   v = {
      key = key,
      name = name or key,
      step = step,
      cached = false,
      ms = 0,
      done = false,
      statuses = {},
      status_by_id = {},
   }
   build_ui.vertices[#build_ui.vertices + 1] = v
   build_ui.by_key[key] = v
   if step then
      build_ui.by_step[step] = v
      if step > build_ui.vertex_total then build_ui.vertex_total = step end
   end
   return v
end

local function find_vertex_for_status(d)
   if d.vertex and build_ui.by_key[d.vertex] then
      return build_ui.by_key[d.vertex]
   end
   local step = tonumber(d.step)
   if step and build_ui.by_step[step] then
      return build_ui.by_step[step]
   end
   return build_ui.vertices[#build_ui.vertices]
end

local function render_lines()
   local out = {}
   local n = build_ui.vertex_done
   local total = math.max(build_ui.vertex_total, n)
   local secs = format_duration_ms(build_ui.total_ms)
   local state = build_ui.finished and "FINISHED" or "..."
   local header = string.format(
      "[+] Building %s (%d/%d) %s",
      secs, n, total, state
   )
   local pad = math.max(2, 72 - #header)
   out[#out + 1] = header .. string.rep(" ", pad) .. "docker:default"

   for _, v in ipairs(build_ui.vertices) do
      local label = (v.cached and "CACHED " or "") .. (v.name or "")
      local dur = v.done and format_duration_ms(v.ms) or ""
      out[#out + 1] = progress_line(" => ", label, dur)
      for _, s in ipairs(v.statuses) do
         local sdur = s.done and format_duration_ms(s.ms) or ""
         out[#out + 1] = progress_line(" => => ", s.id or "", sdur)
      end
   end
   return out
end

local function paint()
   if not build_ui.active then return end
   local lines = render_lines()

   if build_ui.tty then
      if build_ui.lines_drawn > 0 then
         io.stderr:write(string.format("\27[%dA\27[J", build_ui.lines_drawn))
      end
      io.stderr:write(table.concat(lines, "\n") .. "\n")
      io.stderr:flush()
      build_ui.lines_drawn = #lines
   end
end

local function emit_plain_vertex(v)
   if build_ui.tty then return end
   local label = (v.cached and "CACHED " or "") .. (v.name or "")
   io.stderr:write(progress_line(" => ", label, format_duration_ms(v.ms)) .. "\n")
   io.stderr:flush()
end

local function emit_plain_status(s)
   if build_ui.tty then return end
   io.stderr:write(progress_line(" => => ", s.id or "", format_duration_ms(s.ms)) .. "\n")
   io.stderr:flush()
end

function M.reset(tag)
   build_ui.active = true
   build_ui.tty = util.stderr_is_tty()
   build_ui.lines_drawn = 0
   build_ui.vertices = {}
   build_ui.by_key = {}
   build_ui.by_step = {}
   build_ui.total_ms = 0
   build_ui.vertex_done = 0
   build_ui.vertex_total = 0
   build_ui.image_id = nil
   build_ui.tag = tag
   build_ui.finished = false
end

--- mana report callback: format BuildKit note events; return 1 to suppress default printer.
function M.report(rec)
   if not rec then return 0 end
   if not build_ui.active then return 0 end

   local d = rec.details
   if type(d) ~= "table" then
      return 0
   end

   if rec.level == "warning" then
      if d.kind == "warning" or d.short then
         io.stderr:write(" WARNING: " .. tostring(d.short or "") .. "\n")
         io.stderr:flush()
         if build_ui.tty then
            build_ui.lines_drawn = 0
         end
         return 1
      end
      return 0
   end

   if rec.level ~= "note" then
      return 0
   end

   local kind = d.kind
   if not kind then return 0 end

   if kind == "vertex" then
      local key = d.digest or d.name or tostring(d.step or "?")
      local v = ensure_vertex(key, d.name, tonumber(d.step))
      if d.phase == "start" then
         if d.cached == true then v.cached = true end
         paint()
      elseif d.phase == "done" then
         v.done = true
         v.cached = (d.cached == true) or v.cached
         v.ms = tonumber(d.duration_ms) or v.ms or 0
         if d.name and d.name ~= "" then v.name = d.name end
         build_ui.total_ms = build_ui.total_ms + (tonumber(d.duration_ms) or 0)
         build_ui.vertex_done = build_ui.vertex_done + 1
         emit_plain_vertex(v)
         paint()
      end
      return 1

   elseif kind == "status" then
      local v = find_vertex_for_status(d)
      if not v then return 1 end
      local id = d.id or ""
      local s = v.status_by_id[id]
      if not s then
         s = { id = id, ms = 0, done = false }
         v.statuses[#v.statuses + 1] = s
         v.status_by_id[id] = s
      end
      if d.phase == "start" then
         paint()
      elseif d.phase == "done" then
         s.done = true
         s.ms = tonumber(d.duration_ms) or 0
         emit_plain_status(s)
         paint()
      end
      return 1

   elseif kind == "log" then
      return 1

   elseif kind == "image_id" then
      local id = d.id or ""
      build_ui.image_id = id
      local v = find_vertex_for_status(d) or build_ui.vertices[#build_ui.vertices]
      if v then
         local sid = "writing image " .. id
         if not v.status_by_id[sid] then
            local s = { id = sid, ms = 0, done = true }
            v.statuses[#v.statuses + 1] = s
            v.status_by_id[sid] = s
            emit_plain_status(s)
         end
      end
      paint()
      return 1
   end

   return 0
end


function M.finish(tag)
   if not build_ui.active then return end
   build_ui.finished = true

   local ref = normalize_ref(tag or build_ui.tag)
   if ref then
      local v = build_ui.vertices[#build_ui.vertices]
      if v then
         local sid = "naming to " .. ref
         if not v.status_by_id[sid] then
            local s = { id = sid, ms = 0, done = true }
            v.statuses[#v.statuses + 1] = s
            v.status_by_id[sid] = s
            emit_plain_status(s)
         end
      end
   end

   if build_ui.tty then
      paint()
   else
      local n = build_ui.vertex_done
      local total = math.max(build_ui.vertex_total, n)
      local secs = format_duration_ms(build_ui.total_ms)
      local header = string.format(
         "[+] Building %s (%d/%d) FINISHED",
         secs, n, total
      )
      local pad = math.max(2, 72 - #header)
      io.stderr:write(header .. string.rep(" ", pad) .. "docker:default\n")
      io.stderr:flush()
   end
   build_ui.active = false
end

M.ui = build_ui

return M
