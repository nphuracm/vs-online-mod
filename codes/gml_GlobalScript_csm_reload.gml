function csm_reload_collect_row(_row, _assets)
{
    var jacket = struct_get_fallback(_row, "jacket", -1);
    var audio = struct_get_fallback(_row, "audio_id", -1);
    var preview = struct_get_fallback(_row, "preview_id", -1);
    if (jacket != undefined && jacket != -1 && jacket != song_generic) variable_struct_set(_assets.sprites, string(jacket), jacket);
    if (audio != undefined && audio != -1) variable_struct_set(_assets.streams, string(audio), audio);
    if (preview != undefined && preview != -1) variable_struct_set(_assets.streams, string(preview), preview);
}

function csm_reload_collect(_assets)
{
    var lists = [global.song_list, global.shatter_list];
    for (var j = 0; j < array_length(lists); j++)
    {
        if (!is_array(lists[j])) continue;
        for (var i = 0; i < array_length(lists[j]); i++)
        {
            var row = lists[j][i];
            if (!is_struct(row) || !struct_get_fallback(row, "is_custom", false)) continue;
            csm_reload_collect_row(row, _assets);
            var enc = struct_get_fallback(row, "enc_data", undefined);
            if (is_struct(enc)) csm_reload_collect_row(enc, _assets);
        }
    }
}

function csm_reload_release(_assets, _keep)
{
    var ids = struct_get_names(_assets.streams);
    for (var i = 0; i < array_length(ids); i++)
    {
        var key = ids[i];
        if (struct_exists(_keep.streams, key)) continue;
        var snd = variable_struct_get(_assets.streams, key);
        try { if (audio_is_playing(snd)) audio_stop_sound(snd); } catch (_e) {}
        try { audio_destroy_stream(snd); } catch (_e) {}
    }
    ids = struct_get_names(_assets.sprites);
    for (var i = 0; i < array_length(ids); i++)
    {
        var key = ids[i];
        if (struct_exists(_keep.sprites, key)) continue;
        var sprite = variable_struct_get(_assets.sprites, key);
        if (sprite_exists(sprite)) sprite_delete(sprite);
    }
}

function csm_reload_song_key(_song)
{
    if (!is_struct(_song)) return "";
    if (!struct_get_fallback(_song, "is_custom", false)) return "stock:" + string(_song.song_id);
    var path = struct_get_fallback(_song, "chart_load_dir", struct_get_fallback(_song, "chart_path", ""));
    return "custom:" + string_lower(string_replace_all(path, "\\", "/"));
}

function csm_reload_favourites(_old_songs, _old_favourites)
{
    if (!is_array(_old_songs) || !is_array(_old_favourites)) return;
    var indexes = {};
    for (var i = 0; i < array_length(global.song_list); i++)
    {
        var key = csm_reload_song_key(global.song_list[i]);
        if (key != "") variable_struct_set(indexes, key, i);
    }
    var next = [];
    for (var i = 0; i < array_length(_old_favourites); i++)
    {
        var idx = _old_favourites[i];
        if (!is_numeric(idx) || idx < 0 || idx >= array_length(_old_songs) || idx != floor(idx)) continue;
        var target = variable_struct_get(indexes, csm_reload_song_key(_old_songs[idx]));
        if (target != undefined && !array_contains(next, target)) array_push(next, target);
    }
    global.favourite_songs = next;
}

function csm_reload_save_favourites()
{
    if (!variable_global_exists("profile_file") || !is_array(global.favourite_songs)) return;
    var saved = "";
    for (var i = 0; i < array_length(global.favourite_songs); i++)
        saved += (i == 0 ? "" : ",") + string(global.favourite_songs[i]);
    ini_open(global.profile_file);
    ini_write_string("profile", "favourite_songs", saved);
    ini_close();
}

function csm_reload_library()
{
    if (instance_exists(cc) || instance_exists(o_transitionsong) || instance_exists(o_2023results)) return false;
    var globals = ["song_list", "shatter_list", "shatter_order", "song_packs", "custom_song_packs", "highscores",
        "song_courses", "course_order", "horizon_course_order", "valid_song_ids", "daily_boost_songs", "unlocked_songs",
        "highscores_at_load", "favourite_songs", "event_nodes", "has_seen_warnings", "unlock_times"];
    var snapshot = {};
    for (var i = 0; i < array_length(globals); i++)
        if (variable_global_exists(globals[i])) variable_struct_set(snapshot, globals[i], variable_global_get(globals[i]));
    var old_assets = { sprites: {}, streams: {} };
    var new_assets = { sprites: {}, streams: {} };
    csm_reload_collect(old_assets);
    try
    {
        load_song_information();
        // Highscore loading rebuilds shatters a second time.
        csm_reload_collect(new_assets);
        load_highscores();
        process_song_unlocks();
        csm_reload_favourites(struct_get_fallback(snapshot, "song_list", undefined), struct_get_fallback(snapshot, "favourite_songs", undefined));
        create_song_packs();
        csm_reload_save_favourites();
    }
    catch (_e)
    {
        csm_reload_collect(new_assets);
        var names = struct_get_names(snapshot);
        for (var i = 0; i < array_length(names); i++) variable_global_set(names[i], variable_struct_get(snapshot, names[i]));
        csm_reload_release(new_assets, old_assets);
        show_debug_message("CSM: custom song reload failed: " + string(_e));
        return false;
    }
    var keep = { sprites: {}, streams: {} };
    csm_reload_collect(keep);
    // Put intermediate handles in the same discard set to free each handle once.
    var names = struct_get_names(new_assets.streams);
    for (var i = 0; i < array_length(names); i++) variable_struct_set(old_assets.streams, names[i], variable_struct_get(new_assets.streams, names[i]));
    names = struct_get_names(new_assets.sprites);
    for (var i = 0; i < array_length(names); i++) variable_struct_set(old_assets.sprites, names[i], variable_struct_get(new_assets.sprites, names[i]));
    if (variable_global_exists("loadaudio") && struct_exists(old_assets.streams, string(global.loadaudio))) global.loadaudio = music_chart_desparola;
    if (variable_global_exists("loadjacket") && struct_exists(old_assets.sprites, string(global.loadjacket))) global.loadjacket = song_generic;
    csm_chart_clear_source();
    csm_reload_release(old_assets, keep);
    return true;
}

// The previous pack and song indexes may now point to removed rows.
function csm_reload_reset_selection()
{
    global.last_freeplay_pack = 0;
    global.last_freeplay_index = 0;
    global.last_freeplay_song = 0;
    global.last_freeplay_song_diff = 0;
    global.force_song_select = -1;
    if (variable_global_exists("last_boundaryshatter_song")) global.last_boundaryshatter_song = 0;
}

function csm_reload_menu_action(_reload = undefined)
{
    var ok = _reload == undefined ? csm_reload_library() : _reload();
    if (ok) csm_reload_reset_selection();
    if (ok) play_se(select);
    return 0;
}
