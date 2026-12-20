// GMSupabase: Realtime. Channels over one WebSocket (GameMaker's own network_socket_ws / wss, also in browsers):
// broadcast messages between players, presence (who is here), and database changes as they happen.
// The connection opens with the first subscribe, beats every 25 s, comes back by itself after a loss and joins its channels again.
//
//     var _ch = supabase_channel("room-1");
//     supabase_channel_on_broadcast(_ch, "move", function(_payload) { ... });
//     supabase_channel_subscribe(_ch);
//     supabase_channel_send(_ch, "move", { x: 10, y: 20 });

/// Settings of a channel, for supabase_channel
function SupabaseChannelOptions() constructor
{
    receive_own = false;          // broadcast: also get the messages this game sends
    ack = false;                  // broadcast: the server confirms each message (supabase_channel_send's callback waits for it)
    presence_key = "";            // presence: the key of this game's entry, "" for one the server makes
    private = false;              // only players allowed by the project's Realtime rules (realtime.messages policies) may join
}

// ---- channels

/// A channel. Nothing happens until supabase_channel_subscribe. Asking twice for the same name gives the same channel
/// @param {String} _name  such as "room-1"
/// @param {Struct.SupabaseChannelOptions} _options
/// @returns {Struct} the channel, or undefined: see supabase_get_last_error
function supabase_channel(_name, _options = undefined)
{
    var _s = global.__supabase;
    if (_s == undefined) { __supabase_fail("call supabase_init first"); return undefined; }
    if (!__supabase_plain(_name, 1, 200, ":.")) { __supabase_fail("a channel name has letters, digits and - _ : . only"); return undefined; }
    if (_options == undefined) _options = new SupabaseChannelOptions();
    if (!is_struct(_options)) { __supabase_fail("the options must be a SupabaseChannelOptions"); return undefined; }
    var _topic = "realtime:" + _name;
    for (var _i = 0; _i < array_length(_s.rt.channels); _i++) if (_s.rt.channels[_i].topic == _topic) return _s.rt.channels[_i];
    var _ch = {
        name: _name, topic: _topic, state: "closed", wanted: false, join_ref: "", options: _options,
        broadcast: [], changes: [], presence_cbs: [], status_cbs: [], presence: {}, tracked: undefined,
        waiting: [], joined_at: 0, join_sent: 0, tries: 0, again_at: 0, __gone: false
    };
    array_push(_s.rt.channels, _ch);
    return _ch;
}

/// _callback(payload, event) for broadcast messages with this event name ("*" for all)
/// @returns {Bool}
function supabase_channel_on_broadcast(_channel, _event, _callback)
{
    if (!__supabase_ch_ok(_channel)) return false;
    if (!is_string(_event) || _event == "" || string_length(_event) > 200) return __supabase_fail("the event needs a name, or \"*\"");
    if (!is_callable(_callback)) return __supabase_fail("the callback must be a function");
    array_push(_channel.broadcast, { event: _event, callback: _callback });
    return true;
}

/// _callback(change) for database changes. change: { type ("INSERT", "UPDATE", "DELETE"), schema, table, record (the new row),
/// old_record (UPDATE with replica identity full, DELETE), commit_timestamp }. Only rows the player may read come (Row Level Security).
/// Add the table to the supabase_realtime publication first. Set it up before supabase_channel_subscribe
/// @param {Struct} _channel
/// @param {String} _event   "INSERT", "UPDATE", "DELETE" or "*"
/// @param {String} _schema  usually "public"
/// @param {String} _table   "" for every table of the schema
/// @param {String} _filter  "" or one filter such as "level=eq.forest", "id=in.(1,2,3)"
/// @param {Function} _callback
/// @returns {Bool}
function supabase_channel_on_postgres_changes(_channel, _event, _schema, _table, _filter, _callback)
{
    if (!__supabase_ch_ok(_channel)) return false;
    if (!array_contains(["INSERT", "UPDATE", "DELETE", "*"], _event)) return __supabase_fail("event must be INSERT, UPDATE, DELETE or *");
    if (!__supabase_plain(_schema, 1, 63)) return __supabase_fail("not a schema name");
    if (_table != "" && !__supabase_plain(_table, 1, 63)) return __supabase_fail("not a table name");
    if (!is_string(_filter) || string_length(_filter) > 1024) return __supabase_fail("the filter must be text");
    if (!is_callable(_callback)) return __supabase_fail("the callback must be a function");
    if (_channel.state != "closed") return __supabase_fail("add database changes before supabase_channel_subscribe");
    array_push(_channel.changes, { event: _event, schema: _schema, table: _table, filter: _filter, callback: _callback, id: -1 });
    return true;
}

/// _callback(event, data) for presence: "sync" (data = everybody: a struct of key -> array of states), "join" and "leave"
/// (data = { key, states } of who came or went)
/// @returns {Bool}
function supabase_channel_on_presence(_channel, _callback)
{
    if (!__supabase_ch_ok(_channel)) return false;
    if (!is_callable(_callback)) return __supabase_fail("the callback must be a function");
    array_push(_channel.presence_cbs, _callback);
    return true;
}

/// _callback(status, message): "SUBSCRIBED", "CHANNEL_ERROR" (message says why), "TIMED_OUT", "CLOSED". It comes again after
/// every lost connection and join
/// @returns {Bool}
function supabase_channel_on_status(_channel, _callback)
{
    if (!__supabase_ch_ok(_channel)) return false;
    if (!is_callable(_callback)) return __supabase_fail("the callback must be a function");
    array_push(_channel.status_cbs, _callback);
    return true;
}

/// Joins the channel (and opens the connection when needed)
/// @param {Struct} _channel
/// @param {Function} _callback  or undefined: _callback(status, message), like supabase_channel_on_status
/// @returns {Bool}
function supabase_channel_subscribe(_channel, _callback = undefined)
{
    var _s = global.__supabase;
    if (!__supabase_ch_ok(_channel)) return false;
    if (_callback != undefined)
    {
        if (!is_callable(_callback)) return __supabase_fail("the callback must be a function");
        array_push(_channel.status_cbs, _callback);
    }
    if (_channel.wanted) return true;
    _channel.wanted = true;
    _channel.tries = 0;
    __supabase_rt_want(_s);
    if (_s.rt.state == "open") __supabase_ch_join(_s, _channel);
    return true;
}

/// Leaves the channel and forgets it. Its callbacks stop
/// @returns {Bool}
function supabase_channel_unsubscribe(_channel)
{
    var _s = global.__supabase;
    if (!__supabase_ch_ok(_channel)) return false;
    if (_s.rt.state == "open" && (_channel.state == "joined" || _channel.state == "joining")) __supabase_rt_push(_s, _channel.topic, "phx_leave", {}, _channel.join_ref);
    _channel.wanted = false;
    _channel.__gone = true;
    for (var _i = 0; _i < array_length(_s.rt.channels); _i++) if (_s.rt.channels[_i] == _channel) { array_delete(_s.rt.channels, _i, 1); break; }
    __supabase_ch_status(_channel, "CLOSED", "");
    _channel.state = "closed";
    // the last channel gone: close the connection too
    if (array_length(_s.rt.channels) == 0) __supabase_rt_close(_s, false);
    return true;
}

/// Leaves and forgets every channel, and closes the connection
function supabase_remove_all_channels()
{
    var _s = global.__supabase;
    if (_s == undefined) return;
    var _list = __supabase_copy(_s.rt.channels);
    for (var _i = 0; _i < array_length(_list); _i++) supabase_channel_unsubscribe(_list[_i]);
}

/// Sends a broadcast message to everybody in the channel. Joined: over the WebSocket. Not joined: over HTTP (no connection needed).
/// _callback(result) or undefined: with ack (or over HTTP) when the server took it, otherwise as soon as it is sent
/// @param {Struct} _channel
/// @param {String} _event
/// @param {Struct} _payload
/// @param {Function} _callback
/// @returns {Bool}
function supabase_channel_send(_channel, _event, _payload, _callback = undefined)
{
    var _s = global.__supabase;
    if (!__supabase_ch_ok(_channel)) return false;
    if (!is_string(_event) || _event == "" || string_length(_event) > 200) return __supabase_fail("the event needs a name");
    if (!is_struct(_payload)) return __supabase_fail("the payload must be a struct");
    if (_callback != undefined && !is_callable(_callback)) return __supabase_fail("the callback must be a function");
    var _msg = { type: "broadcast", event: _event, payload: _payload };
    if (_channel.state == "joined" && _s.rt.state == "open")
    {
        var _ref = __supabase_rt_push(_s, _channel.topic, "broadcast", _msg, _channel.join_ref);
        if (_callback == undefined) return true;
        if (_channel.options.ack) array_push(_s.rt.pending, { ref: _ref, callback: _callback, until: __supabase_now() + _s.patience });
        else { var _res = new SupabaseResult(); _res.ok = true; _callback(_res); }
        return true;
    }
    var _body = { messages: [{ topic: _channel.name, event: _event, payload: _payload, private: _channel.options.private }] };
    return __supabase_request({ method: "POST", path: "/realtime/v1/api/broadcast", body: supabase_json_stringify(_body), callback: _callback });
}

/// Presence: tells the channel this game is here, with a state of your choice ({ name: "Ana", hero: 2 }). Track again to change it.
/// It is sent as soon as the channel is joined, and again after a lost connection
/// @returns {Bool}
function supabase_channel_track(_channel, _state)
{
    var _s = global.__supabase;
    if (!__supabase_ch_ok(_channel)) return false;
    if (!is_struct(_state)) return __supabase_fail("the state must be a struct");
    _channel.tracked = _state;
    if (_channel.state == "joined" && _s.rt.state == "open") __supabase_rt_push(_s, _channel.topic, "presence", { type: "presence", event: "track", payload: _state }, _channel.join_ref);
    return true;
}

/// Presence: this game leaves the list (the channel stays joined)
/// @returns {Bool}
function supabase_channel_untrack(_channel)
{
    var _s = global.__supabase;
    if (!__supabase_ch_ok(_channel)) return false;
    _channel.tracked = undefined;
    if (_channel.state == "joined" && _s.rt.state == "open") __supabase_rt_push(_s, _channel.topic, "presence", { type: "presence", event: "untrack" }, _channel.join_ref);
    return true;
}

/// Presence: everybody in the channel now, a struct of key -> array of states. Don't change it
/// @returns {Struct}
function supabase_channel_get_presence(_channel) { return __supabase_ch_ok(_channel) ? _channel.presence : {}; }

/// "closed", "joining", "joined" or "errored"
/// @returns {String}
function supabase_channel_get_state(_channel) { return is_struct(_channel) ? _channel.state : "closed"; }

/// True while the WebSocket is open
/// @returns {Bool}
function supabase_realtime_is_connected() { return global.__supabase != undefined && global.__supabase.rt.state == "open"; }

/// The channels made with supabase_channel and not removed
/// @returns {Array}
function supabase_realtime_get_channels() { return global.__supabase == undefined ? [] : __supabase_copy(global.__supabase.rt.channels); }

/// Closes the WebSocket now. Channels stay; it opens again with the next supabase_channel_subscribe or supabase_realtime_connect
function supabase_realtime_disconnect()
{
    var _s = global.__supabase;
    if (_s == undefined) return;
    __supabase_rt_close(_s, false);
}

/// Opens the WebSocket again after supabase_realtime_disconnect, and joins the channels that were subscribed
function supabase_realtime_connect()
{
    var _s = global.__supabase;
    if (_s == undefined) return;
    var _any = false;
    for (var _i = 0; _i < array_length(_s.rt.channels); _i++) if (_s.rt.channels[_i].wanted) _any = true;
    if (_any) __supabase_rt_want(_s);
}

// ---- inside

function __supabase_ch_ok(_ch)
{
    if (global.__supabase == undefined) return __supabase_fail("call supabase_init first");
    if (!is_struct(_ch) || !variable_struct_exists(_ch, "topic")) return __supabase_fail("not a channel from supabase_channel");
    if (_ch.__gone) return __supabase_fail("this channel was unsubscribed: make a new one");
    return true;
}

function __supabase_rt_token(_s)
{
    if (_s.session != undefined) return _s.session.access_token;
    if (string_pos("eyJ", _s.key) == 1) return _s.key;
    return "";
}

/// Opens the connection if it isn't open or opening
function __supabase_rt_want(_s)
{
    var _rt = _s.rt;
    _rt.wanted = true;
    if (_rt.state == "open" || _rt.state == "opening") return;
    if (_rt.again_at > __supabase_now()) return;   // waiting before the next try
    __supabase_rt_open(_s);
}

function __supabase_rt_open(_s)
{
    var _rt = _s.rt;
    var _secure = string_pos("https://", _s.url) == 1;
    var _base = (_secure ? "wss://" : "ws://") + string_delete(_s.url, 1, _secure ? 8 : 7);
    var _host_port = string_delete(_s.url, 1, _secure ? 8 : 7);
    var _slash = string_pos("/", _host_port);
    if (_slash > 0) _host_port = string_copy(_host_port, 1, _slash - 1);
    var _colon = string_pos(":", _host_port);
    var _port = _colon > 0 ? real(string_digits(string_delete(_host_port, 1, _colon))) : (_secure ? 443 : 80);
    var _url = _base + "/realtime/v1/websocket?apikey=" + __supabase_url_encode(_s.key) + "&vsn=1.0.0";
    _rt.socket = network_create_socket(_secure ? network_socket_wss : network_socket_ws);
    if (_rt.socket < 0)
    {
        __supabase_log("Realtime: no socket");
        __supabase_rt_lost(_s, "can't make a WebSocket");
        return;
    }
    _rt.state = "opening";
    _rt.opened_at = __supabase_now();
    __supabase_keep_object();
    __supabase_log("Realtime: connecting to " + _base + "/realtime/v1/websocket");
    network_connect_raw_async(_rt.socket, _url, _port);
}

/// Closes the socket. _again: try again later (a lost connection) or not (asked for)
function __supabase_rt_close(_s, _again)
{
    var _rt = _s.rt;
    if (_rt.socket >= 0) network_destroy(_rt.socket);
    _rt.socket = -1;
    var _was = _rt.state;
    _rt.state = "closed";
    _rt.beat_ref = "";
    // waiting sends get their answer now
    var _p = _rt.pending;
    _rt.pending = [];
    for (var _i = 0; _i < array_length(_p); _i++)
    {
        var _res = new SupabaseResult();
        _res.error = SupabaseError.Network;
        _res.message = "the connection closed";
        _p[_i].callback(_res);
        if (global.__supabase != _s) return;
    }
    if (!_again) _rt.wanted = false;
    var _list = __supabase_copy(_rt.channels);
    for (var _i = 0; _i < array_length(_list); _i++)
    {
        var _ch = _list[_i];
        if (_ch.state == "joined" || _ch.state == "joining")
        {
            _ch.state = _again ? "errored" : "closed";
            __supabase_ch_status(_ch, _again ? "CHANNEL_ERROR" : "CLOSED", _again ? "the connection was lost" : "");
            if (global.__supabase != _s) return;
        }
    }
}

function __supabase_rt_lost(_s, _why)
{
    var _rt = _s.rt;
    __supabase_log("Realtime: " + _why);
    __supabase_rt_close(_s, true);
    if (global.__supabase != _s) return;
    var _waits = _s.options.reconnect_seconds;
    var _wait = (is_array(_waits) && array_length(_waits) > 0) ? _waits[min(_rt.tries, array_length(_waits) - 1)] : 5;
    _rt.tries++;
    _rt.again_at = __supabase_now() + _wait;
    _rt.wanted = true;
}

function __supabase_rt_next_ref(_s)
{
    _s.rt.ref++;
    return string(_s.rt.ref);
}

/// Sends one message; returns its ref
function __supabase_rt_push(_s, _topic, _event, _payload, _join_ref)
{
    var _rt = _s.rt;
    var _ref = __supabase_rt_next_ref(_s);
    if (_rt.state != "open") return _ref;
    var _msg = { topic: _topic, event: _event, payload: _payload, ref: _ref };
    if (_join_ref != "") _msg.join_ref = _join_ref;
    var _text = supabase_json_stringify(_msg);
    if (_event == "phx_join") _text = string_replace(_text, "\"self__gms\":", "\"self\":");
    __supabase_log("Realtime > " + (string_length(_text) > 300 ? string_copy(_text, 1, 300) + "..." : _text));
    var _n = string_byte_length(_text);
    var _b = buffer_create(_n + 1, buffer_fixed, 1);
    buffer_write(_b, buffer_text, _text);
    network_send_raw(_rt.socket, _b, _n, network_send_text);
    buffer_delete(_b);
    return _ref;
}

function __supabase_ch_join(_s, _ch)
{
    // "self" is a GML word, and on HTML5 a struct field of that name is lost: the JSON text gets it renamed in __supabase_rt_push
    var _bc = { ack: _ch.options.ack == true, self__gms: _ch.options.receive_own == true };
    var _config = {
        broadcast: _bc,
        presence: { key: _ch.options.presence_key, enabled: true },
        postgres_changes: [],
        private: _ch.options.private == true
    };
    for (var _i = 0; _i < array_length(_ch.changes); _i++)
    {
        var _c = _ch.changes[_i];
        var _one = { event: _c.event, schema: _c.schema };
        if (_c.table != "") _one.table = _c.table;
        if (_c.filter != "") _one.filter = _c.filter;
        array_push(_config.postgres_changes, _one);
        _c.id = -1;
    }
    var _payload = { config: _config };
    var _token = __supabase_rt_token(_s);
    if (_token != "") _payload.access_token = _token;
    _ch.join_ref = __supabase_rt_next_ref(_s);
    _s.rt.ref--;   // the join's ref is the join_ref itself
    _ch.state = "joining";
    _ch.join_sent = __supabase_now();
    _ch.presence = {};
    __supabase_rt_push(_s, _ch.topic, "phx_join", _payload, _ch.join_ref);
}

function __supabase_ch_status(_ch, _status, _message)
{
    var _list = __supabase_copy(_ch.status_cbs);
    var _s = global.__supabase;
    for (var _i = 0; _i < array_length(_list); _i++)
    {
        _list[_i](_status, _message);
        if (global.__supabase != _s) return;
    }
}

/// After a sign-in, sign-out or new token: channels get the new token (or join again as nobody)
function __supabase_rt_token_changed(_s)
{
    var _rt = _s.rt;
    var _token = __supabase_rt_token(_s);
    if (_token == _rt.token) return;
    _rt.token = _token;
    if (_rt.state != "open") return;
    var _list = __supabase_copy(_rt.channels);
    for (var _i = 0; _i < array_length(_list); _i++)
    {
        var _ch = _list[_i];
        if (_ch.state != "joined") continue;
        if (_token != "") __supabase_rt_push(_s, _ch.topic, "access_token", { access_token: _token }, _ch.join_ref);
        else
        {
            __supabase_rt_push(_s, _ch.topic, "phx_leave", {}, _ch.join_ref);
            __supabase_ch_join(_s, _ch);
        }
    }
}

/// Ten times a second (from __supabase_tick)
function __supabase_rt_tick(_s, _now)
{
    var _rt = _s.rt;
    if (_rt.state == "closed")
    {
        if (_rt.wanted && _rt.again_at > 0 && _now >= _rt.again_at) { _rt.again_at = 0; __supabase_rt_open(_s); }
        return;
    }
    if (_rt.state == "opening")
    {
        if (_now - _rt.opened_at > _s.patience) __supabase_rt_lost(_s, "the WebSocket didn't open in time");
        return;
    }
    // heartbeat; no answer to the last one: the connection is dead
    if (_now >= _rt.beat_at)
    {
        if (_rt.beat_ref != "") { __supabase_rt_lost(_s, "no answer to the heartbeat"); return; }
        _rt.beat_ref = __supabase_rt_push(_s, "phoenix", "heartbeat", {}, "");
        _rt.beat_at = _now + max(5, _s.options.heartbeat_seconds);
    }
    // sends that wait for an ack
    for (var _i = array_length(_rt.pending) - 1; _i >= 0; _i--)
    {
        var _p = _rt.pending[_i];
        if (_now > _p.until)
        {
            array_delete(_rt.pending, _i, 1);
            var _res = new SupabaseResult();
            _res.error = SupabaseError.Timeout;
            _res.message = "the server didn't confirm in time";
            _p.callback(_res);
            if (global.__supabase != _s) return;
        }
    }
    var _list = __supabase_copy(_rt.channels);
    for (var _i = 0; _i < array_length(_list); _i++)
    {
        var _ch = _list[_i];
        if (!_ch.wanted) continue;
        if (_ch.state == "joining" && _now - _ch.join_sent > 10)
        {
            _ch.state = "errored";
            _ch.tries++;
            _ch.again_at = _now + min(30, _ch.tries * 2);
            __supabase_ch_status(_ch, "TIMED_OUT", "no answer to the join");
            if (global.__supabase != _s) return;
        }
        else if ((_ch.state == "errored" || _ch.state == "closed") && _now >= _ch.again_at) __supabase_ch_join(_s, _ch);
    }
}

/// Called by obj_supabase's Async Networking event
function __supabase_net_async()
{
    var _s = global.__supabase;
    if (_s == undefined) return;
    if (_s.oauth != undefined && __supabase_oauth_net(_s)) return;
    if (__supabase_oauth_idle_net(_s)) return;
    var _rt = _s.rt;
    if (_rt.socket < 0) return;
    var _type = async_load[? "type"], _id = async_load[? "id"];
    if (_id != _rt.socket && (async_load[? "socket"] ?? -2) != _rt.socket) return;
    if (_type == network_type_non_blocking_connect)
    {
        if (async_load[? "succeeded"])
        {
            __supabase_log("Realtime: connected");
            _rt.state = "open";
            _rt.tries = 0;
            _rt.beat_ref = "";
            _rt.beat_at = __supabase_now() + max(5, _s.options.heartbeat_seconds);
            _rt.token = __supabase_rt_token(_s);
            var _list = __supabase_copy(_rt.channels);
            for (var _i = 0; _i < array_length(_list); _i++) if (_list[_i].wanted) __supabase_ch_join(_s, _list[_i]);
        }
        else __supabase_rt_lost(_s, "the WebSocket didn't open");
        return;
    }
    if (_type == network_type_disconnect) { __supabase_rt_lost(_s, "the connection closed"); return; }
    if (_type != network_type_data) return;
    var _b = async_load[? "buffer"], _n = async_load[? "size"];
    if (_n <= 0) return;
    buffer_seek(_b, buffer_seek_start, 0);
    var _text = buffer_read(_b, buffer_text);
    if (string_byte_length(_text) > _n) _text = string_copy(_text, 1, _n);
    var _msg = undefined;
    try { _msg = json_parse(_text); } catch (_e) { _msg = undefined; }
    if (!is_struct(_msg)) { __supabase_log("Realtime: a message that is not JSON"); return; }
    __supabase_log("Realtime < " + (string_length(_text) > 300 ? string_copy(_text, 1, 300) + "..." : _text));
    __supabase_rt_message(_s, _msg);
}

function __supabase_rt_message(_s, _msg)
{
    var _rt = _s.rt;
    var _topic = _msg[$ "topic"] ?? "", _event = _msg[$ "event"] ?? "", _payload = _msg[$ "payload"], _ref = _msg[$ "ref"];
    if (!is_struct(_payload)) _payload = {};
    var _refs = is_undefined(_ref) ? "" : string(_ref);
    if (_topic == "phoenix")
    {
        if (_event == "phx_reply" && _refs == _rt.beat_ref) _rt.beat_ref = "";
        return;
    }
    // acks of sends
    if (_event == "phx_reply")
    {
        for (var _i = 0; _i < array_length(_rt.pending); _i++)
        {
            if (_rt.pending[_i].ref == _refs)
            {
                var _p = _rt.pending[_i];
                array_delete(_rt.pending, _i, 1);
                var _res = new SupabaseResult();
                _res.ok = (_payload[$ "status"] ?? "") == "ok";
                _res.data = _payload[$ "response"];
                if (!_res.ok) { _res.error = SupabaseError.Http; _res.message = __supabase_rt_reason(_payload); }
                _p.callback(_res);
                return;
            }
        }
    }
    var _ch = undefined;
    for (var _i = 0; _i < array_length(_rt.channels); _i++) if (_rt.channels[_i].topic == _topic) { _ch = _rt.channels[_i]; break; }
    if (_ch == undefined) return;
    var _jr = _msg[$ "join_ref"];
    // messages of an older join of this channel
    if (!is_undefined(_jr) && string(_jr) != _ch.join_ref && (_event == "phx_close" || _event == "phx_error" || _event == "phx_reply")) return;
    switch (_event)
    {
        case "phx_reply":
            if (_refs != _ch.join_ref || _ch.state != "joining") return;
            if ((_payload[$ "status"] ?? "") == "ok")
            {
                var _resp = _payload[$ "response"];
                var _ids = (is_struct(_resp) && is_array(_resp[$ "postgres_changes"])) ? _resp.postgres_changes : [];
                // the server answers with an id for each database binding, in the same order
                for (var _k = 0; _k < array_length(_ch.changes) && _k < array_length(_ids); _k++) if (is_struct(_ids[_k])) _ch.changes[_k].id = _ids[_k][$ "id"];
                _ch.state = "joined";
                _ch.tries = 0;
                _ch.joined_at = __supabase_now();
                if (_ch.tracked != undefined) __supabase_rt_push(_s, _ch.topic, "presence", { type: "presence", event: "track", payload: _ch.tracked }, _ch.join_ref);
                __supabase_ch_status(_ch, "SUBSCRIBED", "");
            }
            else
            {
                _ch.state = "errored";
                _ch.tries++;
                _ch.again_at = __supabase_now() + min(30, _ch.tries * 5);
                __supabase_ch_status(_ch, "CHANNEL_ERROR", __supabase_rt_reason(_payload));
            }
            break;
        case "phx_error":
        case "phx_close":
            if (_ch.state == "joined" || _ch.state == "joining")
            {
                _ch.state = "errored";
                _ch.tries++;
                _ch.again_at = __supabase_now() + min(30, _ch.tries * 2);
                __supabase_ch_status(_ch, "CHANNEL_ERROR", _event == "phx_close" ? "the server closed the channel" : "the channel had an error");
            }
            break;
        case "system":
            if ((_payload[$ "status"] ?? "") == "error") __supabase_ch_status(_ch, "CHANNEL_ERROR", _payload[$ "message"] ?? "error");
            break;
        case "broadcast":
            var _be = _payload[$ "event"] ?? "", _bp = _payload[$ "payload"];
            var _blist = __supabase_copy(_ch.broadcast);
            for (var _i = 0; _i < array_length(_blist); _i++)
            {
                if (_blist[_i].event == "*" || _blist[_i].event == _be) _blist[_i].callback(_bp, _be);
                if (global.__supabase != _s) return;
            }
            break;
        case "postgres_changes":
            var _data = _payload[$ "data"], _pids = _payload[$ "ids"];
            if (!is_struct(_data)) return;
            var _change = { type: _data[$ "type"] ?? "", schema: _data[$ "schema"] ?? "", table: _data[$ "table"] ?? "", record: _data[$ "record"], old_record: _data[$ "old_record"], commit_timestamp: _data[$ "commit_timestamp"] ?? "", errors: _data[$ "errors"] };
            var _clist = __supabase_copy(_ch.changes);
            for (var _i = 0; _i < array_length(_clist); _i++)
            {
                var _c = _clist[_i];
                if (!is_array(_pids) || !array_contains(_pids, _c.id)) continue;
                _c.callback(_change);
                if (global.__supabase != _s) return;
            }
            break;
        case "presence_state":
            _ch.presence = {};
            __supabase_presence_apply(_s, _ch, _payload, {});
            break;
        case "presence_diff":
            __supabase_presence_apply(_s, _ch, _payload[$ "joins"] ?? {}, _payload[$ "leaves"] ?? {});
            break;
    }
}

function __supabase_rt_reason(_payload)
{
    var _r = _payload[$ "response"];
    if (is_struct(_r))
    {
        var _why = _r[$ "reason"] ?? _r[$ "error"] ?? _r[$ "message"];
        if (is_string(_why)) return _why;
    }
    return "refused";
}

/// Presence: Phoenix sends { key: { metas: [ {phx_ref, ...state} ] } } for everybody, then joins and leaves
function __supabase_presence_apply(_s, _ch, _joins, _leaves)
{
    var _events = [];
    var _keys = is_struct(_joins) ? variable_struct_get_names(_joins) : [];
    for (var _i = 0; _i < array_length(_keys); _i++)
    {
        var _k = _keys[_i], _metas = is_struct(_joins[$ _k]) ? (_joins[$ _k][$ "metas"] ?? []) : [];
        if (!is_array(_metas)) continue;
        var _now = _ch.presence[$ _k] ?? [];
        var _added = [];
        for (var _m = 0; _m < array_length(_metas); _m++)
        {
            var _ref = _metas[_m][$ "phx_ref"];
            var _seen = false;
            for (var _j = 0; _j < array_length(_now); _j++) if (_now[_j][$ "phx_ref"] == _ref) { _now[_j] = _metas[_m]; _seen = true; }
            if (!_seen) { array_push(_now, _metas[_m]); array_push(_added, _metas[_m]); }
        }
        _ch.presence[$ _k] = _now;
        if (array_length(_added) > 0) array_push(_events, ["join", { key: _k, states: _added }]);
    }
    _keys = is_struct(_leaves) ? variable_struct_get_names(_leaves) : [];
    for (var _i = 0; _i < array_length(_keys); _i++)
    {
        var _k = _keys[_i], _metas = is_struct(_leaves[$ _k]) ? (_leaves[$ _k][$ "metas"] ?? []) : [];
        if (!is_array(_metas) || !variable_struct_exists(_ch.presence, _k)) continue;
        var _now = _ch.presence[$ _k], _gone = [];
        for (var _m = 0; _m < array_length(_metas); _m++)
        {
            for (var _j = array_length(_now) - 1; _j >= 0; _j--) if (_now[_j][$ "phx_ref"] == _metas[_m][$ "phx_ref"]) { array_push(_gone, _now[_j]); array_delete(_now, _j, 1); }
        }
        if (array_length(_now) == 0) variable_struct_remove(_ch.presence, _k);
        if (array_length(_gone) > 0) array_push(_events, ["leave", { key: _k, states: _gone }]);
    }
    var _cbs = __supabase_copy(_ch.presence_cbs);
    for (var _e = 0; _e < array_length(_events); _e++)
        for (var _i = 0; _i < array_length(_cbs); _i++) { _cbs[_i](_events[_e][0], _events[_e][1]); if (global.__supabase != _s) return; }
    for (var _i = 0; _i < array_length(_cbs); _i++) { _cbs[_i]("sync", _ch.presence); if (global.__supabase != _s) return; }
}
