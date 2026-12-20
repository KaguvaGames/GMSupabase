// GMSupabase: SHA-256 and base64url, for the OAuth sign-in with PKCE (the code_challenge is SHA-256 of the code_verifier).
// Plain GML; every step keeps numbers below 2^32 and masks them, so the web build (where bit operators use 64-bit integers) gives
// the same bytes. The self-test checks the official test vectors on every platform.

/// SHA-256 of text (UTF-8), as an array of 32 byte values
/// @param {String} _text
/// @returns {Array<Real>}
function supabase_sha256_bytes(_text)
{
    static _k = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ];
    var _M = 0xFFFFFFFF;
    var _n = string_byte_length(_text);
    // the message, a 1 bit, zeros, and the length in bits: a multiple of 64 bytes
    var _total = ((_n + 8) div 64 + 1) * 64;
    var _b = buffer_create(_total, buffer_fixed, 1);
    buffer_fill(_b, 0, buffer_u8, 0, _total);
    if (_n > 0) { buffer_seek(_b, buffer_seek_start, 0); buffer_write(_b, buffer_text, _text); }
    buffer_poke(_b, _n, buffer_u8, 0x80);
    var _bits = _n * 8;
    for (var _i = 0; _i < 8; _i++)
    {
        buffer_poke(_b, _total - 1 - _i, buffer_u8, _bits mod 256);
        _bits = _bits div 256;
    }
    var _h = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
    var _w = array_create(64, 0);
    for (var _off = 0; _off < _total; _off += 64)
    {
        for (var _t = 0; _t < 16; _t++)
        {
            var _p = _off + _t * 4;
            _w[_t] = ((buffer_peek(_b, _p, buffer_u8) << 24) | (buffer_peek(_b, _p + 1, buffer_u8) << 16) | (buffer_peek(_b, _p + 2, buffer_u8) << 8) | buffer_peek(_b, _p + 3, buffer_u8)) & _M;
        }
        for (var _t = 16; _t < 64; _t++)
        {
            var _x = _w[_t - 15], _y = _w[_t - 2];
            var _s0 = (__supabase_rotr(_x, 7) ^ __supabase_rotr(_x, 18) ^ (_x >> 3)) & _M;
            var _s1 = (__supabase_rotr(_y, 17) ^ __supabase_rotr(_y, 19) ^ (_y >> 10)) & _M;
            _w[_t] = (_w[_t - 16] + _s0 + _w[_t - 7] + _s1) & _M;
        }
        var _a = _h[0], _bb = _h[1], _c = _h[2], _d = _h[3], _e = _h[4], _f = _h[5], _g = _h[6], _hh = _h[7];
        for (var _t = 0; _t < 64; _t++)
        {
            var _S1 = (__supabase_rotr(_e, 6) ^ __supabase_rotr(_e, 11) ^ __supabase_rotr(_e, 25)) & _M;
            var _ch = ((_e & _f) ^ ((~_e) & _M & _g)) & _M;
            var _t1 = (_hh + _S1 + _ch + _k[_t] + _w[_t]) & _M;
            var _S0 = (__supabase_rotr(_a, 2) ^ __supabase_rotr(_a, 13) ^ __supabase_rotr(_a, 22)) & _M;
            var _maj = ((_a & _bb) ^ (_a & _c) ^ (_bb & _c)) & _M;
            var _t2 = (_S0 + _maj) & _M;
            _hh = _g; _g = _f; _f = _e;
            _e = (_d + _t1) & _M;
            _d = _c; _c = _bb; _bb = _a;
            _a = (_t1 + _t2) & _M;
        }
        _h[0] = (_h[0] + _a) & _M; _h[1] = (_h[1] + _bb) & _M; _h[2] = (_h[2] + _c) & _M; _h[3] = (_h[3] + _d) & _M;
        _h[4] = (_h[4] + _e) & _M; _h[5] = (_h[5] + _f) & _M; _h[6] = (_h[6] + _g) & _M; _h[7] = (_h[7] + _hh) & _M;
    }
    buffer_delete(_b);
    var _out = array_create(32, 0);
    for (var _i = 0; _i < 8; _i++)
    {
        var _v = _h[_i];
        _out[_i * 4] = (_v >> 24) & 255;
        _out[_i * 4 + 1] = (_v >> 16) & 255;
        _out[_i * 4 + 2] = (_v >> 8) & 255;
        _out[_i * 4 + 3] = _v & 255;
    }
    return _out;
}

/// SHA-256 of text (UTF-8) as 64 lower-case hex digits
/// @param {String} _text
/// @returns {String}
function supabase_sha256_hex(_text)
{
    static _hex = "0123456789abcdef";
    var _b = supabase_sha256_bytes(_text), _s = "";
    for (var _i = 0; _i < 32; _i++) _s += string_char_at(_hex, (_b[_i] >> 4) + 1) + string_char_at(_hex, (_b[_i] & 15) + 1);
    return _s;
}

function __supabase_rotr(_x, _n) { return ((_x >> _n) | (_x << (32 - _n))) & 0xFFFFFFFF; }

/// base64url without padding (RFC 4648 section 5) of an array of byte values
/// @param {Array<Real>} _bytes
/// @returns {String}
function supabase_base64url_encode_bytes(_bytes)
{
    static _abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    var _n = array_length(_bytes), _s = "";
    for (var _i = 0; _i < _n; _i += 3)
    {
        var _a = _bytes[_i], _b = (_i + 1 < _n) ? _bytes[_i + 1] : 0, _c = (_i + 2 < _n) ? _bytes[_i + 2] : 0;
        var _v = _a * 65536 + _b * 256 + _c;
        _s += string_char_at(_abc, (_v div 262144) + 1) + string_char_at(_abc, ((_v div 4096) mod 64) + 1);
        if (_i + 1 < _n) _s += string_char_at(_abc, ((_v div 64) mod 64) + 1);
        if (_i + 2 < _n) _s += string_char_at(_abc, (_v mod 64) + 1);
    }
    return _s;
}

/// base64url (with or without padding) to text. "" when it is not base64url
/// @param {String} _text
/// @returns {String}
function supabase_base64url_decode_text(_text)
{
    if (!is_string(_text) || _text == "") return "";
    var _n = string_length(_text);
    for (var _i = 1; _i <= _n; _i++)
    {
        var _c = string_ord_at(_text, _i);
        if (!((_c >= 48 && _c <= 57) || (_c >= 65 && _c <= 90) || (_c >= 97 && _c <= 122) || _c == 45 || _c == 95 || _c == 61)) return "";
    }
    var _t = string_replace_all(string_replace_all(string_replace_all(_text, "=", ""), "-", "+"), "_", "/");
    if (string_length(_t) mod 4 == 1) return "";
    while (string_length(_t) mod 4 != 0) _t += "=";
    return base64_decode(_t);
}

/// A new PKCE code_verifier: 64 characters of [A-Za-z0-9-_], from the timer, the clock and the random numbers (the game's seed is
/// not changed)
/// @returns {String}
function supabase_pkce_verifier()
{
    static _count = 0;
    _count++;
    var _seed = string(get_timer()) + ":" + string(current_time) + ":" + string_format(date_current_datetime(), 1, 10) + ":" + string(_count) + ":" + string(irandom(2147483647)) + ":" + string(irandom(2147483647));
    var _a = supabase_sha256_bytes(_seed + ":a"), _b = supabase_sha256_bytes(_seed + ":b" + string(get_timer()));
    var _all = array_concat(_a, _b);
    return string_copy(supabase_base64url_encode_bytes(_all), 1, 64);
}

/// The PKCE code_challenge of a verifier (method S256)
/// @param {String} _verifier
/// @returns {String}
function supabase_pkce_challenge(_verifier) { return supabase_base64url_encode_bytes(supabase_sha256_bytes(_verifier)); }
