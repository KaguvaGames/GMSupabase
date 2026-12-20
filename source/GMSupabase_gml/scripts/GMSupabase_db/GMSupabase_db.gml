// GMSupabase: the database (PostgREST). Read, add, change and remove rows with filters, and call database functions.
// Row Level Security decides what each player may do: turn it on for every table a game can reach.
//
//     supabase_from("scores").select("name,score").eq("level", "forest").order("score", false).limit(10).run(function(_r) {
//         if (_r.ok) show_debug_message(_r.data);   // an array of structs
//     });

/// Starts a query on a table or view. Chain what you need and end with .run(callback)
/// @param {String} _table
/// @returns {Struct.SupabaseQuery}
function supabase_from(_table) { return new SupabaseQuery(_table, false, undefined); }

/// Calls a database function: POST /rest/v1/rpc/<name>. result.data is what it returned (a value, a row, or an array of rows)
/// @param {String} _function
/// @param {Struct} _args  its arguments by name, such as { a: 1, b: 2 }, or undefined
/// @param {Function} _callback
/// @returns {Bool}
function supabase_rpc(_function, _args, _callback)
{
    var _q = new SupabaseQuery(_function, true, _args);
    return _q.run(_callback);
}

/// A database function that returns rows, as a query: filters, order and limit work on its rows. End with .run(callback)
/// @param {String} _function
/// @param {Struct} _args
/// @returns {Struct.SupabaseQuery}
function supabase_from_rpc(_function, _args = undefined) { return new SupabaseQuery(_function, true, _args); }

/// One query. Made by supabase_from or supabase_from_rpc; don't make it yourself
function SupabaseQuery(_table, _rpc, _args) constructor
{
    __table = _table;
    __rpc = _rpc;
    __args = _args;
    __verb = _rpc ? "rpc" : "select";
    __columns = "";
    __body = undefined;
    __filters = [];
    __orders = [];
    __limit = -1;
    __offset = -1;
    __single = 0;              // 1 single, 2 maybe_single
    __count = "";
    __head = false;
    __schema = "";
    __upsert = false;
    __on_conflict = "";
    __ignore_duplicates = false;
    __returning = false;
    __problem = "";
    __used = false;

    /// Which columns to read, such as "*", "id,name" or "name, team(name)". After insert/update/upsert/delete: the rows come back
    /// @param {String} _columns
    static select = function(_columns = "*")
    {
        if (!is_string(_columns) || string_length(_columns) > 4096) return __bad("select needs text");
        __columns = string_replace_all(string_replace_all(string_replace_all(_columns, " ", ""), "\n", ""), "\t", "");
        if (__verb != "select" && __verb != "rpc") __returning = true;
        return self;
    }

    /// Adds rows: a struct for one, an array of structs for many
    /// @param {Any} _rows
    static insert = function(_rows)
    {
        if (!__rows_ok(_rows)) return __bad("insert needs a struct or an array of structs");
        __verb = "insert";
        __body = _rows;
        return self;
    }

    /// Adds rows, or changes those that exist already (same primary key, or same _on_conflict columns)
    /// @param {Any} _rows
    /// @param {String} _on_conflict  columns with a unique constraint, such as "user_id,level"; "" for the primary key
    /// @param {Bool} _ignore_duplicates  true: leave rows that exist unchanged
    static upsert = function(_rows, _on_conflict = "", _ignore_duplicates = false)
    {
        if (!__rows_ok(_rows)) return __bad("upsert needs a struct or an array of structs");
        if (_on_conflict != "" && !__supabase_plain(string_replace_all(_on_conflict, ",", ""), 1, 512)) return __bad("on_conflict must be column names");
        __verb = "insert";
        __upsert = true;
        __body = _rows;
        __on_conflict = _on_conflict;
        __ignore_duplicates = _ignore_duplicates;
        return self;
    }

    /// Changes the rows that match the filters. A filter is needed
    /// @param {Struct} _changes  such as { score: 120 }
    static update = function(_changes)
    {
        if (!is_struct(_changes)) return __bad("update needs a struct");
        __verb = "update";
        __body = _changes;
        return self;
    }

    /// Removes the rows that match the filters. A filter is needed
    static delete_rows = function()
    {
        __verb = "delete";
        return self;
    }

    // ---- filters. _column may be a JSON path such as "data->>level"

    static eq = function(_column, _value) { return __add(_column, "eq", __supabase_pg_value(_value)); }
    static neq = function(_column, _value) { return __add(_column, "neq", __supabase_pg_value(_value)); }
    static gt = function(_column, _value) { return __add(_column, "gt", __supabase_pg_value(_value)); }
    static gte = function(_column, _value) { return __add(_column, "gte", __supabase_pg_value(_value)); }
    static lt = function(_column, _value) { return __add(_column, "lt", __supabase_pg_value(_value)); }
    static lte = function(_column, _value) { return __add(_column, "lte", __supabase_pg_value(_value)); }
    /// Pattern with % for any text: like("name", "Ana%"). ilike ignores upper and lower case
    static like = function(_column, _pattern) { return __add(_column, "like", string(_pattern)); }
    static ilike = function(_column, _pattern) { return __add(_column, "ilike", string(_pattern)); }
    /// is_(column, undefined) for NULL, or true / false
    static is_ = function(_column, _value)
    {
        if (!is_undefined(_value) && !is_bool(_value)) return __bad("is_ takes undefined, true or false");
        return __add(_column, "is", is_undefined(_value) ? "null" : (_value ? "true" : "false"));
    }
    /// The column is one of the values in the array
    static in_ = function(_column, _values)
    {
        if (!is_array(_values)) return __bad("in_ needs an array");
        return __add(_column, "in", "(" + __supabase_pg_list(_values) + ")");
    }
    /// Arrays, ranges and jsonb: the column holds all of _value (an array or a struct)
    static contains = function(_column, _value) { return __add(_column, "cs", __supabase_pg_container(_value)); }
    static contained_by = function(_column, _value) { return __add(_column, "cd", __supabase_pg_container(_value)); }
    static overlaps = function(_column, _value) { return __add(_column, "ov", __supabase_pg_container(_value)); }
    /// Full text search. _type: "" , "plain", "phrase" or "websearch"
    static text_search = function(_column, _query, _type = "", _config = "")
    {
        var _op = (_type == "plain") ? "plfts" : (_type == "phrase" ? "phfts" : (_type == "websearch" ? "wfts" : "fts"));
        if (_config != "") _op += "(" + _config + ")";
        return __add(_column, _op, string(_query));
    }
    /// Every field of the struct must be equal: match({ level: "forest", team: 2 })
    static match = function(_fields)
    {
        if (!is_struct(_fields)) return __bad("match needs a struct");
        var _names = variable_struct_get_names(_fields);
        array_sort(_names, true);
        for (var _i = 0; _i < array_length(_names); _i++) eq(_names[_i], _fields[$ _names[_i]]);
        return self;
    }
    /// The opposite of a filter: not_("level", "eq", "forest"), not_("team", "in", "(1,2)"), not_("data", "is", "null")
    static not_ = function(_column, _operator, _value)
    {
        if (!__supabase_plain(_operator, 2, 10)) return __bad("not a filter operator");
        return __add(_column, "not." + _operator, is_string(_value) ? _value : __supabase_pg_value(_value));
    }
    /// Any of several filters, in PostgREST's words: or_("score.gt.100,name.eq.Ana")
    /// @param {String} _filters
    /// @param {String} _foreign_table  "" or an embedded table's name
    static or_ = function(_filters, _foreign_table = "")
    {
        if (!is_string(_filters) || _filters == "") return __bad("or_ needs text");
        array_push(__filters, [(_foreign_table != "" ? _foreign_table + "." : "") + "or", "(" + _filters + ")"]);
        return self;
    }
    /// Any other PostgREST filter: filter("score", "gte", 10)
    static filter = function(_column, _operator, _value)
    {
        if (!__supabase_plain(_operator, 2, 20, ".()")) return __bad("not a filter operator");
        return __add(_column, _operator, is_string(_value) ? _value : __supabase_pg_value(_value));
    }

    // ---- order, pages, one row, counting

    /// @param {String} _column
    /// @param {Bool} _ascending
    /// @param {Any} _nulls_first  undefined (the database's way), true or false
    static order = function(_column, _ascending = true, _nulls_first = undefined)
    {
        if (!__column_ok(_column)) return __bad("not a column name: " + string(_column));
        array_push(__orders, _column + (_ascending ? ".asc" : ".desc") + (is_undefined(_nulls_first) ? "" : (_nulls_first ? ".nullsfirst" : ".nullslast")));
        return self;
    }
    static limit = function(_count)
    {
        if (!is_real(_count) || _count < 0 || _count != floor(_count)) return __bad("limit needs a whole number");
        __limit = _count;
        return self;
    }
    /// Rows _from to _to (both counted from 0, both included)
    static range = function(_from, _to)
    {
        if (!is_real(_from) || !is_real(_to) || _from < 0 || _to < _from || _from != floor(_from) || _to != floor(_to)) return __bad("range needs 0 <= from <= to");
        __offset = _from;
        __limit = _to - _from + 1;
        return self;
    }
    /// result.data is one struct; an error when there are 0 or several rows
    static single = function() { __single = 1; return self; }
    /// result.data is one struct, or undefined for no row; an error when there are several
    static maybe_single = function() { __single = 2; return self; }
    /// result.count gets the number of rows that match (all of them, not only this page). _head: true for the count alone
    /// @param {String} _kind  "exact", "planned" or "estimated"
    static count = function(_kind = "exact", _head = false)
    {
        if (!array_contains(["exact", "planned", "estimated"], _kind)) return __bad("count is exact, planned or estimated");
        __count = _kind;
        __head = _head;
        return self;
    }
    /// Another schema than the one in SupabaseOptions (it must be exposed in the project's API settings)
    static schema = function(_name)
    {
        if (!__supabase_plain(_name, 1, 63)) return __bad("not a schema name");
        __schema = _name;
        return self;
    }

    /// Sends the query. _callback(result) once: result.data (array of rows, a row, or a function's value), result.count
    /// @param {Function} _callback  or undefined
    /// @returns {Bool} false: nothing was sent, see supabase_get_last_error
    static run = function(_callback = undefined)
    {
        if (__problem != "") return __supabase_fail(__problem);
        if (__used) return __supabase_fail("a query runs once: make a new one");
        if (!__rpc && !__column_ok(__table)) return __supabase_fail("not a table name: " + string(__table));
        if (__rpc && !__supabase_plain(__table, 1, 63)) return __supabase_fail("not a function name: " + string(__table));
        if (__rpc && !is_undefined(__args) && !is_struct(__args)) return __supabase_fail("the function's arguments must be a struct");
        if ((__verb == "update" || __verb == "delete") && array_length(__filters) == 0) return __supabase_fail(__verb + " needs a filter, so that it can't change the whole table by mistake (use .gte(\"id\", 0) to mean every row)");
        var _s = global.__supabase;
        if (_s == undefined) return __supabase_fail("call supabase_init first");
        __used = true;
        var _q = [], _headers = {}, _prefer = [], _method = "GET", _body = "";
        var _cols = __columns;
        if (__verb == "select" && _cols == "") _cols = "*";
        if (_cols != "" && (__verb == "select" || __verb == "rpc" || __returning)) array_push(_q, "select=" + __supabase_url_encode(_cols, ",*()!:"));
        for (var _i = 0; _i < array_length(__filters); _i++) array_push(_q, __supabase_url_encode(__filters[_i][0], ">-") + "=" + __supabase_url_encode(__filters[_i][1], ",()*:"));
        if (array_length(__orders) > 0)
        {
            var _o = "";
            for (var _i = 0; _i < array_length(__orders); _i++) _o += (_i > 0 ? "," : "") + __orders[_i];
            array_push(_q, "order=" + __supabase_url_encode(_o, ",>-"));
        }
        var _lim = __limit;
        if (__head && _lim < 0) _lim = 0;
        if (_lim >= 0) array_push(_q, "limit=" + string(_lim));
        if (__offset >= 0) array_push(_q, "offset=" + string(__offset));
        if (__upsert && __on_conflict != "") array_push(_q, "on_conflict=" + __supabase_url_encode(__on_conflict, ","));
        if (__verb == "insert")
        {
            _method = "POST";
            _body = supabase_json_stringify(__body);
            if (__upsert) array_push(_prefer, __ignore_duplicates ? "resolution=ignore-duplicates" : "resolution=merge-duplicates");
            if (is_array(__body))
            {
                // rows with different fields: name every column, the missing ones get their default
                var _cols2 = [];
                for (var _i = 0; _i < array_length(__body); _i++)
                {
                    var _names = variable_struct_get_names(__body[_i]);
                    for (var _k = 0; _k < array_length(_names); _k++) if (!array_contains(_cols2, _names[_k])) array_push(_cols2, _names[_k]);
                }
                var _list = "";
                for (var _i = 0; _i < array_length(_cols2); _i++) _list += (_i > 0 ? "," : "") + _cols2[_i];
                if (_list != "") array_push(_q, "columns=" + __supabase_url_encode(_list, ","));
                array_push(_prefer, "missing=default");
            }
        }
        else if (__verb == "update") { _method = "PATCH"; _body = supabase_json_stringify(__body); }
        else if (__verb == "delete") _method = "DELETE";
        else if (__verb == "rpc") { _method = "POST"; _body = supabase_json_stringify(is_undefined(__args) ? {} : __args); }
        if (__verb == "insert" || __verb == "update" || __verb == "delete") array_push(_prefer, __returning ? "return=representation" : "return=minimal");
        if (__count != "") array_push(_prefer, "count=" + __count);
        if (array_length(_prefer) > 0)
        {
            var _p = "";
            for (var _i = 0; _i < array_length(_prefer); _i++) _p += (_i > 0 ? "," : "") + _prefer[_i];
            _headers.Prefer = _p;
        }
        if (__single == 1) _headers.Accept = "application/vnd.pgrst.object+json";
        var _schema = (__schema != "") ? __schema : _s.options.schema;
        if (_schema != "public")
        {
            if (_method == "GET") _headers[$ "Accept-Profile"] = _schema;
            else _headers[$ "Content-Profile"] = _schema;
        }
        var _path = "/rest/v1/" + (__rpc ? "rpc/" : "") + __supabase_url_encode(__table);
        for (var _i = 0; _i < array_length(_q); _i++) _path += (_i == 0 ? "?" : "&") + _q[_i];
        if (string_length(_path) > 8000) { __used = false; return __supabase_fail("the query is too long for an address (over 8000 characters)"); }
        return __supabase_request({ method: _method, path: _path, body: _body, headers: _headers, callback: _callback, kind: __count != "" ? "count" : "", maybe: __single == 2, done: __supabase_query_done });
    }

    // inside
    static __add = function(_column, _op, _text)
    {
        if (!__column_ok(_column)) return __bad("not a column name: " + string(_column));
        array_push(__filters, [_column, _op + "." + _text]);
        return self;
    }
    static __bad = function(_text) { if (__problem == "") __problem = _text; return self; }
    static __column_ok = function(_c) { return __supabase_plain(_c, 1, 256, ">.") && string_pos("..", _c) == 0; }
    static __rows_ok = function(_rows)
    {
        if (is_struct(_rows)) return true;
        if (!is_array(_rows) || array_length(_rows) == 0) return false;
        for (var _i = 0; _i < array_length(_rows); _i++) if (!is_struct(_rows[_i])) return false;
        return true;
    }
}

/// maybe_single: one row or none
function __supabase_query_done(_res, _r)
{
    if (!_res.ok) return;
    if (_r[$ "maybe"] == true)
    {
        if (is_array(_res.data))
        {
            var _n = array_length(_res.data);
            if (_n == 0) _res.data = undefined;
            else if (_n == 1) _res.data = _res.data[0];
            else { _res.ok = false; _res.error = SupabaseError.BadAnswer; _res.code = "PGRST116"; _res.message = "more than one row"; }
        }
    }
}

/// A value as PostgREST reads it in a filter
function __supabase_pg_value(_v)
{
    if (is_undefined(_v)) return "null";
    if (is_bool(_v)) return _v ? "true" : "false";
    if (is_real(_v) || is_int64(_v) || is_int32(_v)) return __supabase_num(_v);
    if (is_string(_v)) return _v;
    return supabase_json_stringify(_v);
}

/// A number as text without losing digits: string(0.123456) would give "0.12"
function __supabase_num(_v)
{
    if (is_int64(_v) || is_int32(_v)) return string(_v);
    if (is_nan(_v) || is_infinity(_v)) return "null";
    if (_v == floor(_v) && abs(_v) < 9007199254740992) return string(int64(_v));
    var _t = string_format(_v, 1, 15);
    while (string_length(_t) > 1 && string_char_at(_t, string_length(_t)) == "0") _t = string_delete(_t, string_length(_t), 1);
    if (string_char_at(_t, string_length(_t)) == ".") _t = string_delete(_t, string_length(_t), 1);
    return string_trim(_t);
}

/// Values for in.( ): text with , ( ) " : . or spaces goes in quotes
function __supabase_pg_list(_values)
{
    var _out = "";
    for (var _i = 0; _i < array_length(_values); _i++)
    {
        var _t = __supabase_pg_value(_values[_i]);
        if (is_string(_values[_i]) && (_t == "" || string_pos(",", _t) || string_pos("(", _t) || string_pos(")", _t) || string_pos("\"", _t) || string_pos(":", _t) || string_pos(".", _t) || string_pos(" ", _t) || string_pos("\\", _t)))
            _t = "\"" + string_replace_all(string_replace_all(_t, "\\", "\\\\"), "\"", "\\\"") + "\"";
        _out += (_i > 0 ? "," : "") + _t;
    }
    return _out;
}

/// Arrays as {a,b}, structs as JSON (for jsonb)
function __supabase_pg_container(_v)
{
    if (is_struct(_v)) return supabase_json_stringify(_v);
    if (is_array(_v)) return "{" + __supabase_pg_list(_v) + "}";
    return string(_v);
}
