function csm_chart_relpath(_name)
{
    if (!is_string(_name) || _name == "") return undefined;
    var rel = string_replace_all(_name, "\\", "/");
    if (string_starts_with(rel, "/") || string_ends_with(rel, "/") || string_pos("//", rel) > 0
        || string_pos(":", rel) > 0 || string_pos("*", rel) > 0 || string_pos("?", rel) > 0) return undefined;
    var parts = string_split(rel, "/");
    for (var i = 0; i < array_length(parts); i++)
        if (parts[i] == "." || parts[i] == "..") return undefined;
    return rel;
}

function csm_chart_buffer_text(_buf, _size)
{
    if (_size == 0) return "";
    var tmp = buffer_create(_size + 1, buffer_fixed, 1);
    if (!buffer_exists(tmp)) return undefined;
    buffer_copy(_buf, 0, _size, tmp, 0);
    buffer_poke(tmp, _size, buffer_u8, 0);
    var result = buffer_read(tmp, buffer_string);
    buffer_delete(tmp);
    return result;
}

function csm_chart_text_lines(_text)
{
    return _text == undefined || _text == "" ? [] : string_split(string_replace_all(_text, "\r", ""), "\n");
}

function csm_chart_read_json(_source, _name)
{
    var text = csm_chart_read_playback_text(_source, _name);
    if (text == undefined) return undefined;
    var value;
    try { value = json_parse(text); }
    catch (_e) { return undefined; }
    return is_struct(value) ? value : undefined;
}

function csm_chart_disk_folders(_root)
{
    var source = new CsmDiskChartSource(_root);
    var dirs = source.list("", true);
    for (var i = 0; i < array_length(dirs); i++) dirs[i] = source.root + dirs[i] + "/";
    return dirs;
}

function csm_chart_mod_name(_source, _diff)
{
    var name = string(_diff) + ".vsm";
    if (_source.exists(name)) return name;
    return _source.exists("GLOBAL.vsm") ? "GLOBAL.vsm" : undefined;
}

// Bound text expansion in CSM. The mount also exposes larger files as raw bytes.
function csm_chart_playback_text_too_large(_source, _name)
{
    return _source.kind == "memory" && _source.file_size(_name) > 2097152;
}

function csm_chart_read_playback_text(_source, _name)
{
    if (csm_chart_playback_text_too_large(_source, _name))
    {
        vs_csm_play_log("Text file exceeds the CSM playback limit: " + _name);
        return undefined;
    }
    return _source.read_text(_name);
}

function csm_chart_mod_lines(_source, _diff)
{
    var name = csm_chart_mod_name(_source, _diff);
    if (name == undefined) return undefined;
    var text = csm_chart_read_playback_text(_source, name);
    return text == undefined ? undefined : csm_chart_text_lines(text);
}

// A stock engine ignores the query argument and returns an ordinary duration.
// Never send a buffer ID to an engine that did not confirm VFS support.
function csm_audio_vfs_version() { return 1129532673; } // 0x43534D01

function csm_custom_audio_ready()
{
    var version = csm_audio_vfs_version();
    return precise_audio_get_length(version) == -version;
}

function csm_audio_release_version() { return 1129532674; } // 0x43534D02

// Free the Custom engine's decoded chart PCM. The next load frees it too;
// this releases it when gameplay ends and the menu keeps GameMaker audio.
function csm_audio_release()
{
    if (!csm_custom_audio_ready()) return false;
    precise_audio_load_sound(0, csm_audio_release_version());
    return true;
}

function csm_chart_bind_source(_id, _source)
{
    global.csm_active_chart = undefined;
    if (_source == undefined) return;
    var useGM = variable_global_exists("op_use_gamemaker_audio") && global.op_use_gamemaker_audio;
    // Stock Custom audio cannot load CSM streams. Do not change the setting.
    if (!useGM && _source.kind == "disk") useGM = !csm_custom_audio_ready();
    global.csm_active_chart = { chart_id: _id, source: _source, use_gamemaker: useGM };
}

function csm_use_gamemaker_audio()
{
    if (variable_global_exists("csm_active_chart") && global.csm_active_chart != undefined)
        return global.csm_active_chart.use_gamemaker;
    return global.op_use_gamemaker_audio;
}

function csm_chart_active(_id)
{
    if (!variable_global_exists("csm_active_chart")) return undefined;
    var active = global.csm_active_chart;
    if (active == undefined || active.chart_id != _id) return undefined;
    return active.source;
}

function csm_chart_clear_source()
{
    global.csm_active_chart = undefined;
}

function CsmDiskChartSource(_root) constructor
{
    kind = "disk";
    root = is_string(_root) ? vs_songstore_dir_prefix(_root) : "";

    static full_path = function(_name)
    {
        var rel = csm_chart_relpath(_name);
        return rel == undefined || root == "" ? undefined : root + rel;
    };

    static exists = function(_name)
    {
        var path = full_path(_name);
        return path != undefined && file_exists(path);
    };

    static list = function(_dir = "", _directories = false)
    {
        var rel = _dir == "" ? "" : csm_chart_relpath(_dir);
        var out = [];
        if (rel == undefined || root == "") return out;
        var dir = root + (rel == "" ? "" : rel + "/");
        if (!directory_exists(dir)) return out;
        var name = file_find_first(dir + "*", 16);
        while (name != "")
        {
            if (name != "." && name != ".." && directory_exists(dir + name) == _directories) array_push(out, name);
            name = file_find_next();
        }
        file_find_close();
        array_sort(out, true);
        return out;
    };

    static read_buffer = function(_name)
    {
        var path = full_path(_name);
        if (path == undefined || !file_exists(path)) return -1;
        var buf = buffer_load(path);
        if (buffer_exists(buf)) return buf;
        return read_text(_name) == "" ? buffer_create(1, buffer_fixed, 1) : -1;
    };

    static read_text = function(_name)
    {
        var path = full_path(_name);
        if (path == undefined || !file_exists(path)) return undefined;
        var buf = buffer_load(path);
        if (!buffer_exists(buf))
        {
            // Some runners cannot create a buffer for a zero-byte file.
            var f = file_text_open_read(path);
            if (f < 0) return undefined;
            var empty = file_text_eof(f);
            file_text_close(f);
            return empty ? "" : undefined;
        }
        var result = csm_chart_buffer_text(buf, buffer_get_size(buf));
        buffer_delete(buf);
        return result;
    };

    static file_size = function(_name)
    {
        var path = full_path(_name);
        if (path == undefined || !file_exists(path)) return -1;
        var buf = buffer_load(path);
        if (!buffer_exists(buf)) return read_text(_name) == "" ? 0 : -1;
        var bytes = buffer_get_size(buf);
        buffer_delete(buf);
        return bytes;
    };

    static sha256 = function(_name)
    {
        var path = full_path(_name);
        return path != undefined && file_exists(path) ? string_lower(vs_integrity_file(path)) : "";
    };

    static load_sprite = function(_name, _frames, _removeback, _smooth, _x, _y)
    {
        var path = full_path(_name);
        return path != undefined && file_exists(path) ? sprite_add(path, _frames, _removeback, _smooth, _x, _y) : -1;
    };
}

function CsmMemoryChartSource(_sprite_loader = undefined) constructor
{
    kind = "memory";
    entries = {};
    directories = {};
    names = [];
    sealed = false;
    closed = false;
    sprite_loader = _sprite_loader;

    static add = function(_name, _buffer, _size, _sha)
    {
        if (closed || sealed || !is_string(_name) || csm_chart_relpath(_name) != _name) return false;
        if (!is_numeric(_size) || _size < 0 || floor(_size) != _size) return false;
        if (_size == 0 ? _buffer != -1 : (!buffer_exists(_buffer) || buffer_get_size(_buffer) != _size)) return false;
        var key = string_lower(_name);
        if (struct_exists(entries, key) || struct_exists(directories, key)) return false;
        var parents = [];
        var parent = key;
        var slash = string_last_pos("/", parent);
        while (slash > 0)
        {
            parent = string_copy(parent, 1, slash - 1);
            if (struct_exists(entries, parent)) return false;
            array_push(parents, parent);
            slash = string_last_pos("/", parent);
        }
        for (var i = 0; i < array_length(parents); i++) variable_struct_set(directories, parents[i], true);
        variable_struct_set(entries, key, { buf: _buffer, size: _size, digest: _sha });
        array_push(names, _name);
        return true;
    };

    static seal = function()
    {
        if (closed) return false;
        array_sort(names, true);
        sealed = true;
        return true;
    };

    static entry = function(_name)
    {
        var rel = csm_chart_relpath(_name);
        return closed || !sealed || rel == undefined ? undefined : variable_struct_get(entries, string_lower(rel));
    };

    static exists = function(_name) { return entry(_name) != undefined; };

    static list = function(_dir = "", _directories = false)
    {
        var out = [];
        var rel = _dir == "" ? "" : csm_chart_relpath(_dir);
        if (closed || !sealed || rel == undefined) return out;
        var prefix = rel == "" ? "" : string_lower(rel) + "/";
        var seen = {};
        for (var i = 0; i < array_length(names); i++)
        {
            var name = names[i];
            if (!string_starts_with(string_lower(name), prefix)) continue;
            var leaf = string_delete(name, 1, string_length(prefix));
            var slash = string_pos("/", leaf);
            if ((slash > 0) != _directories) continue;
            if (slash > 0) leaf = string_copy(leaf, 1, slash - 1);
            var key = string_lower(leaf);
            if (struct_exists(seen, key)) continue;
            variable_struct_set(seen, key, true);
            array_push(out, leaf);
        }
        array_sort(out, true);
        return out;
    };

    static read_buffer = function(_name)
    {
        var node = entry(_name);
        if (node == undefined) return -1;
        var buf = buffer_create(max(1, node.size), buffer_fixed, 1);
        if (!buffer_exists(buf)) return -1;
        if (node.size > 0) buffer_copy(node.buf, 0, node.size, buf, 0);
        return buf;
    };

    static read_text = function(_name)
    {
        var node = entry(_name);
        return node == undefined ? undefined : csm_chart_buffer_text(node.buf, node.size);
    };

    static file_size = function(_name)
    {
        var node = entry(_name);
        return node == undefined ? -1 : node.size;
    };

    static sha256 = function(_name)
    {
        var node = entry(_name);
        return node == undefined ? "" : node.digest;
    };

    static load_sprite = function(_name, _frames, _removeback, _smooth, _x, _y)
    {
        var node = entry(_name);
        if (node == undefined || node.size == 0) return -1;
        var loader = sprite_loader == undefined ? csm_vfs_image_load_sprite : sprite_loader;
        return loader(node.buf, node.size, _frames, _removeback, _smooth, _x, _y);
    };

    static close = function()
    {
        if (closed) return;
        for (var i = 0; i < array_length(names); i++)
        {
            var node = variable_struct_get(entries, string_lower(names[i]));
            if (node.buf >= 0) buffer_delete(node.buf);
        }
        entries = {};
        directories = {};
        names = [];
        closed = true;
    };
}

function csm_chart_uses_gamemaker_audio()
{
    return vs_live_use_gamemaker_audio();
}

global.csm_chart_resources = { version: 1, active: csm_chart_active,
    uses_gamemaker_audio: csm_chart_uses_gamemaker_audio };
