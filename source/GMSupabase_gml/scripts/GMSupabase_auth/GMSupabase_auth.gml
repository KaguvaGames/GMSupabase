// GMSupabase: players (Supabase Auth). Sign-up and sign-in with e-mail and password, anonymous players, e-mail codes, OAuth
// (Google, GitHub, Discord...) with PKCE, sessions that are renewed and saved, and events when the player changes.

/// A signed-in player's tokens. The access token proves who the player is to the database, Storage and Realtime; the refresh
/// token gets a new one. Keep both secret
function SupabaseSession() constructor
{
    access_token = "";
    refresh_token = "";
    token_type = "bearer";
    expires_in = 0;            // seconds the access token was given for
    expires_at = 0;            // when it runs out: seconds since 1970, UTC
    user = undefined;          // the player: id, email, is_anonymous, user_metadata, app_metadata...
    provider_token = "";       // OAuth: the provider's own token, when it sent one
    __local_end = 0;           // when it runs out on this run's timer
}

// ---- signing in and out. Each calls _callback(result) once: result.session and result.user when it worked

/// A new player with e-mail and password. When the project wants e-mails confirmed, result.session is undefined until the
/// player clicked the link; result.user is filled in either way
/// @param {String} _email
/// @param {String} _password
/// @param {Function} _callback
/// @param {Struct} _data  user_metadata to keep with the player, such as { name: "Ana" }, or undefined
/// @param {String} _redirect_to  where the confirmation link leads, "" for the project's Site URL
/// @returns {Bool}
function supabase_auth_sign_up(_email, _password, _callback, _data = undefined, _redirect_to = "")
{
    if (!__supabase_email_ok(_email)) return __supabase_fail("not an e-mail address");
    if (!is_string(_password) || string_length(_password) < 1 || string_length(_password) > 1000) return __supabase_fail("the password is missing or too long");
    if (_data != undefined && !is_struct(_data)) return __supabase_fail("data must be a struct");
    var _body = { email: _email, password: _password };
    if (_data != undefined) _body.data = _data;
    return __supabase_auth_ask("POST", "/auth/v1/signup" + __supabase_redirect_query(_redirect_to), _body, _callback, "SIGNED_IN", false);
}

/// Signs in with e-mail and password
/// @param {String} _email
/// @param {String} _password
/// @param {Function} _callback
/// @returns {Bool}
function supabase_auth_sign_in_with_password(_email, _password, _callback)
{
    if (!__supabase_email_ok(_email)) return __supabase_fail("not an e-mail address");
    if (!is_string(_password) || string_length(_password) < 1 || string_length(_password) > 1000) return __supabase_fail("the password is missing or too long");
    return __supabase_auth_ask("POST", "/auth/v1/token?grant_type=password", { email: _email, password: _password }, _callback, "SIGNED_IN", false);
}

/// A player without e-mail or password, at once. Turn on "Allow anonymous sign-ins" in the project first. Later, give the player an
/// e-mail with supabase_auth_update_user({ email: ... }) to keep the account. A lost session can't be found again
/// @param {Function} _callback
/// @param {Struct} _data  user_metadata, or undefined
/// @returns {Bool}
function supabase_auth_sign_in_anonymously(_callback, _data = undefined)
{
    if (_data != undefined && !is_struct(_data)) return __supabase_fail("data must be a struct");
    var _body = {};
    if (_data != undefined) _body.data = _data;
    return __supabase_auth_ask("POST", "/auth/v1/signup", _body, _callback, "SIGNED_IN", false);
}

/// Sends a sign-in e-mail with a code (and a link). Then call supabase_auth_verify_otp with the code the player types
/// @param {String} _email
/// @param {Function} _callback
/// @param {Bool} _create_user  false: only players that exist already
/// @param {String} _redirect_to
/// @returns {Bool}
function supabase_auth_sign_in_with_otp(_email, _callback, _create_user = true, _redirect_to = "")
{
    if (!__supabase_email_ok(_email)) return __supabase_fail("not an e-mail address");
    return __supabase_auth_ask("POST", "/auth/v1/otp" + __supabase_redirect_query(_redirect_to), { email: _email, create_user: _create_user == true }, _callback, "", false);
}

/// Signs in with the code from the e-mail
/// @param {String} _email
/// @param {String} _code   the digits from the e-mail
/// @param {Function} _callback
/// @param {String} _type   "email" (sign-in code), "signup", "recovery", "email_change" or "invite"
/// @returns {Bool}
function supabase_auth_verify_otp(_email, _code, _callback, _type = "email")
{
    if (!__supabase_email_ok(_email)) return __supabase_fail("not an e-mail address");
    if (!__supabase_plain(_code, 4, 64)) return __supabase_fail("not a code");
    if (!array_contains(["email", "signup", "recovery", "email_change", "invite", "magiclink"], _type)) return __supabase_fail("unknown type");
    return __supabase_auth_ask("POST", "/auth/v1/verify", { email: _email, token: _code, type: _type }, _callback, "SIGNED_IN", false);
}

/// Sends the e-mail to choose a new password
/// @param {String} _email
/// @param {Function} _callback
/// @param {String} _redirect_to
/// @returns {Bool}
function supabase_auth_reset_password(_email, _callback, _redirect_to = "")
{
    if (!__supabase_email_ok(_email)) return __supabase_fail("not an e-mail address");
    return __supabase_auth_ask("POST", "/auth/v1/recover" + __supabase_redirect_query(_redirect_to), { email: _email }, _callback, "", false);
}

/// Signs the player out. The session is forgotten on this device at once, even when the server can't be reached
/// @param {Function} _callback  or undefined
/// @param {String} _scope  "local" (this device), "global" (all devices of the player) or "others" (all but this one)
/// @returns {Bool}
function supabase_auth_sign_out(_callback = undefined, _scope = "local")
{
    var _s = global.__supabase;
    if (_s == undefined) return __supabase_fail("call supabase_init first");
    if (!array_contains(["local", "global", "others"], _scope)) return __supabase_fail("scope must be local, global or others");
    if (_s.session == undefined)
    {
        if (_callback != undefined) { var _res = new SupabaseResult(); _res.ok = true; _callback(_res); }
        return true;
    }
    var _token = _s.session.access_token;
    if (_scope != "others") __supabase_set_session(undefined, "SIGNED_OUT");
    // the token goes along by hand: the session is gone already
    return __supabase_request({ method: "POST", path: "/auth/v1/logout?scope=" + _scope, body: "", auth: false, headers: { Authorization: "Bearer " + _token }, callback: _callback, kind: "logout" });
}

/// Gets a new access token now (it happens by itself when auto_refresh is on)
/// @param {Function} _callback  or undefined
/// @returns {Bool}
function supabase_auth_refresh_session(_callback = undefined)
{
    var _s = global.__supabase;
    if (_s == undefined) return __supabase_fail("call supabase_init first");
    if (_s.session == undefined) return __supabase_fail("nobody is signed in");
    if (_callback != undefined && !is_callable(_callback)) return __supabase_fail("the callback must be a function");
    __supabase_refresh_start(_callback);
    return true;
}

/// Asks the server who the player is now: result.user. The saved user is updated too
/// @param {Function} _callback
/// @returns {Bool}
function supabase_auth_get_user(_callback)
{
    var _s = global.__supabase;
    if (_s == undefined) return __supabase_fail("call supabase_init first");
    if (_s.session == undefined) return __supabase_fail("nobody is signed in");
    return __supabase_request({ method: "GET", path: "/auth/v1/user", callback: _callback, done: __supabase_user_done });
}

/// Changes the player: { email, password, data (user_metadata), phone }. A new e-mail may need to be confirmed first
/// @param {Struct} _changes
/// @param {Function} _callback
/// @returns {Bool}
function supabase_auth_update_user(_changes, _callback)
{
    var _s = global.__supabase;
    if (_s == undefined) return __supabase_fail("call supabase_init first");
    if (_s.session == undefined) return __supabase_fail("nobody is signed in");
    if (!is_struct(_changes)) return __supabase_fail("the changes must be a struct");
    var _names = variable_struct_get_names(_changes);
    for (var _i = 0; _i < array_length(_names); _i++) if (!array_contains(["email", "password", "data", "phone", "nonce"], _names[_i])) return __supabase_fail("unknown field: " + _names[_i]);
    if (variable_struct_exists(_changes, "email") && !__supabase_email_ok(_changes.email)) return __supabase_fail("not an e-mail address");
    return __supabase_request({ method: "PUT", path: "/auth/v1/user", body: supabase_json_stringify(_changes), callback: _callback, done: __supabase_user_done });
}

/// Uses tokens from elsewhere (your own storage, a deep link). The refresh token is checked with the server: result.session
/// @param {String} _access_token  may be "" (a new one is fetched)
/// @param {String} _refresh_token
/// @param {Function} _callback
/// @returns {Bool}
function supabase_auth_set_session(_access_token, _refresh_token, _callback)
{
    var _s = global.__supabase;
    if (_s == undefined) return __supabase_fail("call supabase_init first");
    if (!__supabase_plain(_refresh_token, 4, 1024, ".")) return __supabase_fail("not a refresh token");
    return __supabase_request({ method: "POST", path: "/auth/v1/token?grant_type=refresh_token", body: supabase_json_stringify({ refresh_token: _refresh_token }), auth: false, kind: "refresh", callback: _callback, event: "SIGNED_IN", done: __supabase_session_done });
}

// ---- the session here

/// The signed-in player's session, or undefined. Don't change it
/// @returns {Struct.SupabaseSession}
function supabase_auth_get_session() { return global.__supabase == undefined ? undefined : global.__supabase.session; }

/// @returns {Bool}
function supabase_auth_is_signed_in() { return global.__supabase != undefined && global.__supabase.session != undefined; }

/// The player's id (a UUID), "" when nobody is signed in
/// @returns {String}
function supabase_auth_get_user_id()
{
    var _s = supabase_auth_get_session();
    if (_s == undefined || !is_struct(_s.user)) return "";
    return _s.user[$ "id"] ?? "";
}

/// True for a player from supabase_auth_sign_in_anonymously that has no e-mail yet
/// @returns {Bool}
function supabase_auth_is_anonymous()
{
    var _s = supabase_auth_get_session();
    return _s != undefined && is_struct(_s.user) && (_s.user[$ "is_anonymous"] ?? false) == true;
}

/// Calls _callback(event, session) when the player changes: "INITIAL_SESSION" (at once, with what there is now), "SIGNED_IN",
/// "SIGNED_OUT", "TOKEN_REFRESHED", "USER_UPDATED"
/// @param {Function} _callback
/// @returns {Real} an id for supabase_auth_off_change, -1 when it didn't work
function supabase_auth_on_change(_callback)
{
    var _s = global.__supabase;
    if (_s == undefined) { __supabase_fail("call supabase_init first"); return -1; }
    if (!is_callable(_callback)) { __supabase_fail("the callback must be a function"); return -1; }
    static _next = 0;
    _next++;
    array_push(_s.listeners, { id: _next, callback: _callback });
    _callback("INITIAL_SESSION", _s.session);
    return _next;
}

/// @param {Real} _id  from supabase_auth_on_change
/// @returns {Bool}
function supabase_auth_off_change(_id)
{
    var _s = global.__supabase;
    if (_s == undefined) return false;
    for (var _i = 0; _i < array_length(_s.listeners); _i++) if (_s.listeners[_i].id == _id) { array_delete(_s.listeners, _i, 1); return true; }
    return false;
}

// ---- OAuth (Google, GitHub, Discord, Apple...) with PKCE

/// The address that starts an OAuth sign-in in a browser. Call supabase_auth_exchange_code with the "code" the browser comes back
/// with. Most games use supabase_auth_sign_in_with_oauth instead
/// @param {String} _provider  "google", "github", "discord", "apple", "twitch"... (turned on in the project)
/// @param {String} _redirect_to  where the browser goes back to (must be in the project's Redirect URLs)
/// @param {String} _scopes  more scopes of the provider, separated by spaces, or ""
/// @returns {String} "" when something is wrong
function supabase_auth_oauth_url(_provider, _redirect_to, _scopes = "")
{
    var _s = global.__supabase;
    if (_s == undefined) { __supabase_fail("call supabase_init first"); return ""; }
    if (!__supabase_plain(_provider, 2, 40)) { __supabase_fail("not a provider name"); return ""; }
    if (!is_string(_redirect_to) || _redirect_to == "" || string_length(_redirect_to) > 2048 || string_pos("://", _redirect_to) == 0) { __supabase_fail("redirect_to must be an address such as http://localhost:54400/callback or mygame://auth"); return ""; }
    if (!is_string(_scopes) || string_length(_scopes) > 1024) { __supabase_fail("scopes must be text"); return ""; }
    var _verifier = supabase_pkce_verifier();
    __supabase_pkce_keep(_verifier);
    var _url = _s.url + "/auth/v1/authorize?provider=" + __supabase_url_encode(_provider) + "&redirect_to=" + __supabase_url_encode(_redirect_to)
        + "&code_challenge=" + supabase_pkce_challenge(_verifier) + "&code_challenge_method=s256";
    if (_scopes != "") _url += "&scopes=" + __supabase_url_encode(_scopes);
    return _url;
}

/// Finishes an OAuth sign-in with the "code" from the redirect: result.session
/// @param {String} _code
/// @param {Function} _callback
/// @returns {Bool}
function supabase_auth_exchange_code(_code, _callback)
{
    var _s = global.__supabase;
    if (_s == undefined) return __supabase_fail("call supabase_init first");
    if (!__supabase_plain(_code, 4, 512, ".")) return __supabase_fail("not an auth code");
    var _verifier = __supabase_pkce_take();
    if (_verifier == "") return __supabase_fail("no OAuth sign-in was started here (call supabase_auth_oauth_url first)");
    return __supabase_auth_ask("POST", "/auth/v1/token?grant_type=pkce", { auth_code: _code, code_verifier: _verifier }, _callback, "SIGNED_IN", false);
}

/// OAuth sign-in in one call.
/// Windows, macOS, Linux: opens the browser and catches its way back on http://localhost:<port>/callback (add that address to the
/// project's Redirect URLs), then signs in: _callback(result) once.
/// HTML5: the page goes to the provider and comes back with ?code=...; call supabase_auth_handle_redirect when the game starts.
/// Android, iOS: needs a deep link of your own (redirect_to "mygame://auth"); pass the code to supabase_auth_exchange_code.
/// @param {String} _provider
/// @param {Function} _callback
/// @param {Struct} _options  { redirect_to, scopes, port (desktop, default 54400), wait_seconds (desktop, default 300) }, or undefined
/// @returns {Bool}
function supabase_auth_sign_in_with_oauth(_provider, _callback, _options = undefined)
{
    var _s = global.__supabase;
    if (_s == undefined) return __supabase_fail("call supabase_init first");
    if (!is_callable(_callback)) return __supabase_fail("the callback must be a function");
    if (_options == undefined) _options = {};
    var _desktop = (os_browser == browser_not_a_browser) && (os_type == os_windows || os_type == os_macosx || os_type == os_linux);
    var _port = _options[$ "port"] ?? 54400;
    if (_desktop && (!is_real(_port) || _port < 1024 || _port > 65535)) return __supabase_fail("port must be 1024 to 65535");
    var _redirect = _options[$ "redirect_to"] ?? (_desktop ? "http://localhost:" + string(_port) + "/callback" : "");
    if (_redirect == "") return __supabase_fail("on this platform redirect_to is needed (your page, or a deep link of your game)");
    var _url = supabase_auth_oauth_url(_provider, _redirect, _options[$ "scopes"] ?? "");
    if (_url == "") return false;
    if (os_browser != browser_not_a_browser)
    {
        url_open_ext(_url, "_self");   // the page leaves; supabase_auth_handle_redirect finishes when it comes back
        return true;
    }
    if (_desktop && string_pos("http://localhost:" + string(_port) + "/", _redirect) == 1)
    {
        if (!__supabase_oauth_listen(_s, _port, _callback, _options[$ "wait_seconds"] ?? 300))
        {
            __supabase_pkce_take();   // nothing will come back for this sign-in: forget its verifier
            return false;
        }
    }
    url_open(_url);
    return true;
}

/// HTML5: call it when the game starts. When the page came back from an OAuth sign-in (?code=...), it signs in and calls
/// _callback(result); otherwise it returns false and does nothing. An error from the provider (?error=...) comes to the callback
/// @param {Function} _callback
/// @returns {Bool} true when a sign-in is being finished
function supabase_auth_handle_redirect(_callback)
{
    if (global.__supabase == undefined) return __supabase_fail("call supabase_init first");
    var _code = "", _error = "";
    for (var _i = 0; _i < parameter_count(); _i++)
    {
        var _p = parameter_string(_i);
        if (string_pos("code=", _p) == 1) _code = string_delete(_p, 1, 5);
        else if (string_pos("error_description=", _p) == 1) _error = string_replace_all(string_delete(_p, 1, 18), "+", " ");
        else if (string_pos("error=", _p) == 1 && _error == "") _error = string_delete(_p, 1, 6);
    }
    if (_error != "" && __supabase_pkce_peek() != "")
    {
        __supabase_pkce_take();
        var _res = new SupabaseResult();
        _res.error = SupabaseError.Http;
        _res.message = _error;
        if (is_callable(_callback)) _callback(_res);
        return true;
    }
    if (_code == "" || __supabase_pkce_peek() == "") return false;
    return supabase_auth_exchange_code(_code, _callback);
}

// ---- inside

function __supabase_email_ok(_e)
{
    if (!is_string(_e) || string_length(_e) < 3 || string_length(_e) > 320) return false;
    var _at = string_pos("@", _e);
    if (_at < 2 || _at == string_length(_e) || string_count("@", _e) != 1) return false;
    for (var _i = 1; _i <= string_length(_e); _i++) { var _c = string_ord_at(_e, _i); if (_c <= 32 || _c == 34 || _c == 60 || _c == 62 || _c == 127) return false; }
    return true;
}

function __supabase_redirect_query(_r)
{
    if (!is_string(_r) || _r == "") return "";
    return "?redirect_to=" + __supabase_url_encode(_r);
}

function __supabase_auth_ask(_method, _path, _body, _callback, _event, _auth)
{
    return __supabase_request({ method: _method, path: _path, body: supabase_json_stringify(_body), callback: _callback, auth: _auth, event: _event, done: __supabase_session_done });
}

/// After an auth answer: keep the session it brought
function __supabase_session_done(_res, _r)
{
    if (!_res.ok || !is_struct(_res.data)) return;
    var _d = _res.data;
    if (is_string(_d[$ "access_token"]) && is_string(_d[$ "refresh_token"]))
    {
        var _ses = __supabase_session_from(_d);
        if (_ses == undefined) { _res.ok = false; _res.error = SupabaseError.BadAnswer; _res.message = "the session in the answer is damaged"; return; }
        _res.session = _ses;
        _res.user = _ses.user;
        var _event = _r[$ "event"] ?? "SIGNED_IN";
        if (_event != "") __supabase_set_session(_ses, _event);
    }
    else if (is_struct(_d[$ "user"])) _res.user = _d.user;
    else if (is_string(_d[$ "id"]) && is_string(_d[$ "aud"])) _res.user = _d;   // sign-up with e-mail confirmation: the user alone
}

function __supabase_user_done(_res, _r)
{
    var _s = global.__supabase;
    if (!_res.ok || !is_struct(_res.data) || !is_string(_res.data[$ "id"])) return;
    _res.user = _res.data;
    if (_s.session == undefined) return;
    _s.session.user = _res.data;
    __supabase_session_save(_s);
    __supabase_emit(_s, "USER_UPDATED");
}

function __supabase_session_from(_d)
{
    var _ses = new SupabaseSession();
    _ses.access_token = _d.access_token;
    _ses.refresh_token = _d.refresh_token;
    if (!__supabase_plain(_ses.access_token, 10, 16384, ".") || !__supabase_plain(_ses.refresh_token, 4, 1024, ".")) return undefined;
    _ses.token_type = _d[$ "token_type"] ?? "bearer";
    var _in = _d[$ "expires_in"];
    _ses.expires_in = is_real(_in) ? _in : 3600;
    var _at = _d[$ "expires_at"];
    if (!is_real(_at))
    {
        var _p = __supabase_jwt_payload(_ses.access_token);
        _at = (is_struct(_p) && is_real(_p[$ "exp"])) ? _p.exp : __supabase_unix_now() + _ses.expires_in;
    }
    _ses.expires_at = _at;
    _ses.user = is_struct(_d[$ "user"]) ? _d.user : undefined;
    _ses.provider_token = _d[$ "provider_token"] ?? "";
    if (!is_string(_ses.provider_token)) _ses.provider_token = "";
    // time left by this run's timer; the device's clock may be wrong, the answer's expires_in is not
    _ses.__local_end = __supabase_now() + (is_real(_in) ? _in : max(0, _at - __supabase_unix_now()));
    return _ses;
}

function __supabase_session_expiring(_ses, _within) { return _ses.__local_end - __supabase_now() < _within; }

function __supabase_set_session(_ses, _event)
{
    var _s = global.__supabase;
    _s.session = _ses;
    _s.refresh_fails = 0;
    _s.refresh_at = 0;
    __supabase_session_save(_s);
    __supabase_rt_token_changed(_s);
    __supabase_emit(_s, _event);
}

function __supabase_emit(_s, _event)
{
    var _list = __supabase_copy(_s.listeners);
    for (var _i = 0; _i < array_length(_list); _i++)
    {
        _list[_i].callback(_event, _s.session);
        if (global.__supabase != _s) return;
    }
}

function __supabase_session_save(_s)
{
    if (!_s.options.save_session) return;
    var _f = _s.options.save_file;
    if (_s.session == undefined)
    {
        if (file_exists(_f)) file_delete(_f);
        return;
    }
    var _ses = _s.session;
    __supabase_file_write(_f, supabase_json_stringify({ v: 1, url: _s.url, access_token: _ses.access_token, refresh_token: _ses.refresh_token, token_type: _ses.token_type, expires_in: _ses.expires_in, expires_at: _ses.expires_at, user: _ses.user }));
}

function __supabase_session_load()
{
    var _s = global.__supabase;
    var _t = __supabase_file_read(_s.options.save_file);
    if (_t == "") return;
    var _d = undefined;
    try { _d = json_parse(_t); } catch (_e) { _d = undefined; }
    if (!is_struct(_d) || _d[$ "v"] != 1 || _d[$ "url"] != _s.url || !is_string(_d[$ "access_token"]) || !is_string(_d[$ "refresh_token"]))
    {
        __supabase_log("the saved session is damaged or of another project: not used");
        return;
    }
    var _left = (_d[$ "expires_at"] ?? 0) - __supabase_unix_now();
    _d.expires_in = max(0, _left);
    var _ses = __supabase_session_from(_d);
    if (_ses == undefined) return;
    _ses.expires_in = _d[$ "expires_in"];
    _s.session = _ses;   // no event: listeners get INITIAL_SESSION when they join. An old token is renewed by the next tick
}

/// Renews the access token. _callback(result) or undefined; requests in refresh_waiters go out after it
function __supabase_refresh_start(_callback)
{
    var _s = global.__supabase;
    if (_callback != undefined) array_push(_s.refresh_waiters, { callback_only: _callback });
    if (_s.refreshing) return;
    if (_s.session == undefined) { __supabase_refresh_end(_s, false, SupabaseError.NoSession, "nobody is signed in", undefined); return; }
    _s.refreshing = true;
    __supabase_request({ method: "POST", path: "/auth/v1/token?grant_type=refresh_token", body: supabase_json_stringify({ refresh_token: _s.session.refresh_token }), auth: false, kind: "refresh", event: "TOKEN_REFRESHED", done: __supabase_refresh_done });
}

function __supabase_refresh_done(_res, _r)
{
    var _s = global.__supabase;
    _s.refreshing = false;
    if (_res.ok)
    {
        __supabase_session_done(_res, _r);
        __supabase_refresh_end(_s, _res.ok, _res.error, _res.message, _res);
        return;
    }
    // the refresh token is gone (signed out elsewhere, used twice, too old): sign out here. No connection: keep it and try later
    if (_res.error == SupabaseError.Http && _res.status >= 400 && _res.status < 500)
    {
        __supabase_log("the session can't be renewed (" + _res.message + "): signed out");
        __supabase_set_session(undefined, "SIGNED_OUT");
        __supabase_refresh_end(_s, false, SupabaseError.NoSession, "the session ended: " + _res.message, _res);
    }
    else
    {
        _s.refresh_fails++;
        _s.refresh_at = __supabase_now() + min(30, 2 * _s.refresh_fails);
        __supabase_refresh_end(_s, false, _res.error, _res.message, _res);
    }
}

function __supabase_refresh_end(_s, _ok, _error, _message, _res)
{
    var _list = _s.refresh_waiters;
    _s.refresh_waiters = [];
    for (var _i = 0; _i < array_length(_list); _i++)
    {
        var _w = _list[_i];
        if (global.__supabase != _s) return;
        if (variable_struct_exists(_w, "callback_only"))
        {
            var _r2 = _res;
            if (_r2 == undefined) { _r2 = new SupabaseResult(); _r2.error = _error; _r2.message = _message; }
            _w.callback_only(_r2);
        }
        else if (_ok || (_s.session != undefined && _error != SupabaseError.NoSession && _w.retried == false)) __supabase_send(_w);
        else if (_s.session == undefined && _error == SupabaseError.NoSession && !_w.retried)
        {
            // the request may still work without a player (public tables): send it as anon
            _w.auth = false;
            __supabase_send(_w);
        }
        else
        {
            _w.call = -1;
            __supabase_answer_now(_w, _error, _message);
        }
    }
}

function __supabase_auth_tick(_s, _now)
{
    if (_s.session == undefined || !_s.options.auto_refresh || _s.refreshing) return;
    if (_now < _s.refresh_at) return;
    // renew a minute before the end (or at a quarter of the time left for short tokens)
    var _left = _s.session.__local_end - _now;
    if (_left < min(60, _s.session.expires_in / 4 + 1)) __supabase_refresh_start(undefined);
}

// ---- PKCE verifier: kept in memory and in a file, so the web page finds it again after the provider's page

function __supabase_pkce_file() { return "supabase_pkce.txt"; }
function __supabase_pkce_keep(_v)
{
    global.__supabase.oauth_verifier = _v;
    __supabase_file_write(__supabase_pkce_file(), _v);
}
function __supabase_pkce_peek()
{
    var _v = global.__supabase[$ "oauth_verifier"] ?? "";
    if (_v == "") _v = __supabase_file_read(__supabase_pkce_file());
    return __supabase_plain(_v, 43, 128) ? _v : "";
}
function __supabase_pkce_take()
{
    var _v = __supabase_pkce_peek();
    global.__supabase.oauth_verifier = "";
    if (file_exists(__supabase_pkce_file())) file_delete(__supabase_pkce_file());
    return _v;
}

// ---- desktop: a small web server on localhost catches the browser's way back

function __supabase_oauth_listen(_s, _port, _callback, _wait)
{
    if (_s.oauth != undefined) __supabase_oauth_stop(_s);
    if (!is_real(_port) || _port < 1024 || _port > 65535) return __supabase_fail("port must be 1024 to 65535");
    // macOS won't listen on a port again just after it was closed (address in use): a closed catcher keeps its port for 2 minutes, for the next one
    var _idle = _s[$ "oauth_idle"], _server = -1;
    if (_idle != undefined && _idle.port == _port) _server = _idle.server;
    else
    {
        __supabase_oauth_drop_idle(_s);
        _server = network_create_server_raw(network_socket_tcp, _port, 4);
    }
    _s.oauth_idle = undefined;
    if (_server < 0) return __supabase_fail("can't listen on port " + string(_port) + " (in use?)");
    _s.oauth = { server: _server, port: _port, callback: _callback, until: __supabase_now() + max(10, _wait), clients: [], done: false };
    return true;
}

/// _for_good: also close the port (shutdown); otherwise it stays open, unanswered, for the next catcher
function __supabase_oauth_stop(_s, _for_good = false)
{
    var _o = _s.oauth;
    if (_o == undefined) return;
    for (var _i = 0; _i < array_length(_o.clients); _i++) network_destroy(_o.clients[_i].socket);
    _s.oauth = undefined;
    __supabase_oauth_drop_idle(_s);
    if (_for_good) network_destroy(_o.server);
    else _s.oauth_idle = { server: _o.server, port: _o.port, until: __supabase_now() + 120 };
}

function __supabase_oauth_drop_idle(_s)
{
    var _idle = _s[$ "oauth_idle"];
    if (_idle != undefined) network_destroy(_idle.server);
    _s.oauth_idle = undefined;
}

/// A browser that comes to a closed catcher's port is sent away
function __supabase_oauth_idle_net(_s)
{
    var _idle = _s[$ "oauth_idle"];
    if (_idle == undefined || async_load[? "id"] != _idle.server) return false;
    if (async_load[? "type"] == network_type_connect) network_destroy(async_load[? "socket"]);
    return true;
}

function __supabase_oauth_tick(_s, _now)
{
    var _o = _s.oauth;
    if (_o.done || _now < _o.until) return;
    var _cb = _o.callback;
    __supabase_oauth_stop(_s);
    __supabase_pkce_take();
    var _res = new SupabaseResult();
    _res.error = SupabaseError.Timeout;
    _res.message = "the browser didn't come back in time";
    _cb(_res);
}

/// Networking events of the OAuth server (from __supabase_net_async)
function __supabase_oauth_net(_s)
{
    var _o = _s.oauth;
    var _type = async_load[? "type"], _sock = async_load[? "socket"] ?? -1, _id = async_load[? "id"];
    if (_type == network_type_connect && _id == _o.server) { array_push(_o.clients, { socket: _sock, text: "" }); return true; }
    if (_type == network_type_disconnect && _id == _o.server)
    {
        for (var _i = 0; _i < array_length(_o.clients); _i++) if (_o.clients[_i].socket == _sock) { array_delete(_o.clients, _i, 1); break; }
        return true;
    }
    if (_type != network_type_data) return false;
    var _c = undefined;
    for (var _i = 0; _i < array_length(_o.clients); _i++) if (_o.clients[_i].socket == _id) { _c = _o.clients[_i]; break; }
    if (_c == undefined) return false;
    var _b = async_load[? "buffer"], _n = async_load[? "size"];
    buffer_seek(_b, buffer_seek_start, 0);
    var _part = "";
    repeat (_n) _part += chr(buffer_read(_b, buffer_u8));
    _c.text += _part;
    if (string_length(_c.text) > 16384) { network_destroy(_c.socket); return true; }
    var _eol = string_pos("\r\n", _c.text);
    if (_eol == 0) return true;
    var _line = string_copy(_c.text, 1, _eol - 1);   // GET /callback?code=...&state=... HTTP/1.1
    var _path = string_split(_line, " ");
    var _target = array_length(_path) >= 2 ? _path[1] : "";
    var _code = "", _err = "";
    if (string_pos("/callback?", _target) == 1)
    {
        var _q = string_split(string_delete(_target, 1, 10), "&");
        for (var _i = 0; _i < array_length(_q); _i++)
        {
            if (string_pos("code=", _q[_i]) == 1) _code = string_delete(_q[_i], 1, 5);
            else if (string_pos("error_description=", _q[_i]) == 1) _err = string_replace_all(string_delete(_q[_i], 1, 18), "+", " ");
            else if (string_pos("error=", _q[_i]) == 1 && _err == "") _err = string_delete(_q[_i], 1, 6);
        }
    }
    var _ok = _code != "" && _err == "";
    var _html = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>Sign-in</title></head><body style=\"font-family:sans-serif;text-align:center;margin-top:20%\"><h2>"
        + (_ok ? "Signed in. You can close this page and go back to the game." : (_code == "" && _err == "" ? "Waiting for the sign-in..." : "The sign-in didn't work. Go back to the game and try again."))
        + "</h2></body></html>";
    var _reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: " + string(string_byte_length(_html)) + "\r\n\r\n" + _html;
    var _out = buffer_create(string_byte_length(_reply) + 1, buffer_fixed, 1);
    buffer_write(_out, buffer_text, _reply);
    network_send_raw(_c.socket, _out, string_byte_length(_reply));
    buffer_delete(_out);
    if (_code == "" && _err == "") return true;   // something else (a favicon): keep waiting
    var _cb = _o.callback;
    _o.done = true;
    __supabase_oauth_stop(_s);
    if (!_ok)
    {
        __supabase_pkce_take();
        var _res = new SupabaseResult();
        _res.error = SupabaseError.Http;
        _res.message = _err != "" ? _err : "no code came back";
        _cb(_res);
        return true;
    }
    if (!supabase_auth_exchange_code(_code, _cb))
    {
        var _res2 = new SupabaseResult();
        _res2.error = SupabaseError.BadArgument;
        _res2.message = supabase_get_last_error();
        _cb(_res2);
    }
    return true;
}
