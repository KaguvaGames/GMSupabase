// GMSupabase: Storage. Files in buckets: upload, download, signed and public addresses, list, move, copy, remove.
// Storage policies (on storage.objects) decide what each player may do, as Row Level Security does for tables.

/// Uploads a buffer or a text as a file. _callback(result): result.data.Key is the file's place
/// @param {String} _bucket
/// @param {String} _path  such as "<user id>/save1.json"
/// @param {Any} _data  a buffer (all of it, from 0 to its size) or a string
/// @param {Function} _callback
/// @param {Struct} _options  { content_type ("application/octet-stream", or "text/plain" for a string), upsert (false: an existing file is an
///                          error), cache_control (seconds, default 3600) }, or undefined
/// @returns {Bool}
function supabase_storage_upload(_bucket, _path, _data, _callback, _options = undefined)
{
    if (!__supabase_bucket_ok(_bucket)) return __supabase_fail("not a bucket name");
    if (!__supabase_path_ok(_path)) return __supabase_fail("not a file path (no leading /, no .., no empty parts)");
    if (_options == undefined) _options = {};
    if (!is_struct(_options)) return __supabase_fail("the options must be a struct");
    var _body, _size;
    if (is_string(_data))
    {
        _size = string_byte_length(_data);
        _body = buffer_create(max(1, _size), buffer_fixed, 1);
        if (_size > 0) buffer_write(_body, buffer_text, _data);
    }
    else if (__supabase_is_buffer(_data))
    {
        // a copy of exactly the right size, kept until the answer: http_request sends the whole buffer
        _size = buffer_get_size(_data);
        _body = buffer_create(max(1, _size), buffer_fixed, 1);
        if (_size > 0) buffer_copy(_data, 0, _size, _body, 0);
        // the web runner sends a buffer only up to its write position (at 0 it waits for the answer in it instead)
        buffer_seek(_body, buffer_seek_start, _size);
    }
    else return __supabase_fail("the data must be a buffer or a string");
    if (_size == 0) { buffer_delete(_body); return __supabase_fail("the file is empty"); }
    var _type = _options[$ "content_type"] ?? (is_string(_data) ? "text/plain;charset=UTF-8" : "application/octet-stream");
    var _headers = { "x-upsert": (_options[$ "upsert"] ?? false) ? "true" : "false", "cache-control": "max-age=" + string(_options[$ "cache_control"] ?? 3600) };
    var _ok = __supabase_request({ method: "POST", path: "/storage/v1/object/" + _bucket + "/" + __supabase_url_encode(_path, "/"), body: _body, type: _type, headers: _headers, callback: _callback, slow: true, done: __supabase_upload_done });
    if (!_ok) buffer_delete(_body);
    return _ok;
}

/// Uploads a file from the game's save area or included files
/// @param {String} _bucket
/// @param {String} _path
/// @param {String} _filename
/// @param {Function} _callback
/// @param {Struct} _options  as for supabase_storage_upload
/// @returns {Bool}
function supabase_storage_upload_file(_bucket, _path, _filename, _callback, _options = undefined)
{
    if (!is_string(_filename) || !file_exists(_filename)) return __supabase_fail("no such file: " + string(_filename));
    var _b = buffer_load(_filename);
    if (!__supabase_is_buffer(_b)) return __supabase_fail("can't read " + _filename);
    var _ok = supabase_storage_upload(_bucket, _path, _b, _callback, _options);
    buffer_delete(_b);
    return _ok;
}

/// Downloads a file into the game's save area: result.file is where it is. Private buckets: a signed address is made first
/// @param {String} _bucket
/// @param {String} _path
/// @param {String} _filename  where to save it, such as "save1.json"
/// @param {Function} _callback
/// @param {Bool} _public  true for a public bucket (one request less)
/// @returns {Bool}
function supabase_storage_download(_bucket, _path, _filename, _callback, _public = false)
{
    if (!__supabase_bucket_ok(_bucket)) return __supabase_fail("not a bucket name");
    if (!__supabase_path_ok(_path)) return __supabase_fail("not a file path");
    if (!is_string(_filename) || _filename == "" || string_length(_filename) > 512) return __supabase_fail("a file name to save to is needed");
    if (_callback != undefined && !is_callable(_callback)) return __supabase_fail("the callback must be a function");
    if (_public) return __supabase_get_file(supabase_storage_get_public_url(_bucket, _path), _filename, _callback);
    var _ctx = { filename: _filename, callback: _callback };
    return supabase_storage_create_signed_url(_bucket, _path, 60, method(_ctx, function(_res)
    {
        if (!_res.ok) { if (callback != undefined) callback(_res); return; }
        if (!__supabase_get_file(_res.url, filename, callback) && callback != undefined)
        {
            var _r2 = new SupabaseResult();
            _r2.error = SupabaseError.BadArgument;
            _r2.message = supabase_get_last_error();
            callback(_r2);
        }
    }));
}

/// Downloads a file as text: result.text
/// @param {String} _bucket
/// @param {String} _path
/// @param {Function} _callback
/// @returns {Bool}
function supabase_storage_download_text(_bucket, _path, _callback)
{
    if (!__supabase_bucket_ok(_bucket)) return __supabase_fail("not a bucket name");
    if (!__supabase_path_ok(_path)) return __supabase_fail("not a file path");
    return __supabase_request({ method: "GET", path: "/storage/v1/object/authenticated/" + _bucket + "/" + __supabase_url_encode(_path, "/"), raw: true, callback: _callback, slow: true });
}

/// A signed address anybody can use for a while, also for private files: result.url
/// @param {String} _bucket
/// @param {String} _path
/// @param {Real} _seconds  how long it works
/// @param {Function} _callback
/// @param {String} _download_name  "" to show the file in a browser, or a file name to download it as
/// @returns {Bool}
function supabase_storage_create_signed_url(_bucket, _path, _seconds, _callback, _download_name = "")
{
    if (!__supabase_bucket_ok(_bucket)) return __supabase_fail("not a bucket name");
    if (!__supabase_path_ok(_path)) return __supabase_fail("not a file path");
    if (!is_real(_seconds) || _seconds < 1 || _seconds > 31536000) return __supabase_fail("seconds must be 1 to 31536000");
    var _ctx = { name: _download_name };
    return __supabase_request({ method: "POST", path: "/storage/v1/object/sign/" + _bucket + "/" + __supabase_url_encode(_path, "/"), body: supabase_json_stringify({ expiresIn: floor(_seconds) }), callback: _callback,
        done: method(_ctx, function(_res, _r)
        {
            if (!_res.ok) return;
            var _u = is_struct(_res.data) ? (_res.data[$ "signedURL"] ?? _res.data[$ "signedUrl"]) : undefined;
            if (!is_string(_u)) { _res.ok = false; _res.error = SupabaseError.BadAnswer; _res.message = "no signedURL in the answer"; return; }
            _res.url = __supabase_storage_full(_u);
            if (name != "") _res.url += (string_pos("?", _res.url) > 0 ? "&" : "?") + "download=" + __supabase_url_encode(name);
        }) });
}

/// Signed addresses for several files: result.data is an array of { path, signedURL, error }, and the addresses are full ones
/// @param {String} _bucket
/// @param {Array<String>} _paths
/// @param {Real} _seconds
/// @param {Function} _callback
/// @returns {Bool}
function supabase_storage_create_signed_urls(_bucket, _paths, _seconds, _callback)
{
    if (!__supabase_bucket_ok(_bucket)) return __supabase_fail("not a bucket name");
    if (!is_array(_paths) || array_length(_paths) == 0 || array_length(_paths) > 1000) return __supabase_fail("paths must be an array of 1 to 1000 paths");
    for (var _i = 0; _i < array_length(_paths); _i++) if (!__supabase_path_ok(_paths[_i])) return __supabase_fail("not a file path: " + string(_paths[_i]));
    if (!is_real(_seconds) || _seconds < 1 || _seconds > 31536000) return __supabase_fail("seconds must be 1 to 31536000");
    return __supabase_request({ method: "POST", path: "/storage/v1/object/sign/" + _bucket, body: supabase_json_stringify({ expiresIn: floor(_seconds), paths: _paths }), callback: _callback,
        done: function(_res, _r)
        {
            if (!_res.ok || !is_array(_res.data)) return;
            for (var _i = 0; _i < array_length(_res.data); _i++)
            {
                var _e = _res.data[_i];
                if (is_struct(_e) && is_string(_e[$ "signedURL"])) _e.signedURL = __supabase_storage_full(_e.signedURL);
            }
        } });
}

/// The address of a file in a public bucket (no request; the file need not exist)
/// @param {String} _bucket
/// @param {String} _path
/// @returns {String}
function supabase_storage_get_public_url(_bucket, _path)
{
    if (global.__supabase == undefined || !__supabase_bucket_ok(_bucket) || !__supabase_path_ok(_path)) return "";
    return global.__supabase.url + "/storage/v1/object/public/" + _bucket + "/" + __supabase_url_encode(_path, "/");
}

/// Files and folders under a folder: result.data is an array of { name, id (undefined for a folder), metadata, updated_at... }
/// @param {String} _bucket
/// @param {String} _folder  "" for the top
/// @param {Function} _callback
/// @param {Struct} _options  { limit (100), offset (0), search (""), sort_by ("name", "updated_at", "created_at"), ascending (true) }
/// @returns {Bool}
function supabase_storage_list(_bucket, _folder, _callback, _options = undefined)
{
    if (!__supabase_bucket_ok(_bucket)) return __supabase_fail("not a bucket name");
    if (!is_string(_folder) || (_folder != "" && !__supabase_path_ok(_folder))) return __supabase_fail("not a folder path");
    if (_options == undefined) _options = {};
    var _body = {
        prefix: _folder, limit: _options[$ "limit"] ?? 100, offset: _options[$ "offset"] ?? 0,
        sortBy: { column: _options[$ "sort_by"] ?? "name", order: (_options[$ "ascending"] ?? true) ? "asc" : "desc" }
    };
    var _search = _options[$ "search"] ?? "";
    if (_search != "") _body.search = _search;
    return __supabase_request({ method: "POST", path: "/storage/v1/object/list/" + _bucket, body: supabase_json_stringify(_body), callback: _callback });
}

/// Removes files: result.data lists the paths that were removed. One request per file (Apple's systems send a DELETE that has a
/// body as a POST, so Storage's own many-files call can't be used everywhere). result.ok is true when all were removed
/// @param {String} _bucket
/// @param {Array<String>} _paths
/// @param {Function} _callback
/// @returns {Bool}
function supabase_storage_remove(_bucket, _paths, _callback)
{
    if (!__supabase_bucket_ok(_bucket)) return __supabase_fail("not a bucket name");
    if (!is_array(_paths) || array_length(_paths) == 0 || array_length(_paths) > 100) return __supabase_fail("paths must be an array of 1 to 100 paths");
    for (var _i = 0; _i < array_length(_paths); _i++) if (!__supabase_path_ok(_paths[_i])) return __supabase_fail("not a file path: " + string(_paths[_i]));
    if (_callback != undefined && !is_callable(_callback)) return __supabase_fail("the callback must be a function");
    var _all = { left: array_length(_paths), removed: [], first_error: undefined, callback: _callback };
    for (var _i = 0; _i < array_length(_paths); _i++)
    {
        var _ctx = { batch: _all, path: _paths[_i] };
        __supabase_request({ method: "DELETE", path: "/storage/v1/object/" + _bucket + "/" + __supabase_url_encode(_paths[_i], "/"), callback: method(_ctx, function(_res)
        {
            if (_res.ok) array_push(batch.removed, path);
            else if (batch.first_error == undefined) batch.first_error = _res;
            batch.left--;
            if (batch.left > 0 || batch.callback == undefined) return;
            var _out = batch.first_error ?? new SupabaseResult();
            if (batch.first_error == undefined) { _out.ok = true; _out.status = 200; }
            _out.data = batch.removed;
            batch.callback(_out);
        }) });
    }
    return true;
}

/// Moves (renames) a file inside a bucket
/// @returns {Bool}
function supabase_storage_move(_bucket, _from, _to, _callback) { return __supabase_storage_move_copy("move", _bucket, _from, _to, _callback); }

/// Copies a file inside a bucket
/// @returns {Bool}
function supabase_storage_copy(_bucket, _from, _to, _callback) { return __supabase_storage_move_copy("copy", _bucket, _from, _to, _callback); }

// ---- inside

function __supabase_bucket_ok(_b) { return __supabase_plain(_b, 1, 100, "."); }

function __supabase_storage_full(_u)
{
    if (string_pos("http://", _u) == 1 || string_pos("https://", _u) == 1) return _u;
    if (string_char_at(_u, 1) != "/") _u = "/" + _u;
    return global.__supabase.url + "/storage/v1" + _u;
}

function __supabase_storage_move_copy(_what, _bucket, _from, _to, _callback)
{
    if (!__supabase_bucket_ok(_bucket)) return __supabase_fail("not a bucket name");
    if (!__supabase_path_ok(_from) || !__supabase_path_ok(_to)) return __supabase_fail("not a file path");
    return __supabase_request({ method: "POST", path: "/storage/v1/object/" + _what, body: supabase_json_stringify({ bucketId: _bucket, sourceKey: _from, destinationKey: _to }), callback: _callback });
}

function __supabase_upload_done(_res, _r) { if (__supabase_is_buffer(_r.body)) buffer_delete(_r.body); }

/// Buffers are "ref" values in GameMaker 2024 (numbers in older versions)
function __supabase_is_buffer(_b)
{
    if (is_string(_b) || is_array(_b) || is_struct(_b) || is_undefined(_b) || is_bool(_b) || is_method(_b)) return false;
    try { return buffer_exists(_b); } catch (_e) { return false; }
}

/// http_get_file through the same list of requests (time limit, shutdown)
function __supabase_get_file(_url, _filename, _callback)
{
    var _s = global.__supabase;
    if (_s == undefined) return __supabase_fail("call supabase_init first");
    if (_url == "") return __supabase_fail("no address");
    var _r = { method: "GET", path: _url, body: "", headers: {}, auth: false, raw: true, retried: false, kind: "file", callback: _callback, slow: true, cancelled: false,
        done: method({ filename: _filename }, function(_res, _r)
        {
            _res.file = filename;
            // http_get_file writes whatever came: an error page is not the file
            if (_res.ok && _res.status != 200) { _res.ok = false; _res.error = SupabaseError.Http; }
            if (!_res.ok && file_exists(filename) && _res.status >= 400) file_delete(filename);
        }) };
    _r.sent_at = __supabase_now();
    array_push(_s.requests, _r);
    __supabase_keep_object();
    __supabase_log("GET (file) " + _url);
    if (os_browser != browser_not_a_browser)
    {
        // the web runner's http_get_file stores one character per byte, which buffer_load can't read back:
        // an empty buffer as the body receives the answer instead, then buffer_save stores it the web way
        var _b = buffer_create(1024, buffer_grow, 1);
        _r.web_buffer = _b;
        _r.done = method({ filename: _filename, buf: _b }, function(_res, _r)
        {
            _res.file = filename;
            if (_res.ok && _res.status != 200) { _res.ok = false; _res.error = SupabaseError.Http; }
            if (_res.ok) buffer_save_ext(buf, filename, 0, buffer_tell(buf));
            else if (file_exists(filename)) file_delete(filename);
            buffer_delete(buf);
        });
        var _m = ds_map_create();
        _r.call = http_request(_url, "GET", _m, _b);
        ds_map_destroy(_m);
        return true;
    }
    _r.call = http_get_file(_url, _filename);
    return true;
}
