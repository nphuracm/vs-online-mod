// Custom Courses Mod format: an array of course definitions per JSON file.
function vs_courses_local_catalog()
{
    var roots = ["Custom Courses/"];
    var install = vs_csm_steam_root();
    if (install != "") array_push(roots, install + "Custom Courses/");
    var cards = [], seen = {};
    for (var r = 0; r < array_length(roots); ++r)
    {
        var root = roots[r];
        if (!directory_exists(root)) continue;
        var files = vs_songstore_list_names(root, false);
        array_sort(files, true);
        for (var i = 0; i < array_length(files); ++i)
        {
            var name = files[i];
            if (!string_ends_with(string_lower(name), ".json")) continue;
            var rows = vs_csm_read_json_file(root + name);
            if (!is_array(rows))
            {
                vs_csm_play_log("Custom Courses: expected a JSON array in " + name);
                continue;
            }
            for (var j = 0; j < array_length(rows); ++j)
            {
                var card = vs_courses_parse_local(rows[j]);
                if (card == undefined) vs_csm_play_log("Custom Courses: invalid entry " + string(j + 1) + " in " + name);
                else if (!struct_exists(seen, card.revisionId))
                {
                    variable_struct_set(seen, card.revisionId, true);
                    array_push(cards, card);
                }
            }
        }
    }
    return cards;
}

function vs_courses_local_units(_value, _min, _max)
{
    return vs_course_is_number(_value) && _value >= _min && _value <= _max;
}

function vs_courses_local_gauge(_entry)
{
    // Optional fixed-point VSOL rules. Legacy files need no new fields.
    var rules = struct_get_fallback(_entry, "gauge", undefined);
    if (rules != undefined)
    {
        if (!is_struct(rules)) return undefined;
        var life_max = struct_get_fallback(rules, "maxLife", undefined);
        var initial = struct_get_fallback(rules, "startLife", undefined);
        var recovery = struct_get_fallback(rules, "recovery", undefined);
        var deltas = struct_get_fallback(rules, "deltas", undefined);
        if (!vs_courses_local_units(life_max, 1, 100000) || !vs_courses_local_units(initial, 1, life_max) ||
            !vs_courses_local_units(recovery, 0, 100000) || !is_array(deltas) || array_length(deltas) != 5)
            return undefined;
        for (var i = 0; i < 5; ++i)
            if (!vs_courses_local_units(deltas[i], -100000, 100000) || floor(deltas[i]) != deltas[i]) return undefined;
        if (floor(life_max) != life_max || floor(initial) != initial || floor(recovery) != recovery) return undefined;
        return vs_course_rules(life_max, initial, recovery, deltas);
    }
    var horizonStyle = struct_get_fallback(_entry, "horizon_style", false);
    if (!is_bool(horizonStyle) && !vs_courses_local_units(horizonStyle, 0, 1)) return undefined;
    if (!horizonStyle)
    {
        var classic = vs_course_rules(10000, 10000, 0, []);
        classic.classic = true;
        return classic;
    }
    var horizonLife = struct_get_fallback(_entry, "life", 100);
    var regen = struct_get_fallback(_entry, "regen", 0);
    var charges = struct_get_fallback(_entry, "gauge_amts", undefined);
    var limit = infinity / 100;
    if (!vs_courses_local_units(horizonLife, 0, limit) || horizonLife == 0 ||
        !vs_courses_local_units(regen, 0, limit) || !is_array(charges) || array_length(charges) != 4) return undefined;
    var horizonDeltas = [0];
    for (var i = 0; i < 4; ++i)
    {
        if (!vs_courses_local_units(charges[i], -limit, limit)) return undefined;
        array_push(horizonDeltas, -charges[i] * 100);
    }
    var horizon = vs_course_rules(horizonLife * 100, horizonLife * 100, regen * 100, horizonDeltas);
    horizon.horizon = true;
    return horizon;
}

function vs_courses_parse_local(_entry)
{
    if (!is_struct(_entry)) return undefined;
    var key = struct_get_fallback(_entry, "course_id", undefined);
    var title = struct_get_fallback(_entry, "name", undefined);
    var author = struct_get_fallback(_entry, "author", "Local file");
    var description = struct_get_fallback(_entry, "description", "");
    var hide = struct_get_fallback(_entry, "hide_info", false);
    var songs = struct_get_fallback(_entry, "songs", undefined);
    if (!is_string(key) || string_trim(key) == "" || !is_string(title) || string_trim(title) == "" ||
        !is_string(author) || !is_string(description) ||
        (!is_bool(hide) && !vs_courses_local_units(hide, 0, 1)) ||
        !is_array(songs) || array_length(songs) == 0) return undefined;
    var gauge = vs_courses_local_gauge(_entry);
    if (gauge == undefined) return undefined;
    var pins = [], jackets = [], duration = 0, lineup = [];
    var slots = vs_lobby_wp_difficulties();
    for (var i = 0; i < array_length(songs); ++i)
    {
        var pair = songs[i];
        if (!is_array(pair) || array_length(pair) != 2 || !vs_lobby_wp_has_slot(pair[1])) return undefined;
        var cid = pair[0], slot = pair[1];
        if (!is_string(cid) || cid == "" || string_pos("/", cid) > 0 || csm_chart_relpath(cid) != cid) return undefined;
        var row = vs_course_stock_row(cid);
        var community = row == undefined;
        if (community) row = vs_course_community_row(cid);
        // Match the original mod's documented behavior for uninstalled songs.
        if (row == undefined) continue;
        var display = struct_get_fallback(row, "difficulty_display_" + string(slot + 1), "");
        var label = slots[slot];
        if (slot == 3 && struct_exists(row, "enc_data") && !struct_get_fallback(row.enc_data, "hide_backstage", false))
            label = "BACKSTAGE";
        var audio = song_get_info(row, "audio_id", slot);
        var seconds = vs_csm_asset_ok_audio(audio) ? max(0, audio_sound_length(audio)) : 0;
        duration += seconds;
        array_push(pins, { cid: cid, slot: slot, difficulty: slots[slot], label: label, display: display,
            name: song_get_info(row, "name", slot), seconds: seconds, localChart: true, community: community });
        array_push(jackets, { chartSlug: cid, slot: slot, stock: !community, installed: true });
        array_push(lineup, [cid, slot, community]);
    }
    var revision = "local/" + vs_integrity_string(json_stringify([_entry, lineup]));
    var available = array_length(pins) > 0;
    var definition = { id: key, revisionId: revision, title: title, author: author,
        description: description, gauge: gauge, stages: pins, ranked: false, available: available, hideInfo: hide };
    return { id: key, revisionId: revision, title: title, description: description,
        localCourse: definition, localBestKey: revision, bestKnown: true, available: available,
        jackets: jackets, durationMs: round(duration * 1000), stageCount: array_length(pins), art: undefined };
}
