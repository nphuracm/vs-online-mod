var filePath = vs_csm_official_vsb_path(arg0, arg1);
var chart = undefined;
// Custom Gimmicks processLanes uses chartPath + diff + ".vsv" and later
// cc.chartPath. Official .vsb must resolve under program_directory when the
// AppData Charts/ stub has no .vsb (sandbox working_directory) — otherwise
// we fall through to empty .vsc load and softlock after prepare-menu Enter.
var chartPath = get_chart_path_from_chart(arg0);
if (chartPath == undefined || chartPath == "")
    chartPath = "Charts/" + arg0 + "/";
if (string_char_at(chartPath, string_length(chartPath)) != "/" && string_char_at(chartPath, string_length(chartPath)) != "\\")
    chartPath += "/";
var vsSelected = undefined;
var vsCustomMode = vs_online_is_custom();
global.vs_stock_play = undefined;
global.vs_collision_play = undefined;
if (vsCustomMode)
{
    // Use the same song-list index as the result screen and stock chart loader.
    if (global.song_shatter) vsSelected = vs_online_find_shatter(global.song_id_last);
    else if (global.song_id_last >= 0 && global.song_id_last < array_length(global.song_list))
        vsSelected = global.song_list[global.song_id_last];
    if (is_struct(vsSelected) && !vs_stock_row(vsSelected))
    {
        filePath = "";
        chartPath = vs_online_song_load_dir(vsSelected);
    }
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
    if (offDir != "" && (!is_struct(vsSelected) || vs_stock_row(vsSelected))) chartPath = offDir;
}
if (variable_global_exists("song_id_last") && variable_global_exists("song_list")
    && global.song_id_last >= 0 && global.song_id_last < array_length(global.song_list)
    && variable_struct_exists(global.song_list[global.song_id_last], "is_custom"))
    vs_csm_force_gm_audio();
else if (vsCustomMode)
    vs_csm_force_gm_audio();
vs_csm_play_log("LoadSong chart=" + string(arg0) + " diff=" + string(arg1) + " vsb=" + string(filePath != "") + " path=" + string(chartPath) + " gm=" + string(global.op_use_gamemaker_audio));

if (filePath != "")
{
    chart = read_binary_chart(filePath);
    if (vsCustomMode && is_struct(chart) && is_array(struct_get_fallback(chart, "notes", undefined))
        && array_length(chart.notes) > 0)
        vs_stock_capture_play(vsSelected, arg0, arg1, filePath);
}
else
{
    vs_csm_play_log("custom path=" + string(chartPath));
    chart = load_text_chart(chartPath, arg1);
    if (vsCustomMode && is_struct(vsSelected) && !vs_stock_row(vsSelected) && is_array(vs_stock_slots(arg0))
        && is_struct(chart) && is_array(struct_get_fallback(chart, "notes", undefined))) {
        var actual = vs_csm_pick_diff_file(vs_csm_norm_dir(chartPath),arg1);
        if (is_struct(actual) && string_upper(actual.diff)==string_upper(arg1) && array_length(chart.notes)>0)
            global.vs_collision_play={cid:arg0,diff:arg1,sha:sha1_file(actual.path)};
    }
}

if (!is_struct(chart) || !variable_struct_exists(chart, "notes") || !is_array(chart.notes))
{
    vs_csm_play_log("chart invalid " + string(chart));
    chart = vs_csm_empty_chart();
}

if (is_struct(chart) && variable_struct_exists(chart, "mods") && chart.mods != undefined)
{
    try { modOutputer(chart.mods, global.songname, arg1, arg0); }
    catch (_mo) { vs_csm_play_log("modOutputer " + string(_mo)); }
}
vs_csm_play_log("LoadSong parsed notes=" + string(array_length(chart.notes)) + " mods=" + string(variable_struct_exists(chart, "mods") && chart.mods != undefined));
