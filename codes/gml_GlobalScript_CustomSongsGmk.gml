// Vendored from Custom Songs Mod (upstream: ~/Scraps/vividstasis_re/vsmlmods/vsCSM).
// Retains CSM's path + difficulty lookup and GLOBAL.vsm fallback.
// Resolve handler names once the gameplay gimmick object exists.
// Disk and Download Play share this bound. A single range can generate
// many modifiers, and loadMods creates an instance per declared proxy.
enum VS_CSM_VSM { MAX_ENTRIES = 100000 }

// Text .vsm is untrusted. Reject a file that would expand without bound or
// name an object/proxy the game cannot schedule before the shared parser runs.
function vs_csm_mods_valid(_lines)
{
    if (!is_array(_lines)) return false;
    var expanded = 0;
    var proxyCount = 0;
    var highestProxy = -1;
    var mpf = false;
    try
    {
        for (var i = 0; i < array_length(_lines); i++)
        {
            var line = string_trim(_lines[i]);
            if (line == "") continue;
            if (line == "mpf") { mpf = true; continue; }
            if (string_starts_with(line, "!"))
            {
                var header = vs_csm_mod_header(line);
                if (header == undefined) return false;
                var key = header.key;
                var value = header.value;
                if (key == "obj")
                {
                    var obj = asset_get_index(value);
                    if (!object_exists(obj) || (obj != obj_base_gimmick && !object_is_ancestor(obj, obj_base_gimmick))) return false;
                }
                if (key == "proxies")
                {
                    proxyCount = real(value);
                    if (!(proxyCount >= 0 && proxyCount <= VS_CSM_VSM.MAX_ENTRIES && proxyCount == floor(proxyCount))) return false;
                }
                continue;
            }
            var fields = string_split(line, ",");
            if (mpf)
            {
                if (array_length(fields) != 3 || fields[2] == "" || real(fields[1]) < real(fields[0])) return false;
                continue;
            }
            if (array_length(fields) != 7) return false;
            var span = vs_csm_mod_beat_range(fields[0]);
            if (span == undefined) return false;
            expanded += 1 + floor((span.last - span.first) / span.step);
            if (expanded > VS_CSM_VSM.MAX_ENTRIES) return false;
            var proxy = real(fields[6]);
            if (!(proxy >= -1 && proxy == floor(proxy))) return false;
            highestProxy = max(highestProxy, proxy);
            if (!(real(fields[1]) >= 0)) return false;
        }
    }
    catch (_e) { return false; }
    return highestProxy < proxyCount;
}

// No sidecar is valid. An existing sidecar that cannot load is a separate result.
function vs_csm_read_text_mods(_source, _diff)
{
    var name = csm_chart_mod_name(_source, _diff);
    if (name == undefined) return { mods: undefined, error: "" };
    if (csm_chart_playback_text_too_large(_source, name))
        return { mods: undefined, error: "Chart modifier file exceeds 2 MiB: " + name };
    try
    {
        var raw = _source.read_text(name);
        if (raw != undefined)
        {
            var mods = vs_csm_parse_mod_lines(csm_chart_text_lines(raw));
            if (mods != undefined) return { mods: mods, error: "" };
        }
    }
    catch (_m) { vs_csm_play_log("vsm fail " + name + " " + string(_m)); }
    return { mods: undefined, error: "Could not load chart modifiers: " + name };
}

function load_text_mods(path, diff, _source = undefined)
{
    var source = _source == undefined ? new CsmDiskChartSource(path) : _source;
    var result = vs_csm_read_text_mods(source, diff);
    if (result.error != "") vs_csm_play_log(result.error);
    return result.mods;
}

function vs_csm_parse_mod_lines(lines)
{
    if (!vs_csm_mods_valid(lines))
    {
        vs_csm_play_log("Invalid text modifier data");
        return undefined;
    }
    var modsDefinition = { vs_text: true, data: { proxies: 0, obj: "obj_base_gimmick" }, mods: [], perFrame: [] };
    var mode = "mods";
    for (var row = 0; row < array_length(lines); row++)
    {
        var line = string_trim(lines[row]);
        
        if (line == "")
            continue;

        if (line == "mpf")
        {
            mode = "mpf";
            continue;
        }
        
        if (string_starts_with(line, "!"))
        {
            var header = vs_csm_mod_header(line);
            variable_struct_set(modsDefinition.data, header.key, header.value);
            continue;
        }
        if (mode == "mods")
        {
            var parts = string_split(line, ",");
            var dur = parts[1];
            var ease = string_trim(parts[2]);
            var from = parts[3];
            var to = parts[4];
            var modName = string_trim(parts[5]);
            var proxy = parts[6];
            var span = vs_csm_mod_beat_range(parts[0]);
            
            if (from == "_")
                from = "573613";
            
            if (to == "_")
                to = "573613";
            
            for (var i = span.first; i <= span.last; i += span.step)
            {
                // Bound the actual expansion even if floating-point rounding
                // changes the estimate or the step stops advancing.
                if (array_length(modsDefinition.mods) >= VS_CSM_VSM.MAX_ENTRIES || i + span.step <= i)
                {
                    vs_csm_play_log("Text modifier expansion exceeds the playback limits");
                    return undefined;
                }
                var ms = 
                {
                    b: i,
                    d: real(dur),
                    v1: real(from),
                    v2: real(to),
                    m: modName,
                    p: real(proxy)
                };
                ms.w = struct_get(global.mod_weight, ms.m);
                ms.e = struct_get(global.eases, ease);
                ms.ig = struct_exists(global.mods, ms.m);
                array_push(modsDefinition.mods, ms);
            }
        }
        else if (mode == "mpf")
        {
            var parts = string_split(line, ",");
            var m = 
            {
                b: real(parts[0]),
                e: real(parts[1]),
                fn_name: string_trim(parts[2])
            };
            array_push(modsDefinition.perFrame, m);
        }
    }

    return modsDefinition;
}

// CSM and Custom Gimmicks identify text modifiers by name. The stock
// scheduler also needs mi. Bind against the actual object's registry, not
// the temporary parser object, because extras can register after cc exists.
function vs_csm_bind_text_mods(_mods, _proxyCount, _extraMods)
{
    var bound = [];
    var skipped = 0;
    for (var i = 0; i < array_length(_mods); i++)
    {
        var entry = _mods[i];
        var index = variable_struct_get(global.mods, entry.m);
        entry.ig = index != undefined;
        if (!entry.ig) index = variable_struct_get(_extraMods, entry.m);
        // Stock addExtraMod uses a bitwise flag and can return an int64 ID.
        if (!is_numeric(index) || index < 0 || entry.e == undefined || entry.p != floor(entry.p)
            || (entry.p >= 0 && entry.p >= real(_proxyCount)))
        {
            skipped++;
            continue;
        }
        entry.mi = index;
        array_push(bound, entry);
    }
    if (skipped > 0) vs_csm_play_log("Skipped " + string(skipped) + " unresolved text modifiers");
    return bound;
}

function vs_csm_bind_text_mpf(_entries, _funcs)
{
    var bound = [];
    for (var i = 0; i < array_length(_entries); ++i)
    {
        var entry = _entries[i];
        var handler = variable_struct_get(_funcs, entry.fn_name);
        if (handler == undefined) continue;
        array_push(bound, { b: entry.b, e: entry.e, f: handler });
    }
    return bound;
}

// Only the first colon separates the key from the value. Section labels can
// contain more colons or have an empty value.
function vs_csm_mod_header(_line)
{
    var sep = string_pos(":", _line);
    if (sep < 3) return undefined;
    var key = string_trim(string_copy(_line, 2, sep - 2));
    if (key == "") return undefined;
    return { key: key, value: string_trim(string_delete(_line, 1, sep)) };
}

function vs_csm_mod_beat_range(_text)
{
    var span = string_trim(_text);
    // Accept start:end:step, start(:end:step), and start(end:step).
    var open = string_pos("(", span);
    if (open > 0)
    {
        if (open < 2 || !string_ends_with(span, ")")) return undefined;
        var rest = string_trim(string_copy(span, open + 1, string_length(span) - open - 1));
        if (string_pos("(", rest) > 0 || string_pos(")", rest) > 0) return undefined;
        if (string_starts_with(rest, ":")) rest = string_delete(rest, 1, 1);
        span = string_copy(span, 1, open - 1) + ":" + rest;
    }
    var beats = string_split(span, ":");
    var count = array_length(beats);
    if (count < 1 || count > 3) return undefined;
    for (var i = 0; i < count; ++i)
        if (string_trim(beats[i]) == "") return undefined;
    var first = real(beats[0]);
    var last = count > 1 ? real(beats[1]) : first;
    var step = count > 2 ? real(beats[2]) : 1;
    if (!(step > 0 && !is_infinity(step) && first >= -10000 && last <= 25000 && last >= first && first + step > first)) return undefined;
    return { first: first, last: last, step: step };
}
