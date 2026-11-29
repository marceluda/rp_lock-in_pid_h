-- lockin-transport-common v1 (lua/data.lua) -- canonical copy: rp_lock-in_pid_h/lock_in+pid_harmonic/lua/data.lua
-- Do not edit the copies in other Apps: edit the canonical one and run rp_lock-in_pid_h/resources/sync_transport.sh.
--
-- POST /<App id>/data (location of the nginx.conf of the App, content_by_lua_file of this file). Same request and answer
-- as POST /data of the rp_module, {"datasets":{"params":{...}}} -> {"app":{"id":...},"datasets":{"params":{...}},
-- "status":"OK"}, but without its fd leak (every POST /data leaves its connection open in the nginx worker until the
-- worker dies, reportes/nginx_close_wait.md): the body is read with ngx.req.read_body() and lua-nginx-module finalizes
-- the request. Used by the page (probeApp() and the params) and by the remote clients (control_finn.py).
--
-- App-generic: the App id is taken from the URI (/<App id>/data; the location is exact, so it is the one of the
-- nginx.conf that includes this file). It calls rp_lua_data() of src/lua_data.c in THAT App's controllerhf.so through
-- LuaJIT FFI, only if the rp_module has it loaded: dlopen(RTLD_NOW | RTLD_NOLOAD) returns the loaded instance (same
-- file) or NULL, never a second copy (a copy not initialized by rp_app_init() would touch the FPGA with its own, empty
-- state). The nginx worker serves the requests in one thread: the App can not be unloaded during this call.
-- With another App loaded (or none) it answers status ERROR and app.id = that App ('' if none), as the probe needs.
--
-- FROZEN FFI CONTRACT (see src/lua_data.c): const char *rp_lua_data(const char *body, int len), typedef name
-- lpjs_rp_lua_data_fn. ffi.cdef declarations live as long as the worker and are shared by every App: the first one
-- wins, a second one raises an error (ignored by pcall). Never change them: a new signature needs new names.
--
-- Errors of this file give a 500 on this request only (it is loaded with content_by_lua_file at the request time).
-- Tested on Red Pitaya OS 2.00-35 (2.04-35 image, nginx 1.19.10 + lua-nginx-module + LuaJIT 2.1).

local ffi = require("ffi")

pcall(ffi.cdef, "void *dlopen(const char *file, int mode);")
pcall(ffi.cdef, "void *dlsym(void *handle, const char *name);")
pcall(ffi.cdef, "int dlclose(void *handle);")
pcall(ffi.cdef, "typedef const char *(*lpjs_rp_lua_data_fn)(const char *body, int len);")

local APPS_DIR = "/opt/redpitaya/www/apps/"
local RTLD_NOW, RTLD_NOLOAD = 2, 4             -- glibc (also ARM)

ngx.header["Content-Type"]  = "application/json"
ngx.header["Cache-Control"] = "no-store"

-- App id: /<App id>/data. Only the characters of an App folder name (no "/" nor "..")
local APP_ID = ngx.var.uri:match("^/([^/]+)/data$")
if not APP_ID or not APP_ID:match("^[%w%._%+%-]+$") or APP_ID:find("..", 1, true) then
    ngx.status = 404
    ngx.say('{"status":"ERROR","reason":"bad App id in the URI"}')
    return
end
local SO = APPS_DIR .. APP_ID .. "/controllerhf.so"

local method = ngx.req.get_method()
if method ~= "POST" and method ~= "GET" then
    ngx.status = 405
    ngx.say('{"status":"ERROR","reason":"POST or GET only"}')
    return
end

-- body (GET or empty POST: probe, as POST /data with "params":{})
local body = ""
if method == "POST" then
    ngx.req.read_body()
    body = ngx.req.get_body_data()
    if not body then
        local fname = ngx.req.get_body_file()      -- body bigger than client_body_buffer_size: nginx wrote it to a file
        if fname then
            local fh = io.open(fname, "rb")
            if fh then
                body = fh:read("*a")
                fh:close()
            end
        end
    end
    body = body or ""
end

-- Id of the App loaded by the rp_module when it is not this one ('' if none). The rp_module keeps open only the
-- controllerhf.so of the loaded App (it dlclose()s the others after listing them): dlopen(RTLD_NOLOAD) on each
-- apps/<id>/controllerhf.so finds it (and loads nothing). The folder name is the App id of /bazaar.
local function loaded_app_id()
    local p = io.popen("ls -1 " .. APPS_DIR .. " 2>/dev/null")
    if not p then
        return ""
    end
    local list = p:read("*a") or ""
    p:close()
    for name in list:gmatch("[^\n]+") do
        if name ~= APP_ID and name:match("^[%w%._%+%-]+$") then
            local hh = ffi.C.dlopen(APPS_DIR .. name .. "/controllerhf.so", RTLD_NOW + RTLD_NOLOAD)
            if hh ~= nil then
                ffi.C.dlclose(hh)
                return name
            end
        end
    end
    return ""
end

local h = ffi.C.dlopen(SO, RTLD_NOW + RTLD_NOLOAD)
if h == nil then
    -- this App is not the loaded one: app.id = the loaded one ('' if none), as the "app" of POST /data
    local other = loaded_app_id()
    ngx.say('{"app":{"id":"' .. other .. '"},"status":"ERROR","reason":"Application not loaded (' .. APP_ID .. ')' ..
            (other ~= "" and ('; loaded: ' .. other) or '') .. '"}')
    return
end

local ok, out = pcall(function()
    local sym = ffi.C.dlsym(h, "rp_lua_data")
    if sym == nil then
        return '{"app":{"id":"' .. APP_ID .. '"},"status":"ERROR","reason":"rp_lua_data not found in controllerhf.so"}'
    end
    local fn = ffi.cast("lpjs_rp_lua_data_fn", sym)
    local r = fn(body, #body)
    if r == nil then
        return '{"app":{"id":"' .. APP_ID .. '"},"status":"ERROR","reason":"no answer"}'
    end
    return ffi.string(r)
end)
ffi.C.dlclose(h)                                    -- the reference of dlopen() above (the rp_module keeps its own)

if not ok then
    ngx.log(ngx.ERR, APP_ID .. "/data: ", tostring(out))
    ngx.status = 500
    ngx.say('{"app":{"id":"' .. APP_ID .. '"},"status":"ERROR","reason":"lua error"}')
    return
end
ngx.print(out)
