// Same semantics as upstream parse_extra_value (3.4.0) and the game's own
// copy: short keys t/b/v/s as strings, values kept as trimmed strings.
// Renamed because the game already defines parse_extra_value and VSOL must
// not shadow it.
function parse_custom_extra_value(arg0)
{
    if (arg0 == "")
        return 404;

    var d = {};
    var extraList = string_split(arg0, "|");

    for (var i = 0; i < array_length(extraList); i++)
    {
        var extraData = extraList[i];
        var arrKeyVal = string_split(extraData, ":");
        if (array_length(arrKeyVal) < 2) continue;
        var key = string_trim(arrKeyVal[0]);
        var val = (arrKeyVal[1] == "undefined") ? undefined : string_trim(arrKeyVal[1]);
        variable_struct_set(d, key, val);
    }

    return d;
}

function load_text_chart(path, diff, _source = undefined, _entry = undefined, _with_mods = true)
{
    var source = _source == undefined ? new CsmDiskChartSource(vs_csm_norm_dir(path)) : _source;
    var entry = _entry;
    if (entry == undefined && source.kind == "disk")
    {
        var picked = vs_csm_pick_diff_file(source.root, diff);
        if (picked == undefined)
        {
            vs_csm_play_log("no .vsc in " + source.root + " want=" + string(diff));
            return vs_csm_empty_chart();
        }
        entry = filename_name(picked.path);
        diff = picked.diff;
    }
    if (entry == undefined) entry = string(diff) + ".vsc";
    var text = source.read_text(entry);
    if (text == undefined) return vs_csm_empty_chart();
    var modDefinition = undefined;
    if (_with_mods)
    {
        try { modDefinition = load_text_mods(path, diff, source); }
        catch (_m) { vs_csm_play_log("vsm fail " + string(diff) + " " + string(_m)); }
    }
    return vs_csm_parse_chart_lines(csm_chart_text_lines(text), modDefinition, entry);
}

function vs_csm_parse_chart_lines(lines, modDefinition, source)
{
    var notes = [];
    var skipped = 0;
    for (var i = 0; i < array_length(lines); i++)
    {
        var parts = split_string(",", lines[i], false);
        if (array_length(parts) < 3)
            continue;
        var time = vs_csm_safe_real(parts[0], undefined);
        var type = vs_csm_safe_real(parts[1], undefined);
        var lane = vs_csm_safe_real(parts[2], undefined);
        if (time == undefined || type == undefined || lane == undefined)
        {
            skipped += 1;
            continue;
        }
        var extra = {};
        var modExtra = {};
        if (array_length(parts) > 4 && string(parts[4]) != "")
        {
            modExtra = parse_custom_extra_value(parts[4]);
            if (!is_struct(modExtra)) modExtra = {};
        }
        if (array_length(parts) > 3)
        {
            if (type == 2)
            {
                extra = vs_csm_note_extra_set(vs_csm_safe_real(parts[3], time));
            }
            else if (type == 3)
            {
                var parsedExtra = parse_custom_extra_value(parts[3]);
                var bpmv = vs_csm_note_extra_get(parsedExtra, "b", 0);
                extra = vs_csm_note_extra_set(bpmv);
            }
            else
            {
                extra = parts[3];
            }
        }

        array_push(notes,
        {
            time: time,
            type: type,
            lane: lane,
            extra: extra,
            modExtra: modExtra
        });
    }

    array_sort(notes, function(a, b)
    {
        return a.time - b.time;
    });
    vs_csm_play_log("loaded " + source + " notes=" + string(array_length(notes)) + " skip=" + string(skipped));
    return
    {
        notes: notes,
        mods: modDefinition
    };
}
