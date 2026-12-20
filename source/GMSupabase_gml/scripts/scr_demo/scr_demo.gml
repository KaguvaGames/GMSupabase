// The demo: a small online game screen on GMSupabase.
// Put your project's address and publishable key in DEMO_URL / DEMO_KEY, or in the included file gmsupabase_demo.txt
// ("url" on the first line, the key on the second). The tables, rules and buckets it needs are in
// test_server/supabase/migrations: run that SQL in your project (SQL editor) first.
#macro DEMO_URL "http://127.0.0.1:54321"
#macro DEMO_KEY ""

#macro DEMO_BACK #E8EEF3
#macro DEMO_CARD #FFFFFF
#macro DEMO_INK #1C2833
#macro DEMO_SOFT #5D6D7E
#macro DEMO_GREEN #1E8E5A
#macro DEMO_TEAL #127C8A
#macro DEMO_RED #B03A2E
#macro DEMO_GREY #46566A

/// A switch from the command line (-name), the page's address (?name=1), an environment variable (GMSUPABASE_NAME=1) or the
/// included file demo_switches.txt ("name=1")
function demo_switch(_name)
{
    if (ui_has_switch(_name)) return true;
    if (environment_get_variable("GMSUPABASE_" + string_upper(_name)) == "1") return true;
    if (!file_exists("demo_switches.txt")) return false;
    var _f = file_text_open_read("demo_switches.txt"), _t = file_text_read_string(_f);
    file_text_close(_f);
    return string_pos(_name + "=1", _t) > 0;
}

function demo_create()
{
    if (demo_switch("autotest")) { room_goto(rm_test); return; }
    var _url = DEMO_URL, _key = DEMO_KEY;
    if (file_exists("gmsupabase_demo.txt"))
    {
        var _f = file_text_open_read("gmsupabase_demo.txt");
        _url = string_trim(file_text_read_string(_f)); file_text_readln(_f);
        _key = string_trim(file_text_read_string(_f));
        file_text_close(_f);
    }
    if (_key == "") _key = test_key();
    nick = "Player " + string(irandom_range(100, 999));
    lines = [];
    board = [];
    waves = [];
    online = 0;
    online_names = "";
    saved_url = "";
    busy = "";
    shots = demo_switch("shots");
    shot_i = 0;
    shot_at = current_time + 2500;
    ready = supabase_init(_url, _key);
    if (!ready) { demo_say("Not connected: " + supabase_get_last_error()); return; }
    demo_say("Connected to " + _url);
    supabase_auth_on_change(function(_event, _session)
    {
        if (_event == "SIGNED_IN" || _event == "INITIAL_SESSION" && _session != undefined) demo_say(_event == "SIGNED_IN" ? "Signed in" : "Welcome back (saved session)");
        if (_event == "SIGNED_OUT") demo_say("Signed out");
        demo_join();
    });
    // HTML5: back from an OAuth provider's page?
    if (os_browser != browser_not_a_browser) supabase_auth_handle_redirect(function(_r) { demo_say(_r.ok ? "Signed in with OAuth" : "OAuth: " + _r.message); });
    // the leaderboard, updated live by database changes
    var _db = supabase_channel("demo-scores");
    supabase_channel_on_postgres_changes(_db, "*", "public", "scores", "", function(_c) { demo_load_board(); });
    supabase_channel_subscribe(_db);
    demo_load_board();
}

/// The lobby channel: waves (broadcast) and who is here (presence). Joined again with the player's new token after a sign-in
function demo_join()
{
    var _o = new SupabaseChannelOptions();
    _o.receive_own = true;
    var _ch = supabase_channel("demo-lobby", _o);
    if (_ch.state == "closed" && !_ch.wanted)
    {
        supabase_channel_on_broadcast(_ch, "wave", function(_p)
        {
            array_insert(obj_demo.waves, 0, string(_p[$ "from"] ?? "?") + " waves " + (_p[$ "emoji"] ?? "o/"));
            if (array_length(obj_demo.waves) > 5) array_resize(obj_demo.waves, 5);
        });
        supabase_channel_on_presence(_ch, function(_e, _d)
        {
            if (_e != "sync") return;
            var _keys = variable_struct_get_names(_d), _names = "";
            for (var _i = 0; _i < array_length(_keys); _i++)
            {
                var _m = _d[$ _keys[_i]];
                if (is_array(_m) && array_length(_m) > 0) _names += (_names == "" ? "" : ", ") + string(_m[0][$ "nick"] ?? "?");
            }
            obj_demo.online = array_length(_keys);
            obj_demo.online_names = _names;
        });
        supabase_channel_on_status(_ch, function(_s, _m) { if (_s != "SUBSCRIBED") demo_say("Lobby: " + _s + " " + _m); });
        supabase_channel_subscribe(_ch);
    }
    supabase_channel_track(_ch, { nick: nick });
}

function demo_say(_text)
{
    array_insert(lines, 0, _text);
    if (array_length(lines) > 6) array_resize(lines, 6);
    show_debug_message("[GMSupabase demo] " + _text);
}

function demo_load_board()
{
    supabase_from("scores").select("name,points").order("points", false).limit(6).run(function(_r)
    {
        if (_r.ok) obj_demo.board = _r.data;
        else demo_say("Leaderboard: " + _r.message);
    });
}

function demo_step() { }

function demo_draw()
{
    var _ui = ui_begin(DEMO_BACK);
    var _u = _ui.u, _w = _ui.w, _h = _ui.h, _pad = _u * 0.8;
    var _wide = _w > _h * 1.1;
    var _col = _wide ? (_w - _pad * 3) / 2 : _w - _pad * 2;
    // header
    ui_text(_pad, _pad * 0.6, "GMSupabase demo", _u * 1.4, DEMO_INK);
    var _who = "Nobody signed in";
    if (supabase_auth_is_signed_in())
    {
        var _ses = supabase_auth_get_session();
        _who = supabase_auth_is_anonymous() ? nick + " (guest " + string_copy(supabase_auth_get_user_id(), 1, 8) + ")" : string(_ses.user[$ "email"] ?? supabase_auth_get_user_id());
    }
    ui_text(_pad, _pad * 0.6 + _u * 1.9, _who + (supabase_realtime_is_connected() ? "   |   live" : "   |   offline"), _u * 0.75, DEMO_SOFT);
    var _x = _pad, _y = _pad + _u * 3.3, _bh = _u * 2.1, _gap = _u * 0.5;
    // left column: buttons
    var _bw = (_col - _gap) / 2;
    if (!ready) { ui_text(_x, _y, supabase_get_last_error(), _u, DEMO_RED, _col); return; }
    if (!supabase_auth_is_signed_in())
    {
        if (ui_button(_x, _y, _bw, _bh, "Play as guest", DEMO_GREEN) || demo_shot_press(0)) supabase_auth_sign_in_anonymously(function(_r) { if (!_r.ok) demo_say("Guest: " + _r.message); }, { nick: obj_demo.nick });
        if (ui_button(_x + _bw + _gap, _y, _bw, _bh, "E-mail account", DEMO_TEAL)) demo_email();
        _y += _bh + _gap;
        if (ui_button(_x, _y, _col, _bh, "Sign in with GitHub (OAuth)", DEMO_GREY))
            if (!supabase_auth_sign_in_with_oauth("github", function(_r) { demo_say(_r.ok ? "Signed in with GitHub" : "OAuth: " + _r.message); })) demo_say("OAuth: " + supabase_get_last_error());
    }
    else
    {
        if (ui_button(_x, _y, _bw, _bh, "Add a score", DEMO_GREEN) || demo_shot_press(1))
            supabase_from("scores").insert({ name: obj_demo.nick, points: irandom_range(10, 999) }).run(function(_r) { demo_say(_r.ok ? "Score added" : "Score: " + _r.message); });
        if (ui_button(_x + _bw + _gap, _y, _bw, _bh, "Wave to all", DEMO_TEAL) || demo_shot_press(2))
            supabase_channel_send(supabase_channel("demo-lobby"), "wave", { from: obj_demo.nick, emoji: choose("o/", "\\o", "\\o/") });
        _y += _bh + _gap;
        if (ui_button(_x, _y, _bw, _bh, "Save to cloud", DEMO_GREY) || demo_shot_press(3)) demo_cloud_save();
        if (ui_button(_x + _bw + _gap, _y, _bw, _bh, "Load from cloud", DEMO_GREY) || demo_shot_press(4))
            supabase_storage_download_text("player-files", supabase_auth_get_user_id() + "/save.json", function(_r) { demo_say(_r.ok ? "Loaded: " + _r.text : "Load: " + _r.message); });
        _y += _bh + _gap;
        if (ui_button(_x, _y, _col, _bh, "Sign out", DEMO_RED)) supabase_auth_sign_out();
    }
    _y += _bh + _gap * 2;
    // messages
    for (var _i = 0; _i < array_length(lines); _i++) { _y += ui_text(_x, _y, lines[_i], _u * 0.72, _i == 0 ? DEMO_INK : DEMO_SOFT, _col, fa_left, 2); }
    // right column (or below): leaderboard, lobby
    var _rx = _wide ? _pad * 2 + _col : _pad, _ry = _wide ? _pad + _u * 3.3 : _y + _gap;
    var _card = _u * 1.1 * (array_length(board) + 2) + _u;
    draw_set_color(DEMO_CARD); draw_roundrect_ext(_rx, _ry, _rx + _col, _ry + _card, 14, 14, false);
    ui_text(_rx + _u * 0.6, _ry + _u * 0.4, "Leaderboard (live)", _u * 0.9, DEMO_INK);
    for (var _i = 0; _i < array_length(board); _i++)
    {
        var _row = board[_i], _ly = _ry + _u * 1.7 + _i * _u * 1.1;
        ui_text(_rx + _u * 0.6, _ly, string(_i + 1) + ".  " + string(_row[$ "name"]), _u * 0.75, DEMO_INK);
        ui_text(_rx + _col - _u * 0.6, _ly, string(_row[$ "points"]), _u * 0.75, DEMO_GREEN, -1, fa_right);
    }
    _ry += _card + _gap;
    var _card2 = _u * 1.0 * (array_length(waves) + 3) + _u * 0.5;
    draw_set_color(DEMO_CARD); draw_roundrect_ext(_rx, _ry, _rx + _col, _ry + _card2, 14, 14, false);
    ui_text(_rx + _u * 0.6, _ry + _u * 0.4, "Lobby: " + string(online) + " online", _u * 0.9, DEMO_INK);
    ui_text(_rx + _u * 0.6, _ry + _u * 1.6, online_names == "" ? "(join by signing in)" : online_names, _u * 0.65, DEMO_SOFT, _col - _u * 1.2, fa_left, 1);
    for (var _i = 0; _i < array_length(waves); _i++) ui_text(_rx + _u * 0.6, _ry + _u * 2.7 + _i * _u, waves[_i], _u * 0.7, DEMO_TEAL);
    demo_shots_tick();
}

function demo_email()
{
    // a made-up e-mail for the demo, kept in a file; a real game asks the player (get_string_async)
    var _f = "gmsupabase_demo_account.txt", _email, _pw;
    if (file_exists(_f)) { var _h = file_text_open_read(_f); _email = file_text_read_string(_h); file_text_readln(_h); _pw = file_text_read_string(_h); file_text_close(_h); }
    else
    {
        _email = "demo-" + string(irandom_range(100000, 999999)) + "@example.com";
        _pw = "demo-" + md5_string_utf8(string(get_timer()) + string(irandom(1000000)));
        var _h2 = file_text_open_write(_f); file_text_write_string(_h2, _email); file_text_writeln(_h2); file_text_write_string(_h2, _pw); file_text_close(_h2);
    }
    var _ctx = { email: _email, pw: _pw };
    supabase_auth_sign_in_with_password(_email, _pw, method(_ctx, function(_r)
    {
        if (_r.ok) return;
        if (_r.code != "invalid_credentials") { demo_say("E-mail: " + _r.message); return; }
        supabase_auth_sign_up(email, pw, function(_r2) { demo_say(_r2.ok ? (_r2.session == undefined ? "Check your e-mail to confirm" : "Account made") : "Sign-up: " + _r2.message); });
    }));
}

function demo_cloud_save()
{
    var _path = supabase_auth_get_user_id() + "/save.json";
    var _save = supabase_json_stringify({ nick: nick, saved: date_datetime_string(date_current_datetime()) });
    supabase_storage_upload("player-files", _path, _save, function(_r)
    {
        if (!_r.ok) { demo_say("Save: " + _r.message); return; }
        demo_say("Saved to the cloud");
        supabase_storage_create_signed_url("player-files", supabase_auth_get_user_id() + "/save.json", 600, function(_r2) { if (_r2.ok) demo_say("Link for 10 min: " + string_copy(_r2.url, 1, 60) + "..."); });
    }, { upsert: true, content_type: "application/json" });
}

// ---- pictures for the README (-shots): presses the buttons by itself and saves the screen

function demo_shot_press(_n) { return shots && shot_i == _n && current_time >= shot_at; }
function demo_shots_tick()
{
    if (!shots || current_time < shot_at) return;
    // a press happened this frame (in demo_draw): wait, then take a picture
    shot_at = current_time + 2500;
    if (shot_i >= 1) screen_save("gmsupabase_shot_" + string(shot_i) + ".png");
    shot_i++;
    if (shot_i > 5) { screen_save("gmsupabase_shot_end.png"); game_end(); }
}
