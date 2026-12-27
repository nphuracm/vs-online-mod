var chart = undefined;
var chartPath = "";
var live = vs_live_room_run();
var vsSelected = undefined;
global.vs_integrity_play = undefined;
csm_chart_clear_source();
global.vs_stock_play = undefined;
global.vs_collision_play = undefined;
if (live != undefined)
{
    chart = vs_live_chart(arg0, arg1);
    if (chart == undefined || !is_struct(live.source)) { vs_live_fail_launch(live); return; }
    csm_chart_bind_source(arg0, live.source);
}
else
{
    var filePath = vs_csm_official_vsb_path(arg0, arg1);
    // Custom Gimmicks processLanes uses chartPath + diff + ".vsv" and later
    // cc.chartPath. Official .vsb must resolve under program_directory when the
    // AppData Charts/ stub has no .vsb (sandbox working_directory) — otherwise
    // we fall through to empty .vsc load and softlock after prepare-menu Enter.
    chartPath = get_chart_path_from_chart(arg0);
    if (chartPath == undefined || chartPath == "")
        chartPath = "Charts/" + arg0 + "/";
    if (string_char_at(chartPath, string_length(chartPath)) != "/" && string_char_at(chartPath, string_length(chartPath)) != "\\")
        chartPath += "/";
    var vsCustomMode = vs_online_is_custom();
    if (vsCustomMode || replay_in_session())
    {
        if (vs_course_active()) vsSelected = vs_course_song();
        else if (global.song_shatter) vsSelected = vs_online_find_shatter(global.song_id_last);
        else if (global.song_id_last >= 0 && global.song_id_last < array_length(global.song_list))
            vsSelected = global.song_list[global.song_id_last];
        if (is_struct(vsSelected) && !vs_stock_row(vsSelected))
        {
            filePath = "";
            chartPath = vs_online_song_load_dir(vsSelected);
        }
    }
    var stage = vs_course_stage();
    if (stage != undefined)
    {
        if (!vs_course_check_loader(stage, arg0, arg1)) return;
        filePath = stage.community ? "" : stage.path;
        if (stage.community) chartPath = stage.path;
    }
    if (filePath != "")
    {
        // Directory that actually contains the .vsb (install or save).
        var cut = string_length(string(arg1)) + 4;
        chartPath = string_copy(filePath, 1, string_length(filePath) - cut);
    }
    else
    {
        var offDir = vs_csm_official_chart_dir(arg0);
        if (stage == undefined && offDir != "" && (!is_struct(vsSelected) || vs_stock_row(vsSelected))) chartPath = offDir;
    }
    vs_csm_play_log("LoadSong chart=" + string(arg0) + " diff=" + string(arg1) + " vsb=" + string(filePath != "") + " path=" + string(chartPath) + " gm=" + string(global.op_use_gamemaker_audio));
    if (filePath != "")
    {
        try { chart = read_binary_chart(filePath); }
        catch (_error)
        {
            if (stage == undefined) throw _error;
            vs_course_return("Could not read the stock chart: " + stage.name);
            return;
        }
        if (vsCustomMode && !replay_in_session() && is_struct(chart) && is_array(struct_get_fallback(chart, "notes", undefined))
            && array_length(chart.notes) > 0)
            vs_stock_capture_play(vsSelected, arg0, arg1, filePath);
    }
    else
    {
        vs_csm_play_log("custom path=" + string(chartPath));
        var source = new CsmDiskChartSource(chartPath);
        csm_chart_bind_source(arg0, source);
        try
        {
            if (stage != undefined && struct_get_fallback(stage.pin, "localChart", false) && string_ends_with(stage.chartFile, ".vsb"))
                chart = read_binary_chart(stage.chartFile);
            else chart = load_text_chart(chartPath, arg1, source);
        }
        catch (_error)
        {
            if (stage == undefined) throw _error;
            csm_chart_clear_source();
            vs_course_return("Could not read the installed chart: " + stage.name);
            return;
        }
        if (vsCustomMode && !replay_in_session() && is_struct(vsSelected) && !vs_stock_row(vsSelected) && is_array(vs_stock_slots(arg0))
            && is_struct(chart) && is_array(struct_get_fallback(chart, "notes", undefined))) {
            var actual = vs_csm_pick_diff_file(vs_csm_norm_dir(chartPath),arg1);
            if (is_struct(actual) && string_upper(actual.diff)==string_upper(arg1) && array_length(chart.notes)>0)
                global.vs_collision_play={cid:arg0,diff:arg1,sha:vs_integrity_file(actual.path)};
        }
    }
}

if (!is_struct(chart) || !variable_struct_exists(chart, "notes") || !is_array(chart.notes))
{
    if (vs_course_active()) { vs_course_return("Could not parse the course chart"); return; }
    vs_csm_play_log("chart invalid " + string(chart));
    chart = vs_csm_empty_chart();
}

if (array_length(chart.notes) > 0) vs_integrity_begin(arg0,arg1,vsSelected,live);
// Upstream 3.4.0 p1 dropped the per-load modOutputer dump (it rewrote
// Gimmick_OutPut/*.vsm on every play); keep parity and skip it here too.
vs_csm_play_log("LoadSong chart rows=" + string(array_length(chart.notes)) + " modsPresent=" + string(variable_struct_exists(chart, "mods") && chart.mods != undefined));
