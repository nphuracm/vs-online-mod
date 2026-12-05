// Vendored from Custom Songs Mod (upstream: ~/Scraps/vividstasis_re/vsmlmods/vsCSM).
// Retains CSM's path + difficulty lookup and GLOBAL.vsm fallback.
// Resolve handler names once the gameplay gimmick object exists.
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
                var header = string_split(string_delete(line, 1, 1), ":");
                if (array_length(header) != 2) return false;
                var key = string_trim(header[0]);
                var value = string_trim(header[1]);
                if (key == "obj")
                {
                    var obj = asset_get_index(value);
                    if (!object_exists(obj) || (obj != obj_base_gimmick && !object_is_ancestor(obj, obj_base_gimmick))) return false;
                }
                if (key == "proxies")
                {
                    proxyCount = real(value);
                    if (!(proxyCount >= 0 && proxyCount <= 256 && proxyCount == floor(proxyCount))) return false;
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
            var beats = string_split(fields[0], ":");
            var first = real(beats[0]);
            var last = array_length(beats) > 1 ? real(beats[1]) : first;
            var increment = array_length(beats) > 2 ? real(beats[2]) : 1;
            if (!(increment > 0 && first >= -10000 && last <= 25000 && last >= first && first + increment > first)) return false;
            expanded += 1 + floor((last - first) / increment);
            if (expanded > 12000) return false;
            var proxy = real(fields[6]);
            if (proxy < -1 || proxy != floor(proxy) || proxy >= 256) return false;
            highestProxy = max(highestProxy, proxy);
            if (!(real(fields[1]) >= 0)) return false;
        }
    }
    catch (_e) { return false; }
    return highestProxy < proxyCount;
}

function load_text_mods(path, diff, _source = undefined)
{
    var source = _source == undefined ? new CsmDiskChartSource(path) : _source;
    var lines = csm_chart_mod_lines(source, diff);
    return lines == undefined ? undefined : vs_csm_parse_mod_lines(lines);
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
            var parts = string_split(string_copy(line, 2, string_length(line) - 1), ":");
            var key = string_trim(parts[0]);
            var value = string_trim(parts[1]);
            variable_struct_set(modsDefinition.data, key, value);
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
            var beatParts = string_split(parts[0], ":");
            var beatStart = real(beatParts[0]);
            var beatEnd = beatStart;
            var beatInc = 1;
            
            if (array_length(beatParts) > 1)
                beatEnd = real(beatParts[1]);
            
            if (array_length(beatParts) > 2)
                beatInc = real(beatParts[2]);
            
            if (from == "_")
                from = "573613";
            
            if (to == "_")
                to = "573613";
            
            for (var i = beatStart; i <= beatEnd; i += beatInc)
            {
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
