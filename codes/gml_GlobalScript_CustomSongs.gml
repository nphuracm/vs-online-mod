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
    var text = csm_chart_read_playback_text(source, entry);
    if (text == undefined) return vs_csm_empty_chart();
    var modDefinition = _with_mods ? load_text_mods(path, diff, source) : undefined;
    var chart = vs_csm_parse_chart_lines(csm_chart_text_lines(text), modDefinition, entry);
    if (source.kind == "memory" && !vs_csm_bounded_chart_valid(chart))
    {
        vs_csm_play_log("Chart outside playback limits: " + entry);
        return vs_csm_empty_chart();
    }
    return chart;
}

// Bound the engine work for a chart from a remote source.
function vs_csm_bounded_chart_valid(_chart)
{
    var notes = _chart.notes;
    if (array_length(notes) > 60000) return false;
    var hits = 0;
    for (var i = 0; i < array_length(notes); ++i)
    {
        var n = notes[i];
        if (!(n.time >= -60000 && n.time <= 660000) || n.type != floor(n.type) || n.lane != floor(n.lane)) return false;
        switch (n.type)
        {
            case 0: case 2: case 6:
                if (n.lane < 0 || n.lane >= 4) return false;
                hits++;
                if (n.type == 2)
                {
                    var hold = vs_csm_note_extra_get(n.extra, 1, undefined);
                    // The game accepts holds that end before their start.
                    if (hold == undefined || !(hold >= -60000 && hold <= 660000)) return false;
                }
                break;
            case 1: case 7: case 8:
                if (n.lane < 0 || n.lane >= 3) return false;
                hits++;
                break;
            case 3:
                var bpm = real(vs_csm_note_extra_get(n.extra, 1, 0));
                if (!(bpm > 0 && bpm <= 2000)) return false;
                break;
        }
    }
    return hits > 0;
}

function vs_csm_parse_chart_lines(lines, modDefinition, source)
{
    var notes = [];
    var ordered = true;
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

        var count = array_length(notes);
        if (count > 0 && time < notes[count - 1].time) ordered = false;
        array_push(notes,
        {
            sourceRow: i,
            time: time,
            type: type,
            lane: lane,
            extra: extra,
            modExtra: modExtra
        });
    }

    // LoadSong applies BPM changes in sequence. A hold at the same time
    // must stay on the same side of that change as in the server's stable sort.
    if (!ordered)
    {
        array_sort(notes, function(a, b)
        {
            if (a.time == b.time) return a.sourceRow - b.sourceRow;
            return sign(a.time - b.time);
        });
    }
    vs_csm_play_log("loaded " + source + " notes=" + string(array_length(notes)) + " skip=" + string(skipped));
    return
    {
        notes: notes,
        mods: modDefinition
    };
}
