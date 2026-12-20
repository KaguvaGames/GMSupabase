// The self-test: offline checks, then every part against a LOCAL Supabase (the official CLI, test_server/README.md) at
// http://127.0.0.1:54321. Its publishable key comes from the included file gmsupabase_test_key.txt (written by the test scripts,
// never in the repo) or the environment variable GMSUPABASE_KEY. The log ends with RESULT=PASS or RESULT=FAIL.
#macro TEST_URL "http://127.0.0.1:54321"
#macro TEST_DEAD "http://127.0.0.1:9"

function test_create()
{
    global.T = {
        passed: 0, failed: 0, lines: "", ended: false, step_i: -1, step_name: "", until: 0, after: [], calls: [],
        key: test_key(), run: string(floor(frac(date_current_datetime()) * 86400)) + string(irandom(999)),
        events: [], uid: "", uid2: "", email: "", password: "Pw-" + string(irandom(1000000000)) + "-x", row_id: -1, old_refresh: "", data: {}
    };
    global.T.steps = [
        ["sha-256", t_sha], ["base64url and pkce", t_b64], ["text helpers", t_text], ["before init", t_before], ["bad init", t_bad_init], ["query checks", t_query_checks],
        ["init", t_init], ["anonymous", t_anon], ["rpc", t_rpc], ["insert and select", t_insert], ["filters", t_filters], ["count and range", t_count],
        ["single", t_single], ["update and delete", t_update], ["upsert", t_upsert], ["row level security", t_rls], ["database errors", t_db_errors],
        ["refresh", t_refresh], ["expired token", t_expired], ["saved session", t_saved], ["email sign-up", t_signup], ["password", t_password],
        ["update user", t_update_user], ["storage upload", t_upload], ["storage download", t_download], ["storage files", t_files], ["storage public", t_public],
        ["storage refused", t_storage_refused], ["broadcast", t_broadcast], ["presence", t_presence], ["database changes", t_changes], ["change filter", t_change_filter],
        ["http broadcast", t_http_broadcast], ["private channel", t_private], ["reconnect", t_reconnect], ["token on channel", t_rt_token], ["unsubscribe", t_unsubscribe],
        ["oauth", t_oauth], ["functions", t_functions], ["sign out", t_signout], ["revoked token", t_revoked], ["no server", t_dead], ["shutdown", t_shutdown]
    ];
    // a mistake in a test must end the run with a log, not wait at an error box
    exception_unhandled_handler(function(_e)
    {
        t_log("CRASH in " + global.T.step_name + ": " + string(_e[$ "longMessage"] ?? _e));
        global.T.failed++;
        t_end();
        return 0;
    });
    if (global.T.key == "") t_log("no key: put the local Supabase's publishable key in gmsupabase_test_key.txt or GMSUPABASE_KEY");
    t_next();
}

function test_key()
{
    var _k = string_replace_all(string_trim(environment_get_variable("GMSUPABASE_KEY")), "\"", "");
    if (_k != "") return _k;
    if (file_exists("gmsupabase_test_key.txt"))
    {
        var _f = file_text_open_read("gmsupabase_test_key.txt");
        _k = string_replace_all(string_trim(file_text_read_string(_f)), "\"", "");
        file_text_close(_f);
    }
    return _k;
}

function test_step()
{
    var _T = global.T, _now = current_time, _list = _T.after;
    _T.after = [];
    for (var _i = 0; _i < array_length(_list); _i++)
    {
        if (_now >= _list[_i][0]) _list[_i][1]();
        else array_push(_T.after, _list[_i]);
    }
    if (!_T.ended && _now > _T.until)
    {
        t_ok(false, "took too long");
        t_next();
    }
    if (_T.ended && _now > _T.until && os_browser == browser_not_a_browser) game_end(_T.failed > 0 ? 1 : 0);
}

function test_http()
{
    var _T = global.T;
    if (async_load[? "status"] == 1) return;
    for (var _i = 0; _i < array_length(_T.calls); _i++)
    {
        if (_T.calls[_i][0] != async_load[? "id"]) continue;
        var _f = _T.calls[_i][1];
        array_delete(_T.calls, _i, 1);
        _f(async_load[? "http_status"], async_load[? "result"]);
        return;
    }
}

function test_draw()
{
    var _T = global.T;
    ui_begin(#10202E);
    ui_text(20, 20, "GMSupabase self-test: " + _T.step_name, 24, c_white);
    ui_text(20, 60, string(_T.passed) + " right, " + string(_T.failed) + " wrong" + (_T.ended ? ". Finished" : ""), 24, _T.failed > 0 ? #FF8A80 : #A5E6C8);
    var _lines = string_split(_T.lines, "\n"), _y = 110;
    for (var _i = max(0, array_length(_lines) - 18); _i < array_length(_lines); _i++) { ui_text(20, _y, _lines[_i], 16, #C8D3DF, display_get_gui_width() - 40, fa_left, 1); _y += 22; }
}

// ---- the framework

/// A field of a struct, or undefined when it is no struct
function t_f(_s, _k) { return is_struct(_s) ? _s[$ _k] : undefined; }

/// For channel callbacks: events can come after their step ended (data is new then)
function t_push(_name, _v) { var _d = global.T.data; if (is_array(_d[$ _name])) array_push(_d[$ _name], _v); }
function t_inc(_name) { var _d = global.T.data; if (is_real(_d[$ _name])) _d[$ _name] += 1; }

function t_log(_text)
{
    show_debug_message("[GMSupabase autotest] " + _text);
    global.T.lines += _text + "\n";
}
function t_ok(_ok, _text)
{
    var _T = global.T;
    if (_ok) _T.passed++;
    else { _T.failed++; t_log("FAIL " + _T.step_name + ": " + _text); }
    return _ok;
}
function t_is(_a, _b, _text) { return t_ok(typeof(_a) == typeof(_b) ? _a == _b : (is_numeric(_a) && is_numeric(_b) && _a == _b), _text + ": " + string(_a) + " instead of " + string(_b)); }
/// A result that must have worked
function t_res(_r, _text)
{
    if (!is_struct(_r)) return t_ok(false, _text + ": no result");
    return t_ok(_r.ok, _text + ": " + string(_r.status) + " " + _r.code + " " + _r.message);
}
function t_after(_ms, _f) { array_push(global.T.after, [current_time + _ms, _f]); }
function t_http(_url, _f)
{
    var _m = ds_map_create(), _id = http_request(_url, "GET", _m, "");
    ds_map_destroy(_m);
    array_push(global.T.calls, [_id, _f]);
}
/// Waits until _cond() is true (checks every 100 ms), then calls _then(true), or _then(false) after _ms
function t_wait(_cond, _ms, _then) { __t_wait_loop(_cond, current_time + _ms, _then); }
function __t_wait_loop(_cond, _end, _then)
{
    if (_cond()) { _then(true); return; }
    if (current_time > _end) { _then(false); return; }
    var _ctx = { c: _cond, e: _end, t: _then };
    t_after(100, method(_ctx, function() { __t_wait_loop(c, e, t); }));
}

function t_next()
{
    var _T = global.T;
    _T.after = [];
    _T.data = {};
    _T.step_i++;
    _T.until = current_time + 45000;
    if (_T.step_i >= array_length(_T.steps)) { t_end(); return; }
    _T.step_name = _T.steps[_T.step_i][0];
    t_log("step " + _T.step_name + " at " + string(floor(current_time / 100) / 10) + " s");
    var _f = _T.steps[_T.step_i][1];
    _f();
}

function t_end()
{
    var _T = global.T;
    _T.ended = true;
    supabase_shutdown();
    _T.until = current_time + 2500;
    t_log("done pass=" + string(_T.passed) + " fail=" + string(_T.failed) + " " + supabase_get_version() + " os " + string(os_type) + " browser " + string(os_browser) + " " + GM_runtime_version);
    t_log(_T.failed == 0 && _T.passed > 250 ? "RESULT=PASS" : "RESULT=FAIL");
    if (os_browser == browser_not_a_browser)
    {
        var _f = file_text_open_write("gmsupabase_autotest_log.txt");
        file_text_write_string(_f, _T.lines);
        file_text_close(_f);
        return;
    }
    var _m = ds_map_create();
    _m[? "Content-Type"] = "text/plain";
    http_request("save?name=gmsupabase_autotest_log.txt", "POST", _m, _T.lines);
    ds_map_destroy(_m);
}

function t_options()
{
    var _o = new SupabaseOptions();
    _o.save_file = "gmsupabase_test_session.json";
    _o.timeout_seconds = 15;
    _o.debug = environment_get_variable("GMSUPABASE_DEBUG") == "1";
    return _o;
}

/// A session event was seen since the step began
function t_saw(_event) { return array_contains(global.T.events, _event); }

// ---- offline

function t_sha()
{
    t_is(supabase_sha256_hex(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "empty");
    t_is(supabase_sha256_hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "abc");
    t_is(supabase_sha256_hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"), "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1", "two blocks");
    t_is(supabase_sha256_hex("The quick brown fox jumps over the lazy dog"), "d7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592", "fox");
    t_is(supabase_sha256_hex(string_repeat("a", 1000)), "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3", "1000 a");
    t_is(supabase_sha256_hex("h\u00e9llo \u4e16\u754c"), "41fdd4962650507e535fde55a87df81f9d8a7e12e5663ac3012caaa20432f621", "utf-8");
    t_is(supabase_sha256_hex(string_repeat("x", 55)), "d5e285683cd4efc02d021a5c62014694958901005d6f71e89e0989fac77e4072", "55 bytes");
    t_is(supabase_sha256_hex(string_repeat("x", 56)), "04c26261370ee7541549d16dee320c723e3fd14671e66a099afe0a377c16888e", "56 bytes");
    t_is(supabase_sha256_hex(string_repeat("x", 64)), "7ce100971f64e7001e8fe5a51973ecdfe1ced42befe7ee8d5fd6219506b5393c", "64 bytes");
    t_is(array_length(supabase_sha256_bytes("abc")), 32, "32 bytes");
    t_next();
}

function t_b64()
{
    // RFC 7636, appendix B
    t_is(supabase_pkce_challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "RFC 7636 challenge");
    t_is(supabase_base64url_encode_bytes([]), "", "empty");
    t_is(supabase_base64url_encode_bytes([102]), "Zg", "f");
    t_is(supabase_base64url_encode_bytes([102, 111]), "Zm8", "fo");
    t_is(supabase_base64url_encode_bytes([102, 111, 111]), "Zm9v", "foo");
    t_is(supabase_base64url_encode_bytes([251, 255, 254]), "-__-", "url alphabet");
    t_is(supabase_base64url_decode_text("eyJzdWIiOiLDqSIsIm4iOjF9"), "{\"sub\":\"\u00e9\",\"n\":1}", "decode utf-8");
    t_is(supabase_base64url_decode_text("Zm9v"), "foo", "decode");
    t_is(supabase_base64url_decode_text("Zg=="), "f", "decode padded");
    t_is(supabase_base64url_decode_text("Z"), "", "decode broken length");
    t_is(supabase_base64url_decode_text("ab$c"), "", "decode bad character");
    var _v1 = supabase_pkce_verifier(), _v2 = supabase_pkce_verifier();
    t_is(string_length(_v1), 64, "verifier length");
    t_ok(_v1 != _v2, "two verifiers differ");
    t_ok(__supabase_plain(_v1, 43, 128), "verifier characters");
    t_next();
}

function t_text()
{
    t_is(__supabase_url_encode("a b/\u00fc&=?"), "a%20b%2F%C3%BC%26%3D%3F", "url encode");
    t_is(__supabase_url_encode("x/y z", "/"), "x/y%20z", "url encode keeps /");
    t_is(__supabase_num(5), "5", "whole number");
    t_is(__supabase_num(-2.5), "-2.5", "fraction");
    t_is(__supabase_num(0.123456), "0.123456", "six digits");
    t_is(__supabase_num(1000000000000), "1000000000000", "big");
    t_is(__supabase_pg_value(true), "true", "bool");
    t_is(supabase_json_stringify({ a: 2 }), "{\"a\":2}", "json whole number");
    t_is(supabase_json_stringify([1.5, -3, true, undefined, "x\"\n\u0001\u00e9"]), "[1.5,-3,true,null,\"x\\\"\\n\\u0001\u00e9\"]", "json values");
    t_is(supabase_json_stringify({ f: function() { } }), "{}", "json leaves out functions");
    var _round = json_parse(supabase_json_stringify({ n: 0.1, big: 123456789012, s: "\u4e16" }));
    t_ok(_round.n == 0.1 && _round.big == 123456789012 && _round.s == "\u4e16", "json round trip");
    t_is(__supabase_pg_value(undefined), "null", "undefined");
    t_is(__supabase_pg_list(["a", "b c", "x,y", 3]), "a,\"b c\",\"x,y\",3", "in list");
    t_is(__supabase_pg_container([1, 2]), "{1,2}", "array");
    t_ok(__supabase_email_ok("a@b.co") && !__supabase_email_ok("ab.co") && !__supabase_email_ok("a@@b") && !__supabase_email_ok("a b@c.d"), "e-mail check");
    t_ok(__supabase_path_ok("u/a.txt") && !__supabase_path_ok("/a") && !__supabase_path_ok("a/../b") && !__supabase_path_ok("a//b") && !__supabase_path_ok(""), "path check");
    t_ok(__supabase_address_ok("https://abc.supabase.co") && __supabase_address_ok("http://127.0.0.1:54321") && __supabase_address_ok("http://192.168.1.5:54321"), "good addresses");
    t_ok(!__supabase_address_ok("http://abc.supabase.co") && !__supabase_address_ok("ftp://x") && !__supabase_address_ok("https://a b") && !__supabase_address_ok("https://u@evil.com") && !__supabase_address_ok("https://x.co?a=1"), "bad addresses");
    t_is(__supabase_jwt_role("eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.x"), "service_role", "jwt role");
    // GameMaker's web build: a struct field named "score" reads undefined. Information only
    var _j = json_parse("{\"score\":5,\"points\":6}");
    t_log("info: json field score reads " + string(_j[$ "score"]) + ", points reads " + string(_j[$ "points"]));
    t_is(_j[$ "points"], 6, "points field");
    t_next();
}

function t_before()
{
    supabase_shutdown();
    t_ok(!supabase_is_ready(), "not ready");
    t_ok(!supabase_from("scores").select().run(function(_r) { t_ok(false, "callback without init"); }), "query before init");
    t_ok(string_pos("supabase_init", supabase_get_last_error()) > 0, "error text: " + supabase_get_last_error());
    t_ok(!supabase_rpc("add_numbers", { a: 1, b: 2 }, undefined), "rpc before init");
    t_ok(!supabase_auth_sign_in_anonymously(undefined), "sign-in before init");
    t_is(supabase_channel("x"), undefined, "channel before init");
    t_ok(!supabase_storage_upload("b", "a.txt", "x", undefined), "upload before init");
    t_ok(!supabase_auth_is_signed_in(), "not signed in");
    t_is(supabase_auth_get_user_id(), "", "no user id");
    t_is(supabase_auth_on_change(function(_e, _s) { }), -1, "on_change before init");
    t_ok(!supabase_realtime_is_connected(), "not connected");
    supabase_realtime_disconnect();
    supabase_remove_all_channels();
    t_after(1500, t_next);
}

function t_bad_init()
{
    t_ok(!supabase_init("http://abc.supabase.co", global.T.key), "http to the internet refused");
    t_ok(!supabase_init("not an address", global.T.key), "nonsense address refused");
    t_ok(!supabase_init(TEST_URL, ""), "empty key refused");
    t_ok(!supabase_init(TEST_URL, "sb_secret_abcdefghijklmnop"), "secret key refused");
    t_ok(string_pos("secret", supabase_get_last_error()) > 0, "says why: " + supabase_get_last_error());
    t_ok(!supabase_init(TEST_URL, "eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.abcdef"), "service_role key refused");
    t_ok(!supabase_init(TEST_URL, "key with spaces in it"), "damaged key refused");
    t_ok(!supabase_init(TEST_URL, global.T.key, 5), "options must be a struct");
    t_ok(!supabase_is_ready(), "still not ready");
    t_next();
}

function t_query_checks()
{
    if (file_exists("gmsupabase_test_session.json")) file_delete("gmsupabase_test_session.json");
    supabase_init(TEST_URL, global.T.key, t_options());
    t_ok(!supabase_from("scores").update({ points: 1 }).run(), "update without filter refused");
    t_ok(!supabase_from("scores").delete_rows().run(), "delete without filter refused");
    t_ok(!supabase_from("bad name;").select().run(), "bad table name");
    t_ok(!supabase_from("scores").eq("a b", 1).run(), "bad column");
    t_ok(!supabase_from("scores").insert(5).run(), "insert needs rows");
    t_ok(!supabase_from("scores").insert([]).run(), "insert needs rows (empty)");
    t_ok(!supabase_from("scores").limit(-1).run(), "negative limit");
    t_ok(!supabase_from("scores").range(5, 2).run(), "range backwards");
    t_ok(!supabase_from("scores").in_("id", 5).run(), "in_ needs array");
    t_ok(!supabase_from("scores").is_("id", 5).run(), "is_ takes null/bool");
    t_ok(!supabase_from("scores").count("lots").run(), "unknown count");
    t_ok(!supabase_from("scores").select().run("x"), "callback must be a function");
    var _q = supabase_from("scores").select().limit(1);
    t_ok(_q.run(), "first run");
    t_ok(!_q.run(), "second run refused");
    t_ok(!supabase_rpc("bad name", {}, undefined), "bad function name");
    t_ok(!supabase_rpc("add_numbers", 5, undefined), "rpc arguments must be a struct");
    t_ok(!supabase_from("scores").select().eq("x", string_repeat("a", 9000)).run(), "too long address");
    t_ok(!supabase_storage_upload("bad bucket", "a", "x", undefined), "bad bucket");
    t_ok(!supabase_storage_upload("b", "../a", "x", undefined), "path with ..");
    t_ok(!supabase_storage_upload("b", "a.txt", "", undefined), "empty file");
    t_ok(!supabase_storage_upload("b", "a.txt", [1, 2], undefined), "data must be a buffer or text");
    t_ok(!supabase_storage_create_signed_url("b", "a.txt", 0, undefined), "zero seconds");
    t_ok(!supabase_storage_remove("b", [], undefined), "remove nothing");
    t_ok(!supabase_auth_sign_up("not an email", "x", undefined), "bad e-mail");
    t_ok(!supabase_auth_sign_in_with_password("a@b.co", "", undefined), "empty password");
    t_ok(!supabase_auth_update_user({ colour: 1 }, undefined), "update without session");
    t_ok(!supabase_auth_refresh_session(), "refresh without session");
    t_ok(!supabase_auth_exchange_code("abcdef", undefined), "exchange without a started sign-in");
    t_is(supabase_auth_oauth_url("github", "nothing"), "", "bad redirect");
    t_is(supabase_channel("bad name!"), undefined, "bad channel name");
    var _ch = supabase_channel("checks");
    t_ok(!supabase_channel_on_postgres_changes(_ch, "MOVE", "public", "scores", "", function(_c) { }), "bad change event");
    t_ok(!supabase_channel_send(_ch, "e", 5), "payload must be a struct");
    t_ok(!supabase_channel_track(_ch, "x"), "state must be a struct");
    t_ok(!supabase_channel_on_broadcast({}, "e", function(_p) { }), "not a channel");
    t_ok(supabase_channel("checks") == _ch, "same name, same channel");
    supabase_channel_unsubscribe(_ch);
    t_ok(!supabase_channel_send(_ch, "e", {}), "unsubscribed channel refused");
    t_after(2500, t_next);   // the query that ran
}

// ---- auth and database

function t_init()
{
    var _T = global.T;
    supabase_shutdown();
    if (file_exists("gmsupabase_test_session.json")) file_delete("gmsupabase_test_session.json");
    t_ok(supabase_init(TEST_URL + "/", _T.key, t_options()), "init: " + supabase_get_last_error());
    t_is(supabase_get_url(), TEST_URL, "trailing slash removed");
    t_ok(supabase_is_ready(), "ready");
    t_ok(!supabase_auth_is_signed_in(), "nobody yet");
    var _id = supabase_auth_on_change(function(_e, _s) { array_push(global.T.events, _e); });
    t_ok(_id > 0, "listener id");
    t_ok(t_saw("INITIAL_SESSION"), "INITIAL_SESSION at once");
    // public table as nobody
    supabase_from("scores").select("id").limit(1).run(function(_r) { t_res(_r, "select as nobody"); t_ok(is_array(_r.data), "array"); t_next(); });
}

function t_anon()
{
    var _T = global.T;
    _T.events = [];
    supabase_auth_sign_in_anonymously(function(_r)
    {
        if (!t_res(_r, "anonymous sign-in")) { t_next(); return; }
        t_ok(is_struct(_r.session) && _r.session.access_token != "" && _r.session.refresh_token != "", "tokens");
        t_ok(supabase_auth_is_signed_in(), "signed in");
        t_ok(supabase_auth_is_anonymous(), "anonymous");
        global.T.uid = supabase_auth_get_user_id();
        t_is(string_length(global.T.uid), 36, "user id is a UUID");
        t_ok(t_saw("SIGNED_IN"), "SIGNED_IN event");
        t_ok(_r.session.expires_at > __supabase_unix_now(), "expires later");
        t_ok(file_exists("gmsupabase_test_session.json"), "session saved");
        t_next();
    }, { nick: "tester" });
}

function t_rpc()
{
    supabase_rpc("add_numbers", { a: 2, b: 3 }, function(_r)
    {
        t_res(_r, "add_numbers");
        t_is(_r.data, 5, "2 + 3");
        supabase_rpc("whoami", undefined, function(_r2)
        {
            t_res(_r2, "whoami");
            t_is(_r2.data, global.T.uid, "the database sees the player");
            supabase_rpc("fail_on_purpose", {}, function(_r3)
            {
                t_ok(!_r3.ok, "error comes back");
                t_is(_r3.error, SupabaseError.Http, "http error");
                t_is(_r3.code, "P0001", "postgres code");
                t_ok(string_pos("gmsupabase test error", _r3.message) > 0, "message: " + _r3.message);
                t_is(_r3.status, 400, "status 400");
                t_next();
            });
        });
    });
}

function t_insert()
{
    var _T = global.T;
    var _name = "t" + _T.run;
    _T.name = _name;
    supabase_from("scores").insert({ name: _name, points: 100, level: "forest", data: { hero: "Ana", items: [1, 2] } }).select().run(function(_r)
    {
        if (!t_res(_r, "insert") || !is_array(_r.data) || array_length(_r.data) != 1) { t_ok(false, "one row back"); t_next(); return; }
        var _row = _r.data[0];
        global.T.row_id = _row[$ "id"];
        t_is(_row[$ "points"], 100, "points");
        t_is(_row[$ "user_id"], global.T.uid, "user_id filled by the database");
        t_is(_row.data.hero, "Ana", "jsonb");
        t_is(_r.status, 201, "201 created");
        // many rows at once, minimal answer
        supabase_from("scores").insert([{ name: global.T.name, points: 50, level: "cave" }, { name: global.T.name, points: 75 }, { name: global.T.name, points: 20, level: "sea" }]).run(function(_r2)
        {
            t_res(_r2, "insert many");
            t_is(_r2.data, undefined, "nothing back without select");
            supabase_from("scores").select("id,points,level").eq("name", global.T.name).order("points", false).run(function(_r3)
            {
                t_res(_r3, "select");
                t_is(array_length(_r3.data), 4, "4 rows");
                if (array_length(_r3.data) == 4) { t_is(_r3.data[0][$ "points"], 100, "highest first"); t_is(_r3.data[3][$ "points"], 20, "lowest last"); t_ok(!variable_struct_exists(_r3.data[0], "name"), "only asked columns"); }
                t_next();
            });
        });
    });
}

function t_filters()
{
    var _n = global.T.name;
    supabase_from("scores").select("points").eq("name", _n).gt("points", 50).lte("points", 100).order("points").run(function(_r)
    {
        t_res(_r, "gt/lte");
        t_is(array_length(_r.data), 2, "75 and 100");
        supabase_from("scores").select("points").eq("name", global.T.name).in_("level", ["cave", "sea"]).run(function(_r2)
        {
            t_res(_r2, "in_");
            t_is(array_length(_r2.data), 2, "cave and sea");
            supabase_from("scores").select("points").eq("name", global.T.name).is_("level", undefined).run(function(_r3)
            {
                t_res(_r3, "is_ null");
                t_is(array_length(_r3.data), 1, "one without level");
                supabase_from("scores").select("points").ilike("name", string_upper(global.T.name)).like("level", "f%").run(function(_r4)
                {
                    t_res(_r4, "like/ilike");
                    t_is(array_length(_r4.data), 1, "forest");
                    supabase_from("scores").select("points").eq("name", global.T.name).not_("level", "is", "null").neq("level", "sea").or_("points.eq.100,points.eq.50").run(function(_r5)
                    {
                        t_res(_r5, "not/neq/or");
                        t_is(array_length(_r5.data), 2, "100 and 50");
                        supabase_from("scores").select("points").match({ name: global.T.name, level: "forest" }).contains("data", { hero: "Ana" }).eq("data->>hero", "Ana").run(function(_r6)
                        {
                            t_res(_r6, "match/contains/json path");
                            t_is(array_length(_r6.data), 1, "one row");
                            t_next();
                        });
                    });
                });
            });
        });
    });
}

function t_count()
{
    supabase_from("scores").select("id").eq("name", global.T.name).order("points").range(1, 2).count().run(function(_r)
    {
        t_res(_r, "range + count");
        t_is(array_length(_r.data), 2, "two rows in the page");
        t_is(_r.count, 4, "count of all");
        supabase_from("scores").select("id").eq("name", global.T.name).count("exact", true).run(function(_r2)
        {
            t_res(_r2, "head count");
            t_is(_r2.count, 4, "count alone");
            t_is(array_length(_r2.data), 0, "no rows");
            supabase_from("scores").select("id").eq("name", global.T.name).limit(1).run(function(_r3)
            {
                t_is(_r3.count, -1, "count not asked");
                t_is(array_length(_r3.data), 1, "limit 1");
                t_next();
            });
        });
    });
}

function t_single()
{
    supabase_from("scores").select().eq("id", global.T.row_id).single().run(function(_r)
    {
        t_res(_r, "single");
        t_ok(is_struct(_r.data), "a struct");
        if (is_struct(_r.data)) t_is(_r.data[$ "points"], 100, "the row");
        supabase_from("scores").select().eq("name", global.T.name).single().run(function(_r2)
        {
            t_ok(!_r2.ok, "single with 4 rows fails");
            t_is(_r2.code, "PGRST116", "code PGRST116");
            supabase_from("scores").select().eq("id", -5).maybe_single().run(function(_r3)
            {
                t_res(_r3, "maybe_single none");
                t_is(_r3.data, undefined, "undefined");
                supabase_from("scores").select().eq("id", global.T.row_id).maybe_single().run(function(_r4)
                {
                    t_res(_r4, "maybe_single one");
                    t_ok(is_struct(_r4.data), "struct");
                    supabase_from("scores").select().eq("name", global.T.name).maybe_single().run(function(_r5)
                    {
                        t_ok(!_r5.ok, "maybe_single with many fails");
                        t_next();
                    });
                });
            });
        });
    });
}

function t_update()
{
    supabase_from("scores").update({ points: 120, level: "summit" }).eq("id", global.T.row_id).select("points,level").run(function(_r)
    {
        t_res(_r, "update");
        if (is_array(_r.data) && array_length(_r.data) == 1) { t_is(_r.data[0][$ "points"], 120, "new points"); t_is(_r.data[0][$ "level"], "summit", "new level"); }
        else t_ok(false, "one row back");
        supabase_from("scores").delete_rows().eq("name", global.T.name).lt("points", 30).select("id").run(function(_r2)
        {
            t_res(_r2, "delete");
            t_is(array_length(_r2.data), 1, "one deleted");
            supabase_from("scores").select("id").eq("name", global.T.name).count("exact", true).run(function(_r3)
            {
                t_is(_r3.count, 3, "3 left");
                t_next();
            });
        });
    });
}

function t_upsert()
{
    var _id = global.T.row_id;
    supabase_from("scores").upsert({ id: _id, name: global.T.name, points: 130 }).select("id,points").run(function(_r)
    {
        // id is "generated always": PostgREST can't write it, so upsert by id is refused. That is Postgres' rule, and the error must come back
        if (_r.ok) { t_is(_r.data[0][$ "points"], 130, "upsert changed the row"); }
        else { t_ok(_r.code != "", "upsert error has a code: " + _r.message); }
        supabase_from("notes").upsert([{ body: "first" }, { body: "second" }]).select("id,body").run(function(_r2)
        {
            t_res(_r2, "upsert new rows");
            t_is(array_length(_r2.data), 2, "two rows");
            global.T.note_ids = [_r2.data[0][$ "id"], _r2.data[1][$ "id"]];
            supabase_from("notes").upsert({ id: global.T.note_ids[0], body: "changed" }, "id", true).select().run(function(_r3)
            {
                // ignore duplicates: nothing changes. ("generated always" makes PostgREST refuse a given id; either way "first" stays)
                supabase_from("notes").select("body").eq("id", global.T.note_ids[0]).single().run(function(_r4)
                {
                    t_res(_r4, "read note");
                    t_is(_r4.data[$ "body"], "first", "ignore_duplicates kept the row");
                    t_next();
                });
            });
        });
    });
}

function t_rls()
{
    // as nobody: the private notes are invisible, the public scores can't be written
    var _ses = supabase_auth_get_session();
    global.T.keep_session = _ses;
    global.__supabase.session = undefined;
    supabase_from("notes").select().run(function(_r)
    {
        t_res(_r, "notes as nobody");
        t_is(array_length(_r.data), 0, "no notes visible");
        supabase_from("scores").insert({ name: "nobody", points: 1 }).run(function(_r2)
        {
            t_ok(!_r2.ok, "insert as nobody refused");
            t_ok(_r2.status == 401 || _r2.status == 403, "401 or 403: " + string(_r2.status));
            t_is(_r2.code, "42501", "row level security code");
            global.__supabase.session = global.T.keep_session;
            supabase_from("notes").select().run(function(_r3)
            {
                t_res(_r3, "notes as the player");
                t_is(array_length(_r3.data), 2, "own notes");
                t_next();
            });
        });
    });
}

function t_db_errors()
{
    supabase_from("no_such_table").select().run(function(_r)
    {
        t_ok(!_r.ok, "missing table");
        t_is(_r.status, 404, "404");
        t_ok(string_pos("PGRST", _r.code) == 1, "PGRST code: " + _r.code);
        supabase_from("scores").insert({ name: "", points: 1 }).run(function(_r2)
        {
            t_ok(!_r2.ok, "check constraint");
            t_is(_r2.code, "23514", "23514");
            supabase_from("scores").select("nope").run(function(_r3)
            {
                t_ok(!_r3.ok, "missing column");
                t_is(_r3.code, "42703", "42703");
                t_next();
            });
        });
    });
}

function t_refresh()
{
    var _T = global.T;
    _T.events = [];
    var _old = supabase_auth_get_session();
    _T.old_access = _old.access_token;
    _T.old_refresh = _old.refresh_token;
    t_ok(supabase_auth_refresh_session(function(_r)
    {
        t_res(_r, "refresh");
        var _new = supabase_auth_get_session();
        t_ok(_new != undefined && _new.refresh_token != global.T.old_refresh, "new refresh token");
        t_ok(_new != undefined && _new.access_token != global.T.old_access, "new access token");
        t_ok(t_saw("TOKEN_REFRESHED"), "TOKEN_REFRESHED event");
        t_is(supabase_auth_get_user_id(), global.T.uid, "same player");
        // the session renews itself a minute before its end: make it look old
        global.T.events = [];
        global.__supabase.session.__local_end = __supabase_now() + 30;
        t_wait(function() { return t_saw("TOKEN_REFRESHED"); }, 5000, function(_ok)
        {
            t_ok(_ok, "renewed by itself");
            t_ok(supabase_auth_get_session().__local_end - __supabase_now() > 600, "fresh again");
            t_next();
        });
    }), "refresh started");
}

function t_expired()
{
    // a damaged token: the server says 401, the session is renewed and the request sent once more
    var _ses = supabase_auth_get_session();
    _ses.access_token = string_copy(_ses.access_token, 1, string_length(_ses.access_token) - 6) + "AAAAAA";
    global.T.events = [];
    supabase_from("notes").select("id").run(function(_r)
    {
        t_res(_r, "request after a bad token");
        t_is(array_length(_r.data), 2, "own notes (the player was known)");
        t_ok(t_saw("TOKEN_REFRESHED"), "renewed in between");
        // a request when the token runs out in seconds waits for the renewal
        global.T.events = [];
        global.__supabase.session.__local_end = __supabase_now() + 5;
        global.__supabase.refreshing = false;
        supabase_rpc("whoami", undefined, function(_r2)
        {
            t_res(_r2, "request with an old token");
            t_is(_r2.data, global.T.uid, "still the player");
            t_ok(t_saw("TOKEN_REFRESHED"), "renewed first");
            t_next();
        });
    });
}

function t_saved()
{
    // the game ends and starts again: the player is still signed in
    var _uid = global.T.uid;
    supabase_shutdown();
    t_ok(file_exists("gmsupabase_test_session.json"), "file kept after shutdown");
    supabase_init(TEST_URL, global.T.key, t_options());
    t_ok(supabase_auth_is_signed_in(), "signed in after start");
    t_is(supabase_auth_get_user_id(), _uid, "same player");
    global.T.events = [];
    supabase_auth_on_change(function(_e, _s) { array_push(global.T.events, _e); });
    t_ok(t_saw("INITIAL_SESSION") && supabase_auth_get_session() != undefined, "INITIAL_SESSION with the session");
    supabase_auth_get_user(function(_r)
    {
        t_res(_r, "get_user after start");
        t_is(_r.user.id, global.T.uid, "server knows the player");
        t_ok(t_saw("USER_UPDATED"), "USER_UPDATED");
        // a saved session of another project is not used
        supabase_shutdown();
        __supabase_file_write("gmsupabase_test_session.json", "{\"v\":1,\"url\":\"https://other.supabase.co\",\"access_token\":\"a.b.c\",\"refresh_token\":\"abcd\",\"expires_at\":1}");
        supabase_init(TEST_URL, global.T.key, t_options());
        t_ok(!supabase_auth_is_signed_in(), "other project's session ignored");
        supabase_shutdown();
        __supabase_file_write("gmsupabase_test_session.json", "{ damaged");
        supabase_init(TEST_URL, global.T.key, t_options());
        t_ok(!supabase_auth_is_signed_in(), "damaged file ignored");
        supabase_auth_on_change(function(_e, _s) { array_push(global.T.events, _e); });
        t_next();
    });
}

function t_signup()
{
    var _T = global.T;
    _T.email = "gmsupabase-" + _T.run + "-" + string(irandom(99999)) + "@example.com";
    _T.events = [];
    supabase_auth_sign_up(_T.email, _T.password, function(_r)
    {
        if (!t_res(_r, "sign-up")) { t_next(); return; }
        t_ok(_r.session != undefined, "session at once (no confirmation on the local project)");
        t_is(_r.user.email, global.T.email, "e-mail");
        t_is(_r.user.user_metadata.team, "red", "metadata");
        t_ok(!supabase_auth_is_anonymous(), "not anonymous");
        global.T.uid2 = supabase_auth_get_user_id();
        t_ok(global.T.uid2 != global.T.uid, "a new player");
        t_ok(t_saw("SIGNED_IN"), "SIGNED_IN");
        supabase_auth_sign_up(global.T.email, global.T.password, function(_r2)
        {
            // an existing e-mail: Auth refuses (or, with confirmations on, pretends; locally it refuses)
            t_ok(!_r2.ok, "same e-mail twice refused");
            t_is(_r2.code, "user_already_exists", "code user_already_exists");
            t_next();
        });
    }, { team: "red" });
}

function t_password()
{
    var _T = global.T;
    _T.events = [];
    supabase_auth_sign_out(function(_r)
    {
        t_res(_r, "sign out");
        t_ok(!supabase_auth_is_signed_in(), "signed out");
        supabase_auth_sign_in_with_password(global.T.email, "wrong password", function(_r2)
        {
            t_ok(!_r2.ok, "wrong password refused");
            t_is(_r2.code, "invalid_credentials", "code invalid_credentials");
            t_is(_r2.status, 400, "400");
            t_ok(!supabase_auth_is_signed_in(), "still nobody");
            supabase_auth_sign_in_with_password(global.T.email, global.T.password, function(_r3)
            {
                t_res(_r3, "sign in");
                t_is(supabase_auth_get_user_id(), global.T.uid2, "same player as sign-up");
                t_ok(t_saw("SIGNED_OUT") && t_saw("SIGNED_IN"), "events out and in");
                t_next();
            });
        });
    });
}

function t_update_user()
{
    global.T.events = [];
    supabase_auth_update_user({ data: { team: "blue", level: 3 } }, function(_r)
    {
        t_res(_r, "update user");
        t_is(_r.user.user_metadata.team, "blue", "new metadata");
        t_ok(t_saw("USER_UPDATED"), "USER_UPDATED");
        t_is(supabase_auth_get_session().user.user_metadata.level, 3, "saved user updated");
        supabase_auth_update_user({ password: global.T.password + "2" }, function(_r2)
        {
            t_res(_r2, "new password");
            global.T.password += "2";
            t_next();
        });
    });
}

// ---- storage

function t_upload()
{
    var _T = global.T;
    var _dir = supabase_auth_get_user_id() + "/";
    _T.dir = _dir;
    supabase_storage_upload("player-files", _dir + "save.json", "{\"level\":3,\"name\":\"Ana \u00e9\"}", function(_r)
    {
        t_res(_r, "upload text");
        t_ok(is_struct(_r.data) && string_pos("player-files/", _r.data[$ "Key"] ?? "") == 1, "Key in the answer");
        var _b = buffer_create(300, buffer_fixed, 1);
        for (var _i = 0; _i < 300; _i++) buffer_write(_b, buffer_u8, _i mod 256);
        var _ok = supabase_storage_upload("player-files", global.T.dir + "bytes.bin", _b, function(_r2)
        {
            t_res(_r2, "upload bytes");
            supabase_storage_upload("player-files", global.T.dir + "save.json", "again", function(_r3)
            {
                t_ok(!_r3.ok, "existing file refused without upsert");
                t_ok(_r3.status == 409 || _r3.status == 400, "409/400: " + string(_r3.status));
                supabase_storage_upload("player-files", global.T.dir + "save.json", "{\"level\":4}", function(_r4)
                {
                    t_res(_r4, "upsert file");
                    t_next();
                }, { upsert: true, content_type: "application/json" });
            });
        }, { content_type: "application/octet-stream" });
        buffer_delete(_b);   // the call keeps a copy
        t_ok(_ok, "upload started");
    });
}

function t_download()
{
    supabase_storage_download_text("player-files", global.T.dir + "save.json", function(_r)
    {
        t_res(_r, "download text");
        t_is(_r.text, "{\"level\":4}", "the new text");
        if (file_exists("gmsupabase_test_bytes.bin")) file_delete("gmsupabase_test_bytes.bin");
        supabase_storage_download("player-files", global.T.dir + "bytes.bin", "gmsupabase_test_bytes.bin", function(_r2)
        {
            t_res(_r2, "download file");
            t_is(_r2.file, "gmsupabase_test_bytes.bin", "file name");
            var _b = file_exists(_r2.file) ? buffer_load(_r2.file) : -1;
            t_ok(_b >= 0, "file exists");
            if (_b >= 0)
            {
                t_is(buffer_get_size(_b), 300, "300 bytes");
                var _same = true;
                for (var _i = 0; _i < min(300, buffer_get_size(_b)); _i++) if (buffer_peek(_b, _i, buffer_u8) != _i mod 256) { _same = false; break; }
                t_ok(_same, "the same bytes");
                buffer_delete(_b);
            }
            supabase_storage_create_signed_url("player-files", global.T.dir + "save.json", 120, function(_r3)
            {
                t_res(_r3, "signed url");
                t_ok(string_pos(TEST_URL + "/storage/v1/object/sign/player-files/", _r3.url) == 1 && string_pos("token=", _r3.url) > 0, "full address: " + _r3.url);
                t_ok(string_pos("download=save%20copy.json", _r3.url) > 0, "download name");
                t_http(_r3.url, function(_status, _text)
                {
                    t_is(_status, 200, "signed url works without a key");
                    t_is(_text, "{\"level\":4}", "signed url content");
                    supabase_storage_download("player-files", global.T.dir + "missing.bin", "gmsupabase_test_missing.bin", function(_r4)
                    {
                        t_ok(!_r4.ok, "missing file");
                        t_next();
                    });
                });
            }, "save copy.json");
        });
    });
}

function t_files()
{
    var _d = global.T.dir;
    supabase_storage_list("player-files", string_copy(_d, 1, string_length(_d) - 1), function(_r)
    {
        t_res(_r, "list");
        var _names = [];
        if (is_array(_r.data)) for (var _i = 0; _i < array_length(_r.data); _i++) array_push(_names, _r.data[_i].name);
        array_sort(_names, true);
        t_is(string(_names), string(["bytes.bin", "save.json"]), "two files");
        supabase_storage_copy("player-files", global.T.dir + "save.json", global.T.dir + "copy.json", function(_r2)
        {
            t_res(_r2, "copy");
            supabase_storage_move("player-files", global.T.dir + "copy.json", global.T.dir + "moved/copy2.json", function(_r3)
            {
                t_res(_r3, "move");
                supabase_storage_create_signed_urls("player-files", [global.T.dir + "save.json", global.T.dir + "moved/copy2.json"], 60, function(_r4)
                {
                    t_res(_r4, "signed urls");
                    t_is(array_length(_r4.data), 2, "two addresses");
                    if (array_length(_r4.data) == 2) t_ok(string_pos(TEST_URL, _r4.data[1][$ "signedURL"]) == 1, "full address");
                    supabase_storage_remove("player-files", [global.T.dir + "moved/copy2.json", global.T.dir + "bytes.bin"], function(_r5)
                    {
                        t_res(_r5, "remove");
                        t_is(array_length(_r5.data), 2, "two removed");
                        supabase_storage_list("player-files", string_copy(global.T.dir, 1, string_length(global.T.dir) - 1), function(_r6)
                        {
                            t_res(_r6, "list again");
                            var _n = 0;
                            for (var _i = 0; _i < array_length(_r6.data); _i++) if (_r6.data[_i].id != undefined) _n++;
                            t_is(_n, 1, "one file left");
                            t_next();
                        }, { sort_by: "name", limit: 10 });
                    });
                });
            });
        });
    });
}

function t_public()
{
    var _p = global.T.dir + "hello world.txt";
    supabase_storage_upload("public-files", _p, "hello \u00e9", function(_r)
    {
        t_res(_r, "upload public");
        var _url = supabase_storage_get_public_url("public-files", global.T.dir + "hello world.txt");
        t_ok(string_pos("/storage/v1/object/public/public-files/", _url) > 0 && string_pos("hello%20world.txt", _url) > 0, "public address: " + _url);
        t_http(_url, function(_status, _text)
        {
            t_is(_status, 200, "public file without a key");
            t_is(_text, "hello \u00e9", "public content");
            supabase_storage_download("public-files", global.T.dir + "hello world.txt", "gmsupabase_test_public.txt", function(_r2)
            {
                t_res(_r2, "download public");
                var _pb = file_exists(_r2.file) ? buffer_load(_r2.file) : -1;
                var _pt = "";
                if (_pb >= 0) { buffer_seek(_pb, buffer_seek_start, 0); _pt = buffer_get_size(_pb) > 0 ? buffer_read(_pb, buffer_text) : ""; buffer_delete(_pb); }
                t_is(_pt, "hello \u00e9", "public file content");
                t_next();
            }, true);
        });
    });
}

function t_storage_refused()
{
    supabase_storage_upload("player-files", global.T.uid + "/not-mine.txt", "x", function(_r)
    {
        t_ok(!_r.ok, "upload into another player's folder refused");
        t_ok(_r.status == 400 || _r.status == 403, "400/403: " + string(_r.status));
        supabase_storage_upload("no-such-bucket", "a.txt", "x", function(_r2)
        {
            t_ok(!_r2.ok, "missing bucket");
            supabase_storage_download_text("player-files", global.T.uid + "/save.json", function(_r3)
            {
                t_ok(!_r3.ok, "another player's file can't be read");
                t_next();
            });
        });
    });
}

// ---- realtime

function t_broadcast()
{
    var _T = global.T;
    var _o = new SupabaseChannelOptions();
    _o.receive_own = true;
    _o.ack = true;
    var _ch = supabase_channel("room-" + _T.run, _o);
    _T.ch = _ch;
    _T.data.status = [];
    _T.data.got = [];
    _T.data.every = 0;
    supabase_channel_on_broadcast(_ch, "move", function(_p, _e) { t_push("got", _p); });
    supabase_channel_on_broadcast(_ch, "*", function(_p, _e) { t_inc("every"); });
    supabase_channel_on_status(_ch, function(_s, _m) { t_push("status", _s); if (_s != "SUBSCRIBED") t_log("status " + _s + " " + _m); });
    t_ok(supabase_channel_subscribe(_ch), "subscribe");
    t_ok(supabase_channel_subscribe(_ch), "subscribe twice is fine");
    t_wait(function() { return supabase_channel_get_state(global.T.ch) == "joined"; }, 15000, function(_ok)
    {
        t_ok(_ok, "joined");
        t_ok(supabase_realtime_is_connected(), "connected");
        t_ok(array_contains(global.T.data.status, "SUBSCRIBED"), "SUBSCRIBED status");
        supabase_channel_send(global.T.ch, "move", { px: 10, py: 20, name: "\u00e9" }, function(_r)
        {
            t_res(_r, "send with ack");
            t_wait(function() { return array_length(global.T.data.got) > 0; }, 5000, function(_ok2)
            {
                t_ok(_ok2, "own message came back");
                if (_ok2) { t_is(global.T.data.got[0][$ "px"], 10, "payload px"); t_is(global.T.data.got[0][$ "name"], "\u00e9", "payload text"); }
                supabase_channel_send(global.T.ch, "other", { a: 1 });
                t_wait(function() { return global.T.data.every >= 2; }, 5000, function(_ok3)
                {
                    t_ok(_ok3, "\"*\" gets every event");
                    t_is(array_length(global.T.data.got), 1, "\"move\" only gets move");
                    t_next();
                });
            });
        });
    });
}

function t_presence()
{
    var _T = global.T;
    var _o = new SupabaseChannelOptions();
    _o.presence_key = "player-" + _T.run;
    var _ch = supabase_channel("lobby-" + _T.run, _o);
    _T.lobby = _ch;
    _T.data.events = [];
    supabase_channel_on_presence(_ch, function(_e, _d) { t_push("events", _e); });
    supabase_channel_track(_ch, { nick: "Ana", hero: 2 });   // before the join: sent once joined
    supabase_channel_subscribe(_ch);
    t_wait(function() { return variable_struct_exists(supabase_channel_get_presence(global.T.lobby), "player-" + global.T.run); }, 15000, function(_ok)
    {
        t_ok(_ok, "own presence listed");
        t_ok(array_contains(global.T.data.events, "join"), "join event");
        t_ok(array_contains(global.T.data.events, "sync"), "sync event");
        var _me = supabase_channel_get_presence(global.T.lobby)[$ "player-" + global.T.run];
        if (is_array(_me) && array_length(_me) > 0) { t_is(_me[0][$ "nick"], "Ana", "state nick"); t_is(_me[0][$ "hero"], 2, "state hero"); }
        global.T.data.events = [];
        supabase_channel_track(global.T.lobby, { nick: "Ana", hero: 3 });
        t_wait(function() { var _m = supabase_channel_get_presence(global.T.lobby)[$ "player-" + global.T.run]; return is_array(_m) && array_length(_m) == 1 && _m[0].hero == 3; }, 8000, function(_ok2)
        {
            t_ok(_ok2, "track again changes the state (one entry)");
            supabase_channel_untrack(global.T.lobby);
            t_wait(function() { return !variable_struct_exists(supabase_channel_get_presence(global.T.lobby), "player-" + global.T.run); }, 8000, function(_ok3)
            {
                t_ok(_ok3, "untrack removes it");
                t_ok(array_contains(global.T.data.events, "leave"), "leave event");
                t_next();
            });
        });
    });
}

function t_changes()
{
    var _T = global.T;
    var _ch = supabase_channel("db-" + _T.run);
    _T.db = _ch;
    _T.data.changes = [];
    // other copies of the test may run at the same time against the same database: keep only this run's rows
    supabase_channel_on_postgres_changes(_ch, "*", "public", "scores", "", function(_c)
    {
        var _mine = (is_struct(_c.record) && t_f(_c.record, "name") == "rt-" + global.T.run) || (is_struct(_c.old_record) && t_f(_c.old_record, "name") == "rt-" + global.T.run)
            // with row level security on, a DELETE's old record has only the primary key
            || (_c.type == "DELETE" && is_struct(_c.old_record) && t_f(_c.old_record, "id") == (global.T[$ "rt_id"] ?? -2));
        if (_mine) t_push("changes", _c);
    });
    supabase_channel_subscribe(_ch);
    t_wait(function() { return supabase_channel_get_state(global.T.db) == "joined"; }, 15000, function(_ok)
    {
        t_ok(_ok, "joined with database changes");
        t_ok(global.T.db.changes[0].id != -1, "the server gave the binding an id");
        // the server needs a moment after the join before it sends changes
        t_after(1500, function()
        {
            supabase_from("scores").insert({ name: "rt-" + global.T.run, points: 7 }).select("id").run(function(_r)
            {
                t_res(_r, "insert for realtime");
                global.T.rt_id = _r.ok ? _r.data[0][$ "id"] : -1;
                t_wait(function() { return array_length(global.T.data.changes) > 0; }, 10000, function(_ok2)
                {
                    t_ok(_ok2, "INSERT came");
                    if (_ok2)
                    {
                        var _c = global.T.data.changes[0];
                        t_is(_c[$ "type"], "INSERT", "type");
                        t_is(_c[$ "table"], "scores", "table");
                        t_is(t_f(_c[$ "record"], "points"), 7, "record");
                        t_ok(_c[$ "commit_timestamp"] != "", "timestamp");
                    }
                    supabase_from("scores").update({ points: 8 }).eq("id", global.T.rt_id).run(function(_r2)
                    {
                        t_res(_r2, "update for realtime");
                        t_wait(function() { return array_length(global.T.data.changes) > 1; }, 10000, function(_ok3)
                        {
                            t_ok(_ok3, "UPDATE came");
                            if (_ok3) { var _c2 = global.T.data.changes[1]; t_is(_c2[$ "type"], "UPDATE", "type"); t_is(t_f(_c2[$ "record"], "points"), 8, "new"); t_is(t_f(_c2[$ "old_record"], "points"), 7, "old (replica identity full)"); }
                            supabase_from("scores").delete_rows().eq("id", global.T.rt_id).run(function(_r3)
                            {
                                t_res(_r3, "delete for realtime");
                                t_wait(function() { return array_length(global.T.data.changes) > 2; }, 10000, function(_ok4)
                                {
                                    t_ok(_ok4, "DELETE came");
                                    if (_ok4) { t_is(global.T.data.changes[2][$ "type"], "DELETE", "type"); t_is(t_f(global.T.data.changes[2].old_record, "id"), global.T.rt_id, "old id"); }
                                    t_next();
                                });
                            });
                        });
                    });
                });
            });
        });
    });
}

function t_change_filter()
{
    var _T = global.T;
    var _ch = supabase_channel("dbf-" + _T.run);
    _T.dbf = _ch;
    _T.data.got = [];
    _T.data.inserts = 0;
    supabase_channel_on_postgres_changes(_ch, "INSERT", "public", "scores", "name=eq.only-" + _T.run, function(_c) { t_push("got", t_f(_c[$ "record"], "name")); });
    supabase_channel_on_postgres_changes(_ch, "INSERT", "public", "notes", "", function(_c) { t_inc("inserts"); });
    supabase_channel_subscribe(_ch);
    t_wait(function() { return supabase_channel_get_state(global.T.dbf) == "joined"; }, 15000, function(_ok)
    {
        t_ok(_ok, "joined with two bindings");
        t_after(1500, function()
        {
            supabase_from("scores").insert([{ name: "other-" + global.T.run, points: 1 }, { name: "only-" + global.T.run, points: 2 }]).run(function(_r)
            {
                supabase_from("notes").insert({ body: "rt" }).run(function(_r2)
                {
                    t_wait(function() { return array_length(global.T.data.got) > 0 && global.T.data.inserts > 0; }, 10000, function(_ok2)
                    {
                        t_ok(_ok2, "filtered change and second binding came");
                        t_after(1000, function()
                        {
                            t_is(string(global.T.data.got), string(["only-" + global.T.run]), "only the matching row");
                            t_is(global.T.data.inserts, 1, "one note");
                            supabase_channel_unsubscribe(global.T.dbf);
                            t_next();
                        });
                    });
                });
            });
        });
    });
}

function t_http_broadcast()
{
    // a channel that is not joined sends over HTTP; the joined "room" channel of this game hears it
    var _T = global.T;
    _T.data.got = [];
    supabase_channel_on_broadcast(_T.ch, "http", function(_p) { t_push("got", _p); });
    var _side = supabase_channel("room-" + _T.run);   // the same channel: joined, so over the WebSocket
    t_ok(_side == _T.ch, "same channel");
    var _other = supabase_channel("room2-" + _T.run);
    _T.other = _other;
    supabase_channel_send(_other, "x", { a: 1 }, function(_r) { t_res(_r, "http broadcast to another channel"); t_is(_r.status, 202, "202 accepted"); });
    // over HTTP to the joined channel: send from a struct that only names it
    var _body = { messages: [{ topic: "room-" + _T.run, event: "http", payload: { via: "http" } }] };
    __supabase_request({ method: "POST", path: "/realtime/v1/api/broadcast", body: supabase_json_stringify(_body), callback: function(_r) { t_res(_r, "http broadcast"); } });
    t_wait(function() { return array_length(global.T.data.got) > 0; }, 10000, function(_ok)
    {
        t_ok(_ok, "joined channel heard the HTTP message");
        if (_ok) t_is(global.T.data.got[0][$ "via"], "http", "payload");
        supabase_channel_unsubscribe(global.T.other);
        t_next();
    });
}

function t_private()
{
    var _T = global.T;
    var _o = new SupabaseChannelOptions();
    _o.private = true;
    var _ch = supabase_channel("private-" + _T.run, _o);
    _T.priv = _ch;
    _T.data.st = [];
    supabase_channel_on_status(_ch, function(_s, _m) { t_push("st", _s + ":" + _m); });
    supabase_channel_subscribe(_ch);
    t_wait(function() { return supabase_channel_get_state(global.T.priv) == "joined"; }, 15000, function(_ok)
    {
        t_ok(_ok, "private channel joined by a player: " + string(global.T.data.st));
        // a private topic the rules don't allow
        var _o2 = new SupabaseChannelOptions();
        _o2.private = true;
        var _no = supabase_channel("secret-" + global.T.run, _o2);
        global.T.no = _no;
        global.T.data.st2 = [];
        supabase_channel_on_status(_no, function(_s, _m) { t_push("st2", _s); global.T.data[$ "why"] = _m; });
        supabase_channel_subscribe(_no);
        t_wait(function() { return array_contains(global.T.data.st2, "CHANNEL_ERROR"); }, 15000, function(_ok2)
        {
            t_ok(_ok2, "refused private channel: CHANNEL_ERROR");
            t_ok(string_length(global.T.data[$ "why"] ?? "") > 0, "with a reason: " + string(global.T.data[$ "why"]));
            supabase_channel_unsubscribe(global.T.no);
            supabase_channel_unsubscribe(global.T.priv);
            t_next();
        });
    });
}

function t_reconnect()
{
    var _T = global.T;
    _T.data.status = [];
    supabase_channel_on_status(_T.ch, function(_s, _m) { t_push("status", _s); });
    // the line is cut (as if the network went away): it comes back by itself and joins again
    __supabase_rt_lost(global.__supabase, "test: cut");
    t_ok(!supabase_realtime_is_connected(), "cut");
    t_ok(array_contains(_T.data.status, "CHANNEL_ERROR"), "CHANNEL_ERROR on the loss");
    t_wait(function() { return array_contains(global.T.data.status, "SUBSCRIBED"); }, 15000, function(_ok)
    {
        t_ok(_ok, "joined again by itself");
        t_ok(supabase_realtime_is_connected(), "connected again");
        global.T.data.status = [];
        global.T.nch = array_length(supabase_realtime_get_channels());
        supabase_realtime_disconnect();
        t_ok(array_contains(global.T.data.status, "CLOSED"), "CLOSED on disconnect");
        t_after(2500, function()
        {
            t_ok(!supabase_realtime_is_connected(), "stays closed after disconnect");
            t_is(array_length(supabase_realtime_get_channels()), global.T.nch, "channels kept");
            supabase_realtime_connect();
            t_wait(function() { return supabase_channel_get_state(global.T.ch) == "joined"; }, 15000, function(_ok2)
            {
                t_ok(_ok2, "connect joins again");
                t_next();
            });
        });
    });
}

function t_rt_token()
{
    var _T = global.T;
    _T.data.old_tok = global.__supabase.rt.token;
    supabase_auth_refresh_session(function(_r)
    {
        t_res(_r, "refresh while joined");
        t_ok(global.__supabase.rt.token != "" && global.__supabase.rt.token != global.T.data.old_tok, "token passed on");
        global.T.data.got = [];
        supabase_channel_on_broadcast(global.T.ch, "after", function(_p) { t_push("got", _p); });
        t_after(800, function()
        {
            t_is(supabase_channel_get_state(global.T.ch), "joined", "still joined after the new token");
            supabase_channel_send(global.T.ch, "after", { n: 1 }, function(_r2)
            {
                t_res(_r2, "send after the new token");
                t_wait(function() { return array_length(global.T.data.got) > 0; }, 5000, function(_ok) { t_ok(_ok, "message after the new token"); t_next(); });
            });
        });
    });
}

function t_unsubscribe()
{
    var _T = global.T;
    _T.data.closed = false;
    supabase_channel_on_status(_T.lobby, function(_s, _m) { if (_s == "CLOSED") global.T.data[$ "closed"] = true; });
    supabase_channel_unsubscribe(_T.lobby);
    t_ok(_T.data.closed, "CLOSED");
    t_ok(supabase_realtime_is_connected(), "connection stays for the other channel");
    supabase_remove_all_channels();
    t_ok(!supabase_realtime_is_connected(), "closed with the last channel");
    t_is(array_length(supabase_realtime_get_channels()), 0, "no channels");
    t_ok(!supabase_channel_subscribe(_T.ch), "removed channel can't subscribe");
    t_next();
}

// ---- the rest

function t_oauth()
{
    var _url = supabase_auth_oauth_url("github", "http://localhost:54400/callback", "read:user");
    t_ok(string_pos(TEST_URL + "/auth/v1/authorize?provider=github&redirect_to=http%3A%2F%2Flocalhost%3A54400%2Fcallback", _url) == 1, "authorize address: " + _url);
    t_ok(string_pos("&code_challenge_method=s256", _url) > 0 && string_pos("&scopes=read%3Auser", _url) > 0, "challenge and scopes");
    var _p = string_pos("code_challenge=", _url);
    var _challenge = string_copy(_url, _p + 15, 43);
    t_is(_challenge, supabase_pkce_challenge(__supabase_pkce_peek()), "challenge of the kept verifier");
    t_ok(file_exists("supabase_pkce.txt"), "verifier kept in a file (for the web)");
    // the provider isn't set up on the local project: the server says so
    t_http(_url, function(_status, _text)
    {
        t_is(_status, 400, "provider not turned on");
        if (os_browser != browser_not_a_browser || !(os_type == os_windows || os_type == os_macosx || os_type == os_linux))
        {
            supabase_auth_exchange_code("fake-code-123", function(_r) { t_ok(!_r.ok, "fake code refused by the server"); t_ok(__supabase_pkce_peek() == "", "verifier used up"); t_next(); });
            return;
        }
        // desktop: the browser's way back, caught on localhost (no browser is opened here: the test plays the browser)
        __supabase_oauth_listen(global.__supabase, 54400, function(_r)
        {
            global.T.data.done = true;
            t_ok(!_r.ok, "fake code refused by the server");
            t_ok(_r.code != "" || _r.status >= 400, "server's answer: " + string(_r.status) + " " + _r.code + " " + _r.message);
            t_ok(__supabase_pkce_peek() == "", "verifier used up");
            t_ok(global.__supabase.oauth == undefined, "local server closed");
        }, 60);
        t_http("http://localhost:54400/favicon.ico", function(_s0, _t0)
        {
            t_ok(global.__supabase.oauth != undefined, "a stray request doesn't end the wait");
            t_http("http://localhost:54400/callback?code=fake-code-123&state=x", function(_s1, _t1)
            {
                t_is(_s1, 200, "the page for the browser");
                t_ok(string_pos("Signed in", _t1) > 0, "page text");
                t_wait(function() { return global.T.data[$ "done"] == true; }, 10000, function(_ok)
                {
                    t_ok(_ok, "callback came");
                    // an error from the provider
                    supabase_auth_oauth_url("github", "http://localhost:54400/callback");
                    __supabase_oauth_listen(global.__supabase, 54400, function(_r) { global.T.data.err = _r.message; }, 60);
                    t_http("http://localhost:54400/callback?error=access_denied&error_description=The+player+said+no", function(_s2, _t2)
                    {
                        t_ok(string_pos("didn't work", _t2) > 0, "error page");
                        t_is(global.T.data[$ "err"], "The player said no", "provider's reason");
                        t_ok(!supabase_auth_sign_in_with_oauth("github", function(_r) { }, { port: 80 }), "port below 1024 refused");
                        t_ok(!file_exists("supabase_pkce.txt"), "no verifier left behind");
                        t_next();
                    });
                });
            });
        });
    });
}

function t_functions()
{
    // no Edge Functions run on the local test project: the call must come back with an error, not hang
    t_ok(!supabase_functions_invoke("bad name!", {}, undefined), "bad function name");
    supabase_functions_invoke("hello", { name: "Ana" }, function(_r)
    {
        t_ok(!_r.ok, "no function: error " + string(_r.status));
        t_ok(_r.status >= 400 || _r.error == SupabaseError.Network, "an HTTP error");
        t_next();
    });
}

function t_signout()
{
    var _T = global.T;
    _T.events = [];
    _T.old_refresh = supabase_auth_get_session().refresh_token;
    supabase_auth_sign_out(function(_r)
    {
        t_res(_r, "sign out (global)");
        t_ok(!supabase_auth_is_signed_in(), "signed out");
        t_ok(t_saw("SIGNED_OUT"), "SIGNED_OUT");
        t_ok(!file_exists("gmsupabase_test_session.json"), "saved session removed");
        supabase_auth_sign_out(function(_r2) { t_res(_r2, "sign out twice is fine"); t_next(); });
    }, "global");
}

function t_revoked()
{
    supabase_auth_set_session("", global.T.old_refresh, function(_r)
    {
        t_ok(!_r.ok, "a signed-out refresh token can't come back");
        t_ok(!supabase_auth_is_signed_in(), "still nobody");
        supabase_auth_sign_in_with_password(global.T.email, global.T.password, function(_r2)
        {
            t_res(_r2, "sign in with the changed password");
            var _rt = supabase_auth_get_session().refresh_token;
            supabase_shutdown();
            if (file_exists("gmsupabase_test_session.json")) file_delete("gmsupabase_test_session.json");
            var _o = t_options();
            _o.save_session = false;
            supabase_init(TEST_URL, global.T.key, _o);
            supabase_auth_set_session("", _rt, function(_r3)
            {
                t_res(_r3, "set_session with tokens from elsewhere");
                t_is(supabase_auth_get_user_id(), global.T.uid2, "that player");
                t_ok(!file_exists("gmsupabase_test_session.json"), "save_session false: no file");
                t_next();
            });
        });
    });
}

function t_dead()
{
    supabase_shutdown();
    var _o = t_options();
    _o.timeout_seconds = 4;
    _o.save_session = false;
    _o.reconnect_seconds = [1];
    supabase_init(TEST_DEAD, global.T.key, _o);
    global.T.data.t0 = current_time;
    supabase_from("scores").select().run(function(_r)
    {
        t_ok(!_r.ok, "no server: not ok");
        t_ok(_r.error == SupabaseError.Network || _r.error == SupabaseError.Timeout, "network or timeout: " + string(_r.error) + " " + _r.message);
        t_ok(current_time - global.T.data.t0 < 9000, "within the time limit");
        var _ch = supabase_channel("dead");
        global.T.data.st = [];
        supabase_channel_subscribe(_ch, function(_s, _m) { t_push("st", _s); });
        t_after(6000, function()
        {
            t_ok(!supabase_realtime_is_connected(), "no WebSocket to nowhere");
            t_ok(global.__supabase.rt.tries >= 1, "tried again: " + string(global.__supabase.rt.tries));
            t_ok(!array_contains(global.T.data.st, "SUBSCRIBED"), "never subscribed");
            t_next();
        });
    });
}

function t_shutdown()
{
    supabase_shutdown();
    supabase_init(TEST_URL, global.T.key, t_options());
    global.T.data.called = false;
    supabase_from("scores").select().limit(1).run(function(_r) { global.T.data.called = true; });
    supabase_rpc("add_numbers", { a: 1, b: 1 }, function(_r) { global.T.data.called = true; });
    var _ch = supabase_channel("bye");
    supabase_channel_subscribe(_ch, function(_s, _m) { if (_s == "SUBSCRIBED") global.T.data.called = true; });
    supabase_shutdown();
    t_ok(!supabase_is_ready(), "shut down");
    t_ok(!instance_exists(obj_supabase), "helper object gone");
    t_after(3000, function()
    {
        t_ok(!global.T.data.called, "no callback after shutdown");
        // and once more: init and shutdown in a row, many times
        for (var _i = 0; _i < 20; _i++) { supabase_init(TEST_URL, global.T.key, t_options()); supabase_shutdown(); }
        t_ok(!supabase_is_ready(), "init/shutdown 20 times");
        t_next();
    });
}
