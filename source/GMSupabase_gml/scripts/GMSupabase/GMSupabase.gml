// GMSupabase: Supabase for GameMaker, in plain GML (http_request and the built-in WebSockets). No native library.
// This file: start and end, settings, the HTTP layer every part uses, and small helpers.
// The parts: GMSupabase_auth (players), GMSupabase_db (tables and functions), GMSupabase_realtime (channels),
// GMSupabase_storage (files), GMSupabase_crypto (SHA-256 and base64url for the OAuth sign-in).
// Not made or approved by Supabase. Supabase is a trademark of Supabase Inc.

#macro SUPABASE_VERSION "1.0.0"

/// Why something didn't work: SupabaseResult.error
enum SupabaseError { None, NotReady, BadArgument, Network, Timeout, Http, BadAnswer, NoSession, Cancelled }

global.__supabase = undefined;
global.__supabase_problem = "";

/// Settings for supabase_init. Change the fields you need: new SupabaseOptions()
function SupabaseOptions() constructor
{
    save_session = true;              // keep the player signed in between runs (a file in the game's save area)
    save_file = "supabase_session.json";
    auto_refresh = true;              // renew the access token before it runs out, and once when the server says it ran out
    timeout_seconds = 20;             // how long to wait for an answer
    schema = "public";                // the database schema for supabase_from and supabase_rpc
    heartbeat_seconds = 25;           // Realtime: how often to tell the server the connection is alive
    reconnect_seconds = [1, 2, 5, 10];// Realtime: waits between tries after a lost connection; the last one repeats
    debug = false;                    // show_debug_message for every request and Realtime message
}

/// What every callback gets. Only the fields of that call are filled in
function SupabaseResult() constructor
{
    ok = false;
    error = SupabaseError.None;
    status = 0;                       // the HTTP code, 0 without an answer
    code = "";                        // the server's own code: PostgREST "23505", Auth "invalid_credentials", Storage "not_found"...
    message = "";                     // for a log, not for players
    data = undefined;                 // the answer as JSON (struct or array), or undefined
    text = "";                        // the answer as it came
    count = -1;                       // supabase_from(...).count(): the number of rows, -1 when not asked
    session = undefined;              // auth calls: a SupabaseSession, or undefined
    user = undefined;                 // auth calls: the user as a struct
    url = "";                         // signed URLs, OAuth
    file = "";                        // supabase_storage_download: where the file was saved
}

// ---- start and end

/// Connects the game to a Supabase project. Call it once, at the start. A saved session is loaded, and renewed when it ran out
/// @param {String} _url   "https://<project>.supabase.co", or "http://127.0.0.1:54321" for a local Supabase
/// @param {String} _key   the project's publishable key ("sb_publishable_...") or its anon key. Never the secret or service_role key
/// @param {Struct.SupabaseOptions} _options
/// @returns {Bool} false: see supabase_get_last_error
function supabase_init(_url, _key, _options = undefined)
{
    if (_options == undefined) _options = new SupabaseOptions();
    if (!is_string(_url) || !__supabase_address_ok(_url)) return __supabase_fail("the address must be https://..., or http:// on this computer or the local network");
    if (!is_string(_key) || string_length(_key) < 10 || string_length(_key) > 4096 || !__supabase_plain(_key, 10, 4096, ".")) return __supabase_fail("the key is missing or damaged");
    if (string_pos("sb_secret_", _key) == 1 || __supabase_jwt_role(_key) == "service_role") return __supabase_fail("never put the secret or service_role key in a game: anyone can read it there");
    if (!is_struct(_options)) return __supabase_fail("the options must be a SupabaseOptions");
    supabase_shutdown();
    while (string_char_at(_url, string_length(_url)) == "/") _url = string_delete(_url, string_length(_url), 1);
    var _s = {
        url: _url, key: _key, options: _options, patience: max(2, _options.timeout_seconds),
        requests: [], session: undefined, listeners: [], refreshing: false, refresh_waiters: [], refresh_at: 0, refresh_fails: 0,
        source: undefined, oauth: undefined, oauth_idle: undefined,
        rt: { socket: -1, state: "closed", channels: [], ref: 0, pending: [], beat_at: 0, beat_ref: "", beat_sent: 0, tries: 0, again_at: 0, wanted: false, opened_at: 0, token: "" }
    };
    global.__supabase = _s;
    _s.source = time_source_create(time_source_global, 0.1, time_source_units_seconds, __supabase_tick, [], -1);
    time_source_start(_s.source);
    __supabase_keep_object();
    if (_options.save_session) __supabase_session_load();
    return true;
}

/// Stops everything: requests, Realtime, timers. No callback comes after this. The saved session stays
function supabase_shutdown()
{
    var _s = global.__supabase;
    if (_s == undefined) return;
    __supabase_rt_close(_s, false);
    if (_s.oauth != undefined) __supabase_oauth_stop(_s, true);
    __supabase_oauth_drop_idle(_s);
    time_source_stop(_s.source);
    time_source_destroy(_s.source);
    global.__supabase = undefined;
    instance_activate_object(obj_supabase);
    instance_destroy(obj_supabase);
}

/// @returns {Bool}
function supabase_is_ready() { return global.__supabase != undefined; }

/// What was wrong with the last call that returned false or undefined
/// @returns {String}
function supabase_get_last_error() { return global.__supabase_problem; }

/// @returns {String}
function supabase_get_version() { return SUPABASE_VERSION; }

/// The project's address, as given to supabase_init
/// @returns {String}
function supabase_get_url() { return global.__supabase == undefined ? "" : global.__supabase.url; }

/// Calls an Edge Function: POST <url>/functions/v1/<name>. result.data is its JSON answer, result.text its text
/// @param {String} _name
/// @param {Any} _body  a struct or array (sent as JSON), a string, or undefined
/// @param {Function} _callback
/// @param {String} _method  "POST" (default), "GET", "PUT", "PATCH" or "DELETE"
/// @returns {Bool}
function supabase_functions_invoke(_name, _body, _callback, _method = "POST")
{
    if (!__supabase_plain(_name, 1, 128)) return __supabase_fail("not a function name");
    if (!array_contains(["POST", "GET", "PUT", "PATCH", "DELETE"], _method)) return __supabase_fail("method must be POST, GET, PUT, PATCH or DELETE");
    var _text = is_undefined(_body) ? "" : (is_string(_body) ? _body : supabase_json_stringify(_body));
    var _type = is_string(_body) ? "text/plain" : "application/json";
    return __supabase_request({ method: _method, path: "/functions/v1/" + _name, body: _text, type: _type, callback: _callback });
}

// ---- inside: the HTTP layer

function __supabase_fail(_text)
{
    global.__supabase_problem = _text;
    if (global.__supabase != undefined && global.__supabase.options.debug) show_debug_message("[GMSupabase] " + _text);
    return false;
}

function __supabase_now() { return get_timer() / 1000000; }

/// Seconds since 1970 (UTC), from the device's clock
function __supabase_unix_now()
{
    var _tz = date_get_timezone();
    date_set_timezone(timezone_utc);
    var _t = (date_current_datetime() - 25569) * 86400;
    date_set_timezone(_tz);
    return floor(_t);
}

function __supabase_log(_text)
{
    if (global.__supabase != undefined && global.__supabase.options.debug) show_debug_message("[GMSupabase] " + _text);
}

/// The object only listens for answers. It comes back when a room change or instance_deactivate_all took it away
function __supabase_keep_object()
{
    if (instance_exists(obj_supabase)) return;
    instance_activate_object(obj_supabase);
    if (!instance_exists(obj_supabase)) instance_create_depth(0, 0, 0, obj_supabase);
}

/// The host of an address, "" when something is odd in it
function __supabase_host(_url)
{
    var _a = string_pos("://", _url);
    if (_a == 0) return "";
    var _rest = string_delete(_url, 1, _a + 2), _n = string_length(_rest), _host = "";
    for (var _i = 1; _i <= _n; _i++)
    {
        var _c = string_char_at(_rest, _i);
        if (_c == "/" || _c == "?" || _c == "#") break;
        _host += _c;
    }
    if (string_pos("@", _host) > 0 || string_pos("\\", _url) > 0) return "";
    var _p = string_pos(":", _host);
    return string_lower(_p > 0 ? string_copy(_host, 1, _p - 1) : _host);
}

/// http only for this computer and private networks (a local Supabase); https anywhere
function __supabase_is_local_host(_h)
{
    if (_h == "localhost" || _h == "127.0.0.1" || _h == "10.0.2.2" || string_pos("192.168.", _h) == 1 || string_pos("10.", _h) == 1) return true;
    if (string_pos("172.", _h) == 1)
    {
        var _b = real(string_digits(string_copy(_h, 5, 3)));
        return _b >= 16 && _b <= 31;
    }
    return string_length(_h) > 6 && string_copy(_h, string_length(_h) - 5, 6) == ".local";
}

function __supabase_address_ok(_url)
{
    if (string_length(_url) > 2048) return false;
    for (var _i = 1; _i <= string_length(_url); _i++) { var _c = string_ord_at(_url, _i); if (_c <= 32 || _c == 34 || _c == 60 || _c == 62 || _c >= 127) return false; }
    var _h = __supabase_host(_url);
    if (_h == "") return false;
    if (string_pos("?", _url) > 0 || string_pos("#", _url) > 0) return false;
    if (string_pos("https://", _url) == 1) return true;
    return string_pos("http://", _url) == 1 && __supabase_is_local_host(_h);
}

/// Letters, digits, - and _ ; _more: other characters allowed
function __supabase_plain(_t, _min, _max, _more = "")
{
    if (!is_string(_t)) return false;
    var _n = string_length(_t);
    if (_n < _min || _n > _max) return false;
    for (var _i = 1; _i <= _n; _i++)
    {
        var _c = string_ord_at(_t, _i);
        if (!((_c >= 48 && _c <= 57) || (_c >= 65 && _c <= 90) || (_c >= 97 && _c <= 122) || _c == 45 || _c == 95 || string_pos(chr(_c), _more) > 0)) return false;
    }
    return true;
}

/// Percent-encodes text for a URL (UTF-8). Letters, digits and - _ . ~ stay; _keep: more characters that stay (such as "/")
function __supabase_url_encode(_text, _keep = "")
{
    _text = string(_text);
    var _n = string_byte_length(_text);
    if (_n == 0) return "";
    var _b = buffer_create(_n + 1, buffer_fixed, 1);
    buffer_write(_b, buffer_text, _text);
    buffer_seek(_b, buffer_seek_start, 0);
    var _out = "";
    static _hex = "0123456789ABCDEF";
    for (var _i = 0; _i < _n; _i++)
    {
        var _c = buffer_read(_b, buffer_u8);
        if ((_c >= 48 && _c <= 57) || (_c >= 65 && _c <= 90) || (_c >= 97 && _c <= 122) || _c == 45 || _c == 95 || _c == 46 || _c == 126 || (_c < 128 && _keep != "" && string_pos(chr(_c), _keep) > 0)) _out += chr(_c);
        else _out += "%" + string_char_at(_hex, (_c >> 4) + 1) + string_char_at(_hex, (_c & 15) + 1);
    }
    buffer_delete(_b);
    return _out;
}

/// A storage path: each part encoded, the slashes kept. No "..", no empty parts
function __supabase_path_ok(_p)
{
    if (!is_string(_p) || string_length(_p) < 1 || string_length(_p) > 1024) return false;
    if (string_char_at(_p, 1) == "/" || string_char_at(_p, string_length(_p)) == "/" || string_pos("//", _p) > 0 || string_pos("\\", _p) > 0) return false;
    var _parts = string_split(_p, "/");
    for (var _i = 0; _i < array_length(_parts); _i++) if (_parts[_i] == "." || _parts[_i] == "..") return false;
    for (var _i = 1; _i <= string_length(_p); _i++) if (string_ord_at(_p, _i) < 32) return false;
    return true;
}

/// The role inside a JWT ("anon", "authenticated", "service_role"), "" when it is no JWT
function __supabase_jwt_role(_jwt)
{
    var _p = __supabase_jwt_payload(_jwt);
    return (is_struct(_p) && is_string(_p[$ "role"])) ? _p.role : "";
}

/// The middle part of a JWT as a struct, or undefined. Not checked: only the server can check a token
function __supabase_jwt_payload(_jwt)
{
    if (!is_string(_jwt) || string_length(_jwt) > 16384) return undefined;
    var _parts = string_split(_jwt, ".");
    if (array_length(_parts) != 3) return undefined;
    var _t = supabase_base64url_decode_text(_parts[1]);
    if (_t == "") return undefined;
    try { var _j = json_parse(_t); return is_struct(_j) ? _j : undefined; } catch (_e) { return undefined; }
}

/// Sends a request. _r: { method, path, body (string or buffer), type, headers (struct), callback, auth (true: the player's token
/// when signed in), raw (true: don't read the answer as JSON), retried, kind, done (function(_result, _r) called before the callback) }
function __supabase_request(_r)
{
    var _s = global.__supabase;
    if (_s == undefined) return __supabase_fail("call supabase_init first");
    var _cb = _r[$ "callback"];
    if (_cb != undefined && !is_callable(_cb)) return __supabase_fail("the callback must be a function");
    if (!variable_struct_exists(_r, "headers")) _r.headers = {};
    if (!variable_struct_exists(_r, "auth")) _r.auth = true;
    if (!variable_struct_exists(_r, "body")) _r.body = "";
    if (!variable_struct_exists(_r, "type")) _r.type = "application/json";
    if (!variable_struct_exists(_r, "raw")) _r.raw = false;
    if (!variable_struct_exists(_r, "retried")) _r.retried = false;
    if (!variable_struct_exists(_r, "done")) _r.done = undefined;
    if (!variable_struct_exists(_r, "kind")) _r.kind = "";
    _r.call = -1;
    _r.sent_at = 0;
    _r.cancelled = false;
    array_push(_s.requests, _r);
    // a token that runs out within 10 seconds is renewed first; the request waits for it
    if (_r.auth && _s.session != undefined && _s.options.auto_refresh && _r.kind != "refresh" && __supabase_session_expiring(_s.session, 10))
    {
        __supabase_refresh_then(_r);
        return true;
    }
    __supabase_send(_r);
    return true;
}

function __supabase_send(_r)
{
    var _s = global.__supabase, _m = ds_map_create();
    __supabase_keep_object();
    _m[? "apikey"] = _s.key;
    var _bearer = "";
    if (_r.auth && _s.session != undefined) _bearer = _s.session.access_token;
    else if (string_pos("eyJ", _s.key) == 1) _bearer = _s.key;   // the old anon key is a JWT; the new publishable key goes in apikey only
    if (_bearer != "") _m[? "Authorization"] = "Bearer " + _bearer;
    _m[? "X-Client-Info"] = "gmsupabase/" + SUPABASE_VERSION;
    if (!is_string(_r.body) || _r.body != "") _m[? "Content-Type"] = _r.type;   // a buffer, or text that isn't empty
    var _names = variable_struct_get_names(_r.headers);
    for (var _i = 0; _i < array_length(_names); _i++) _m[? _names[_i]] = _r.headers[$ _names[_i]];
    _r.sent_at = __supabase_now();
    var _url = _s.url + _r.path;
    __supabase_log(_r.method + " " + _url);
    _r.call = http_request(_url, _r.method, _m, _r.body);
    ds_map_destroy(_m);
}

/// Renews the token, then sends _r (or answers it with NoSession when that fails)
function __supabase_refresh_then(_r)
{
    var _s = global.__supabase;
    array_push(_s.refresh_waiters, _r);
    if (!_s.refreshing) __supabase_refresh_start(undefined);
}

/// Called by obj_supabase's Async HTTP event
function __supabase_http_async()
{
    var _s = global.__supabase;
    if (_s == undefined) return;
    var _call = async_load[? "id"], _r = undefined, _at = -1;
    for (var _i = 0; _i < array_length(_s.requests); _i++) if (_s.requests[_i].call == _call) { _r = _s.requests[_i]; _at = _i; break; }
    if (_r == undefined) return;
    var _status = async_load[? "status"];
    if (_status == 1) return;   // still downloading (http_get_file reports progress)
    array_delete(_s.requests, _at, 1);
    var _res = new SupabaseResult();
    var _code = async_load[? "http_status"];
    _res.status = is_real(_code) ? _code : 0;
    var _text = async_load[? "result"];
    _res.text = is_string(_text) ? _text : "";
    __supabase_log("answer " + string(_res.status) + " (" + string(string_length(_res.text)) + " bytes) for " + _r.path);
    // a cut line or no server: Windows says 200 without text and a status below 0, Android 404 with status -1, Apple 0
    if (_status < 0 && (_res.text == "" || _res.status == 0 || (_res.status == 404 && os_type == os_android)))
    {
        _res.error = SupabaseError.Network;
        _res.status = 0;
        _res.message = "no connection to the server";
        __supabase_finish(_r, _res);
        return;
    }
    var _headers = async_load[? "response_headers"];
    if (_r.kind == "count" || variable_struct_exists(_r.headers, "Prefer") && string_pos("count=", _r.headers.Prefer) > 0) _res.count = __supabase_count_from(_headers);
    if (!_r.raw && _res.text != "")
    {
        try { _res.data = json_parse(_res.text); } catch (_e) { _res.data = undefined; }
    }
    if (_res.status >= 200 && _res.status < 300)
    {
        _res.ok = true;
        if (!_r.raw && _res.text != "" && _res.data == undefined && __supabase_wants_json(_r))
        {
            _res.ok = false;
            _res.error = SupabaseError.BadAnswer;
            _res.message = "the answer is not JSON";
        }
    }
    else
    {
        _res.error = SupabaseError.Http;
        __supabase_read_error(_res);
        // Apple's runners replace the body of a 401 that has WWW-Authenticate ("Authentication needed"): the headers still tell
        if (_res.code == "" && ds_exists(_headers, ds_type_map))
        {
            var _ps = __supabase_header(_headers, "proxy-status");
            var _ep = string_pos("error=", _ps);
            if (_ep > 0) _res.code = string_trim(string_delete(_ps, 1, _ep + 5));
            var _wa = __supabase_header(_headers, "www-authenticate");
            var _dp = string_pos("error_description=", _wa);
            if (_dp > 0 && !is_struct(_res.data)) _res.message = "HTTP " + string(_res.status) + ": " + string_replace_all(string_delete(_wa, 1, _dp + 17), "\"", "");
        }
        // the token ran out (another device, a sleeping game, a wrong clock): renew it once and ask again
        if (_res.status == 401 && _r.auth && !_r.retried && _s.session != undefined && _s.options.auto_refresh && _r.kind != "refresh" && __supabase_is_expired_answer(_res))
        {
            _r.retried = true;
            array_push(_s.requests, _r);
            _r.call = -1;
            __supabase_refresh_then(_r);
            return;
        }
    }
    __supabase_finish(_r, _res);
}

function __supabase_wants_json(_r)
{
    return string_pos("/rest/v1/", _r.path) == 1 || string_pos("/auth/v1/", _r.path) == 1;
}

function __supabase_is_expired_answer(_res)
{
    var _t = string_lower(_res.message + " " + _res.code);
    return string_pos("expired", _t) > 0 || string_pos("pgrst301", _t) > 0 || string_pos("pgrst303", _t) > 0 || string_pos("bad_jwt", _t) > 0 || string_pos("invalid jwt", _t) > 0 || string_pos("exp", _t) > 0;
}

/// Fills code and message from the error formats of PostgREST, Auth, Storage and Realtime
function __supabase_read_error(_res)
{
    var _d = _res.data;
    _res.message = "HTTP " + string(_res.status);
    if (!is_struct(_d))
    {
        if (_res.text != "" && string_length(_res.text) < 400) _res.message += ": " + _res.text;
        return;
    }
    var _code = _d[$ "error_code"] ?? _d[$ "code"] ?? _d[$ "error"] ?? _d[$ "statusCode"];
    if (!is_undefined(_code)) _res.code = string(_code);
    var _msg = _d[$ "msg"] ?? _d[$ "message"] ?? _d[$ "error_description"] ?? _d[$ "error"];
    if (is_string(_msg)) _res.message = _msg;
    var _details = _d[$ "details"];
    if (is_string(_details) && _details != "") _res.message += " (" + _details + ")";
}

/// One answer header by name (any case), or ""
function __supabase_header(_headers, _name)
{
    var _k = ds_map_find_first(_headers);
    repeat (ds_map_size(_headers))
    {
        if (is_string(_k) && string_lower(_k) == _name) { var _v = _headers[? _k]; return is_string(_v) ? _v : ""; }
        _k = ds_map_find_next(_headers, _k);
    }
    return "";
}

/// "0-9/57" in Content-Range gives 57
function __supabase_count_from(_headers)
{
    if (!ds_exists(_headers, ds_type_map)) return -1;
    var _v = undefined, _k = ds_map_find_first(_headers);
    repeat (ds_map_size(_headers))
    {
        if (is_string(_k) && string_lower(_k) == "content-range") { _v = _headers[? _k]; break; }
        _k = ds_map_find_next(_headers, _k);
    }
    if (!is_string(_v)) return -1;
    var _p = string_pos("/", _v);
    if (_p == 0) return -1;
    var _n = string_delete(_v, 1, _p);
    if (_n == "*" || string_digits(_n) != _n || _n == "") return -1;
    return real(_n);
}

function __supabase_finish(_r, _res)
{
    if (_r.cancelled)
    {
        var _wb = _r[$ "web_buffer"];
        if (_wb != undefined && buffer_exists(_wb)) buffer_delete(_wb);
        return;
    }
    if (_r.done != undefined) _r.done(_res, _r);
    var _cb = _r[$ "callback"];
    if (_cb != undefined) _cb(_res);
}

/// Answers a request without asking the server (a failure found here)
function __supabase_answer_now(_r, _error, _text)
{
    var _s = global.__supabase;
    for (var _i = 0; _i < array_length(_s.requests); _i++) if (_s.requests[_i] == _r) { array_delete(_s.requests, _i, 1); break; }
    var _res = new SupabaseResult();
    _res.error = _error;
    _res.message = _text;
    __supabase_finish(_r, _res);
}

function __supabase_copy(_a)
{
    var _n = array_length(_a), _b = array_create(_n, undefined);
    for (var _i = 0; _i < _n; _i++) _b[_i] = _a[_i];
    return _b;
}

/// Ten times a second: time limits, the token's renewal, Realtime's heartbeat and reconnection
function __supabase_tick()
{
    var _s = global.__supabase;
    if (_s == undefined) return;
    __supabase_keep_object();
    var _now = __supabase_now(), _list = __supabase_copy(_s.requests);
    for (var _i = 0; _i < array_length(_list); _i++)
    {
        var _r = _list[_i];
        if (_r.call < 0 || _r.cancelled) continue;
        var _limit = _s.patience * (variable_struct_exists(_r, "slow") ? 6 : 1);
        if (_now - _r.sent_at > _limit)
        {
            _r.call = -1;
            __supabase_answer_now(_r, SupabaseError.Timeout, "no answer in time");
            if (global.__supabase != _s) return;   // a callback called supabase_shutdown or supabase_init
        }
    }
    __supabase_auth_tick(_s, _now);
    if (global.__supabase != _s) return;
    __supabase_rt_tick(_s, _now);
    if (global.__supabase != _s) return;
    if (_s.oauth != undefined) __supabase_oauth_tick(_s, _now);
    if (_s.oauth_idle != undefined && _now > _s.oauth_idle.until) __supabase_oauth_drop_idle(_s);
}

// ---- files in the save area

function __supabase_file_write(_name, _text)
{
    var _f = file_text_open_write(_name);
    if (_f < 0) return false;
    file_text_write_string(_f, _text);
    file_text_close(_f);
    return true;
}

function __supabase_file_read(_name)
{
    if (!file_exists(_name)) return "";
    var _f = file_text_open_read(_name);
    if (_f < 0) return "";
    var _t = "";
    while (!file_text_eof(_f)) { _t += file_text_read_string(_f); file_text_readln(_f); }
    file_text_close(_f);
    return _t;
}

// ---- JSON out

/// Writes a value as JSON. Unlike json_stringify, whole numbers come out as 2, not 2.0: Postgres refuses "2.0" for an integer
/// column. Structs, arrays, strings, numbers, true/false, undefined (null). Functions in structs are left out
/// @param {Any} _value
/// @returns {String}
function supabase_json_stringify(_value) { return __supabase_json(_value, 0); }

function __supabase_json(_v, _depth)
{
    if (_depth > 64) return "null";
    if (is_string(_v)) return __supabase_json_text(_v);
    if (is_bool(_v)) return _v ? "true" : "false";
    if (is_undefined(_v)) return "null";
    if (is_int64(_v) || is_int32(_v)) return string(_v);
    if (is_array(_v))
    {
        var _out = "[";
        for (var _i = 0; _i < array_length(_v); _i++) _out += (_i > 0 ? "," : "") + __supabase_json(_v[_i], _depth + 1);
        return _out + "]";
    }
    if (is_struct(_v))
    {
        var _names = variable_struct_get_names(_v), _out2 = "{", _first = true;
        for (var _i = 0; _i < array_length(_names); _i++)
        {
            var _x = _v[$ _names[_i]];
            if (is_method(_x)) continue;
            _out2 += (_first ? "" : ",") + __supabase_json_text(_names[_i]) + ":" + __supabase_json(_x, _depth + 1);
            _first = false;
        }
        return _out2 + "}";
    }
    if (is_real(_v)) return __supabase_num(_v);
    return "null";
}

function __supabase_json_text(_t)
{
    var _out = "\"", _n = string_length(_t), _from = 1;
    for (var _i = 1; _i <= _n; _i++)
    {
        var _c = string_ord_at(_t, _i);
        if (_c >= 32 && _c != 34 && _c != 92) continue;
        _out += string_copy(_t, _from, _i - _from);
        _from = _i + 1;
        switch (_c)
        {
            case 34: _out += "\\\""; break;
            case 92: _out += "\\\\"; break;
            case 10: _out += "\\n"; break;
            case 13: _out += "\\r"; break;
            case 9: _out += "\\t"; break;
            case 8: _out += "\\b"; break;
            case 12: _out += "\\f"; break;
            default: _out += "\\u00" + (_c < 16 ? "0" : "1") + string_char_at("0123456789abcdef", (_c mod 16) + 1);
        }
    }
    return _out + string_copy(_t, _from, _n - _from + 1) + "\"";
}
