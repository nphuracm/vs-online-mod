function vs_courses_check_next()
{
    var ordinal = array_length(prepared);
    var pin = course.stages[ordinal];
    var result = vs_courses_check_chart(pin);
    array_push(prepared, result);
    if (result.reason != "")
    {
        array_push(chart_issues, { ordinal: ordinal + 1, stage: result });
        if (result.action != "") action_count++;
    }
}

function vs_courses_check_chart(_pin)
{
    var stage = { pin: _pin, name: struct_get_fallback(_pin, "name", "Unavailable chart"),
        community: false, song: undefined, audio: -1, path: "", reason: "", action: "" };
    if (struct_get_fallback(_pin, "redacted", false))
    {
        stage.reason = "Chart is no longer public";
        return stage;
    }
    if (course.ranked && !array_contains(_pin.builds, installed_build))
    {
        stage.reason = "Unsupported game build";
        return stage;
    }
    var localChart = struct_get_fallback(_pin, "localChart", false);
    var sid = struct_get_fallback(_pin, "songId", "");
    stage.community = localChart ? _pin.community : sid != "" && !string_starts_with(sid, "stock-song-");
    stage.song = stage.community ? vs_course_community_row(_pin.cid) : vs_course_stock_row(_pin.cid);
    stage.path = stage.community ? vs_online_song_load_dir(stage.song) : vs_csm_official_vsb_path(_pin.cid, _pin.difficulty);
    if (stage.song == undefined || stage.path == "")
    {
        stage.reason = stage.community ? "Not installed" : "Base game chart missing";
        if (stage.community) vs_courses_check_install(stage);
        return stage;
    }
    if (localChart)
    {
        stage.chartFile = vs_course_local_chart_file(stage);
        stage.chartHash = vs_stock_file_sha1(stage.chartFile);
        if (stage.chartHash == "")
        {
            stage.reason = "Difficulty not installed";
            return stage;
        }
    }
    else
    {
        // Repeated difficulties of one community revision share the same manifest.
        var key = stage.community ? sid + ":" + _pin.liveRevision : _pin.cid + ":" + _pin.difficulty + ":" + _pin.sha1;
        if (!struct_exists(chart_checks, key))
            variable_struct_set(chart_checks, key, vs_course_verify_stage(stage));
        if (!variable_struct_get(chart_checks, key))
        {
            stage.reason = "Different chart revision";
            if (stage.community) vs_courses_check_install(stage);
            return stage;
        }
    }
    stage.audio = song_get_info(stage.song, "audio_id", _pin.slot);
    if (!vs_csm_asset_ok_audio(stage.audio) || !vs_course_audio_matches(_pin, stage.audio))
        stage.reason = "Pinned audio missing";
    return stage;
}

function vs_courses_check_install(_stage)
{
    var pin = _stage.pin;
    if (struct_get_fallback(pin, "liveRevision", "") == "") return;
    var root = vs_csm_save_songs_root() + pin.cid + "/";
    var tracked = vs_csm_read_json_file(root + ".vs_download.json");
    var can_update = is_struct(tracked) && struct_get_fallback(tracked, "serverId", "") == pin.songId;
    if (_stage.path != "" && !vs_csm_same_dir(_stage.path, root))
        _stage.reason = "Local copy has priority";
    else if (can_update)
        _stage.action = "Update";
    else if (!vs_song_update_copy_exists(root, pin.cid))
        _stage.action = "Download";
    else
        _stage.reason = "Untracked local copy";
}
