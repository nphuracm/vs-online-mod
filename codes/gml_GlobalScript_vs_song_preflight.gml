// The stock object owns both forms. Course mode supplies a stub and hides
// the song panels. Solo DLPlay supplies a catalog song row, like Worldcross.
function vs_song_preflight_open(_begin, _song = undefined, _slot = 0, _jacket_key = "")
{
    song_preflight = vs_song_preflight_create(_begin, _song, _slot, _jacket_key);
}

function vs_song_preflight_create(_begin, _song = undefined, _slot = 0, _jacket_key = "", _cancel = undefined)
{
    var full = _song != undefined;
    var settings = ["Note Sounds", "Top Display", "Scroll Speed", "Mirror Mode"];
    if (full) array_push(settings, "Boost Type");
    var menu = instance_create_depth(2, 7, -10002, o_songselect_newconfirm, {
        // As in stock Course Mode, use a stub to avoid song-list lookups.
        song: full ? _song : { difficulty_name: "", difficulty_number: "", note_designer: "", jacket_artist: "" },
        bypass_unlocks: true, selected_difficulty: _slot, show_difficulties: full,
        song_panel_alpha: full ? 1 : 0, difficulty_panel_alpha: full ? 1 : 0,
        background_alpha: full ? 0.40 : 0, song_panel_y: 6, difficulty_panel_y: 78,
        options_panel_x: full ? 210 : 320, image_alpha: full ? 0 : 1,
        preflight_full: full, preflight_jacket_key: _jacket_key
    });
    with (menu)
    {
        is_active = false;
        preflight_progress = 0;
        preflight_eased = 0;
        preflight_closing = false;
        preflight_bests = undefined;
        if (!full) diff_opt = undefined;
        var stock_options = options;
        options = [];
        for (var i = 0; i < array_length(stock_options); i++)
        {
            var option = stock_options[i];
            if (!array_contains(settings, option.name)) continue;
            if (option.name == "Scroll Speed") option.on_select = method(id, vs_song_preflight_speed_preview);
            array_push(options, option);
        }
        // The stock options event inserts Difficulty and Autoplay in the full form.
        options_panel_height = 22 * (array_length(options) + (full ? 2 : 0)) + 13;
        options_panel_y = floor((180 - options_panel_height) / 2);
        begin_play = _begin;
        cancel_play = _cancel;
        on_confirm = method(id, vs_song_preflight_confirm);
        on_cancel = method(id, vs_song_preflight_cancel);
    }
    play_se(sfx_songsel_select);
    return menu;
}

function vs_song_preflight_busy()
{
    if (song_preflight == undefined) return false;
    // Consume the Step that observes dismissal, so the same press cannot
    // reach both menus.
    if (!instance_exists(song_preflight)) song_preflight = undefined;
    else vs_song_preflight_tick(song_preflight);
    return true;
}

function vs_song_preflight_tick(_menu)
{
    with (_menu)
    {
        var step = min(delta_time, 50000) / 210000;
        preflight_progress = clamp(preflight_progress + (preflight_closing ? -step : step), 0, 1);
        preflight_eased = 1 - power(1 - preflight_progress, 3);
        if (preflight_full)
        {
            image_alpha = preflight_eased;
            vs_song_preflight_update_jacket();
        }
        else options_panel_x = lerp(320, 209, preflight_eased);
        is_active = !preflight_closing && preflight_progress == 1;
        if (preflight_closing && preflight_progress == 0)
        {
            var cancelled = cancel_play;
            vs_song_preflight_close(id);
            if (cancelled != undefined) cancelled();
        }
    }
}

function vs_song_preflight_update_jacket()
{
    var jacket = vs_media_jacket(preflight_jacket_key);
    if (jacket == song.jacket || !sprite_exists(jacket)) return;
    song.jacket = jacket;
    // The stock artwork surface uses the source sprite's dimensions.
    if (song_panel_jacket_surf != undefined && surface_exists(song_panel_jacket_surf))
        surface_free(song_panel_jacket_surf);
    song_panel_jacket_surf = undefined;
}

function vs_confirm_draw_prelude_frame(_difficulty, _index)
{
    // Reuse the native four-slot grid. Append its last row for Prelude.
    var spr = sp_songselect_newconfirm_difficulties;
    if (_difficulty == 4)
    {
        draw_sprite_part(spr, 1, 0, 0, 208, 19, 0, 0);
        draw_sprite_part(spr, 0, 0, 19, 208, 56, 0, 19);
    }
    else draw_sprite(spr, _index, 0, 0);
    draw_sprite_part(spr, _difficulty == 4 ? 3 : 0, 0, 55, 208, 20, 0, 73);
}

function vs_song_preflight_draw_best(_slot)
{
    if (!is_array(preflight_bests)) return;
    var points = preflight_bests[_slot];
    if (points == undefined) return;
    var y0 = 11 + 18 * _slot;
    var score_text = format_score(points);
    draw_set_halign(fa_right);
    draw_text_outlined(203, y0, score_text, c_white, c_black);
    draw_text_outlined(197 - string_width(score_text), y0, get_grade_string(get_score_grade(points)), c_white, c_black);
}

function vs_song_preflight_speed_preview()
{
    var spr = object_get_sprite(o_heightpreview);
    var offset = sprite_get_width(spr) + 3;
    instance_create_depth(options_panel_x - offset, floor((180 - sprite_get_height(spr)) / 2), depth - 1, o_heightpreview, {
        update_x: method(id, function()
        {
            return options_panel_x - sprite_get_width(object_get_sprite(o_heightpreview)) - 3;
        })
    });
}

function vs_song_preflight_close(_menu)
{
    if (_menu == undefined || !instance_exists(_menu)) return;
    _menu.is_active = false;
    instance_destroy(o_heightpreview);
    instance_destroy(_menu);
}

function vs_song_preflight_cancel()
{
    is_active = false;
    preflight_closing = true;
}

function vs_song_preflight_confirm()
{
    if (!is_active) return;
    var launch = begin_play;
    var difficulty = preflight_full ? difficulties[selected_difficulty].name : undefined;
    vs_song_preflight_close(id);
    launch(difficulty);
}
