// The host pins the catalog song and file revision when it sends AddSong.
// The existing relay can forward the trailing string without interpreting it.
function vs_live_wp_pin(_entry)
{
    return is_struct(_entry) ? struct_get_fallback(_entry, "vs_live_pin", "") : "";
}

function vs_live_wp_read_pin(_entry, _buf)
{
    if (!is_struct(_entry) || buffer_tell(_buf) >= buffer_get_size(_buf)) return;
    var pin = buffer_read(_buf, buffer_string);
    if (!is_string(pin) || string_length(pin) > 144) return;
    var p = string_split(pin, ":");
    if (array_length(p) != 4 || p[0] == "" || string_length(p[1]) != 64 || p[2] == "") return;
    var slot = vs_csm_safe_real(p[3], -1);
    if (slot < 0 || slot > 4 || floor(slot) != slot) return;
    _entry.vs_live_pin = pin;
    _entry.vs_live_slot = slot;
}

function vs_live_wp_head()
{
    return vs_lobby_has_queued_song() ? o_st_handle.songQueue[0] : undefined;
}

function vs_live_wp_ack()
{
    var pin = vs_live_wp_pin(vs_live_wp_head());
    return pin == "" ? "" : "live2/" + pin;
}

function vs_live_wp_native_ready(_entry)
{
    var run = vs_live_session();
    if (run == undefined || run.origin != "wp" || run.phase != "ready" || !is_struct(_entry)) return undefined;
    if (run.context != vs_live_wp_pin(_entry) || run.cid != vs_online_queue_chart_id(_entry)
        || run.slot != vs_live_wp_state().slot || run.backend == "" || run.audio < 0) return undefined;
    return run;
}

function vs_live_wp_state()
{
    if (!variable_global_exists("vs_live_wp")) vs_live_wp_reset();
    return global.vs_live_wp;
}

function vs_live_wp_defer_add(_entry)
{
    if (!vs_online_is_custom() || !vs_lobby_is_owner() || !is_struct(_entry)
        || struct_get_fallback(_entry, "vs_live_sent", false)) return false;
    var cid = vs_online_queue_chart_id(_entry);
    if (cid == "" || string_starts_with(cid, "stock/"))
    {
        vs_live_wp_state().lookup = undefined;
        return false;
    }
    var item = { chart_id: cid, songId: _entry.songId, difficulty: _entry.difficulty, vs_live_sent: true };
    var job = { lobby: vs_lobby_lobby_id(), item: item, sid: "" };
    vs_live_wp_state().lookup = job;
    vs_online_get_catalog_json("/api/v1/songs?chartId=" + vs_online_url_encode(cid) + "&size=1", method(job, vs_live_wp_lookup));
    return true;
}

function vs_live_wp_host_job(_job)
{
    return vs_online_is_custom() && vs_live_wp_state().lookup == _job
        && vs_lobby_is_owner() && _job.lobby == vs_lobby_lobby_id();
}

function vs_live_wp_lookup(_ok, _data, _status)
{
    var job = self;
    if (!vs_live_wp_host_job(job)) return;
    if (!_ok)
    {
        vs_live_wp_state().lookup = undefined;
        vs_lobby_dl_fail("The server could not check this song.");
        return;
    }
    job.sid = vs_lobby_dl_catalog_id(_ok, _data, job.item.chart_id);
    if (job.sid == "")
    {
        vs_live_wp_state().lookup = undefined;
        send_packet(AddSongPacket, job.item); // Local-only content keeps the legacy path.
        return;
    }
    vs_online_get_catalog_json("/api/v1/songs/" + vs_online_url_encode(job.sid), method(job, vs_live_wp_host_detail));
}

function vs_live_wp_host_detail(_ok, _data, _status)
{
    var job = self;
    if (!vs_live_wp_host_job(job)) return;
    vs_live_wp_state().lookup = undefined;
    if (!_ok || !is_struct(_data))
    {
        vs_lobby_dl_fail("The server could not pin this song revision.");
        return;
    }
    var rev = struct_get_fallback(_data, "liveRevision", "");
    if (rev != "")
    {
        var nonce = string(current_time) + "-" + string(irandom(999999));
        job.item.vs_live_pin = job.sid + ":" + rev + ":" + nonce + ":" + string(job.item.difficulty);
    }
    send_packet(AddSongPacket, job.item);
}

function vs_live_wp_local_match(_info, _entry)
{
    if (!is_struct(_info) || !is_array(_info.files) || !is_array(_info.charts) || !vs_lobby_bind_queue_song_id(_entry)) return false;
    var song = vs_online_song_from_id(_entry.songId);
    if (!is_struct(song) || vs_stock_row(song)) return false;
    var dir = vs_online_song_load_dir(song);
    if (dir == "") return false;
    var expected = {};
    for (var i = 0; i < array_length(_info.files); ++i)
    {
        var f = _info.files[i];
        var rel = vs_songstore_safe_relpath(f.name);
        if (rel == "") return false;
        if (vs_songstore_skip_file(rel)) continue;
        var full = dir + rel;
        if (!file_exists(full) || string_lower(sha1_file(full)) != f.sha1) return false;
        variable_struct_set(expected, string_lower(rel), true);
    }
    // Extra local files can change a chart, even if every server file matches.
    // Compare the directory tree without assuming which extensions affect play.
    return array_length(_info.charts) > 0 && vs_live_wp_no_extra_files(dir, expected);
}

function vs_live_wp_no_extra_files(_dir, _expected)
{
    var dirs = [""];
    var visited = 0;
    for (var i = 0; i < array_length(dirs); ++i)
    {
        var rel = dirs[i];
        var kids = vs_songstore_list_names(_dir + rel, true);
        for (var j = 0; j < array_length(kids); j++)
        {
            var leaf = rel + kids[j];
            if (++visited > 4096 || string_length(leaf) > 512) return false;
            var full = _dir + leaf;
            if (directory_exists(full)) array_push(dirs, leaf + "/");
            else if (file_exists(full) && !vs_songstore_skip_file(leaf) && !struct_exists(_expected, string_lower(leaf))) return false;
        }
    }
    return true;
}

function vs_live_wp_sync()
{
    var entry = vs_live_wp_head();
    var pin = vs_live_wp_pin(entry);
    var st = vs_live_wp_state();
    if (st.pin == pin) return;
    var run = vs_live_session();
    if (run != undefined && run.origin == "wp" && (run.phase == "ready" || run.phase == "staging"))
    {
        if (run.phase == "staging") vs_lobby_dl_close();
        vs_live_discard();
    }
    st.pin = pin;
    st.slot = pin == "" ? -1 : struct_get_fallback(entry, "vs_live_slot", entry.difficulty);
    st.readyAfterInstall = false;
    st.info = undefined;
    st.localOK = false;
    st.checking = false;
    if (pin == "") return;
    vs_lobby_dl_unready();
    vs_live_wp_check();
}

function vs_live_wp_check()
{
    var st = vs_live_wp_state();
    if (st.pin == "" || st.checking) return;
    var p = string_split(st.pin, ":");
    var job = { pin: st.pin, cid: vs_lobby_queued_chart_id(), rev: p[1] };
    st.checking = true;
    vs_online_get_catalog_json("/api/v1/songs/" + vs_online_url_encode(p[0]), method(job, vs_live_wp_detail));
}

function vs_live_wp_detail(_ok, _data, _status)
{
    var st = vs_live_wp_state();
    if (st.pin != self.pin || st.pin != vs_live_wp_pin(vs_live_wp_head())) return;
    st.checking = false;
    if (_ok && is_struct(_data) && _data.chartId == self.cid && _data.liveRevision == self.rev)
    {
        st.info = _data;
        var slots = vs_live_wp_slots(_data);
        if (!array_contains(slots, st.slot) && array_length(slots) > 0) st.slot = slots[0];
        st.localOK = array_length(slots) > 0 && vs_live_wp_local_match(_data, vs_live_wp_head());
    }
    else
    {
        st.info = undefined;
        st.localOK = false;
    }
    if (st.readyAfterInstall && st.localOK) vs_lobby_dl_reready();
    st.readyAfterInstall = false;
    send_packet(SendPlayerInfoPacket);
}

function vs_live_wp_slots(_info)
{
    var slots = [];
    if (!is_struct(_info) || !is_array(_info.charts)) return slots;
    var names = ["opening", "middle", "finale", "encore", "prelude"];
    for (var i = 0; i < array_length(_info.charts); i++)
    {
        var slot = array_get_index(names, vs_online_diff_api(_info.charts[i].difficulty));
        if (slot >= 0 && !array_contains(slots, slot)) array_push(slots, slot);
    }
    array_sort(slots, true);
    return slots;
}

function vs_live_wp_choice(_entry)
{
    var st = vs_live_wp_state();
    if (st.pin == "" || st.pin != vs_live_wp_pin(_entry)) return undefined;
    var info = st.info;
    var slots = vs_live_wp_slots(info);
    if (array_length(slots) == 0) return undefined;
    var shown = vs_lobby_queue_display_song(_entry);
    var row = is_struct(shown) && !struct_exists(shown, "is_missing") ? struct_copy(shown) : getGenericSong(-1);
    row.name = vs_utf8_fix_string(info.name);
    row.formatted_name = vs_utf8_fix_string(info.formattedName);
    row.artist = vs_utf8_fix_string(info.artist);
    row.has_encore = array_contains(slots, 3) ? "1.0" : false;
    var enc = struct_get_fallback(info, "encData", undefined);
    if (is_struct(enc))
    {
        row.enc_data = struct_copy(struct_get_fallback(row, "enc_data", {}));
        row.enc_data.hide_backstage = struct_get_fallback(enc, "hideBackstage", false);
        var encName = vs_utf8_fix_string(struct_get_fallback(enc, "name", ""));
        if (encName != "") row.enc_data.name = encName;
    }
    row.vs_wp_pin = st.pin;
    row.allowed_difficulties = slots;
    var names = ["opening", "middle", "finale", "encore", "prelude"];
    for (var i = 0; i < array_length(info.charts); i++)
    {
        var ch = info.charts[i];
        var slot = array_get_index(names, vs_online_diff_api(ch.difficulty));
        if (slot < 0) continue;
        var key = string(slot + 1);
        variable_struct_set(row, "difficulty_display_" + key, string(ch.difficultyDisplay));
        variable_struct_set(row, "difficulty_constant_" + key, ch.difficultyConstant);
        variable_struct_set(row, "note_designer_" + key, vs_utf8_fix_string(ch.noteDesigner));
    }
    return { song: row, difficulty: array_contains(slots, st.slot) ? st.slot : slots[0] };
}

function vs_live_wp_can_fetch()
{
    return vs_live_wp_pin(vs_live_wp_head()) != "" && !vs_live_wp_state().localOK;
}

function vs_live_wp_choose()
{
    if (!instance_exists(obj_multiplayer_lobby)) return;
    var st = vs_live_wp_state();
    if (array_length(vs_live_wp_slots(st.info)) == 0)
    {
        if (!st.checking) vs_live_wp_check();
        vs_lobby_dl_fail("Waiting for the room's song revision. Try again shortly.");
        return;
    }
    vs_lobby_dl_close();
    with (obj_multiplayer_lobby) confirmReadyMenu();
}

// The queue's difficulty is a host suggestion. Confirm and acknowledge only
// after this player's selected slot is available in the pinned folder.
function vs_live_wp_confirm(_pin, _slot)
{
    if (_pin == "") return false;
    var entry = vs_live_wp_head();
    var st = vs_live_wp_state();
    if (_pin != st.pin || _pin != vs_live_wp_pin(entry) || !array_contains(vs_live_wp_slots(st.info), _slot)) return true;
    if (st.slot != _slot)
    {
        vs_lobby_dl_unready();
        vs_live_wp_cancel(true);
    }
    st.slot = _slot;
    global.songselect_difficulty = _slot;
    if (st.localOK || vs_live_wp_native_ready(entry) != undefined)
    {
        vs_lobby_dl_reready();
        return true;
    }
    vs_live_wp_fetch(entry, _pin, _slot);
    return true;
}

function vs_live_wp_fetch(_entry, _pin, _slot)
{
    var p = string_split(_pin, ":");
    var diffs = ["OPENING", "MIDDLE", "FINALE", "ENCORE", "PRELUDE"];
    if (!vs_live_fetch(p[0], vs_online_queue_chart_id(_entry), diffs[_slot], p[1], "wp", _pin, vs_live_wp_fetch_done))
    {
        vs_lobby_dl_fail("Another Play Once session is open.");
        return;
    }
    var popup = vs_lobby_dl_st();
    popup.open = true;
    popup.ask = false;
    popup.wait = false;
    popup.chartId = vs_lobby_queued_chart_id();
    vs_lobby_dl_seed_popup("Preparing Play Once", vs_chartmeta_label(popup.chartId) + " / " + diffs[_slot]);
    send_packet(SendPlayerInfoPacket);
}

function vs_live_wp_fetch_done(_run, _why)
{
    var entry = vs_live_wp_head();
    if (_run.context != vs_live_wp_pin(entry) || _run.slot != vs_live_wp_state().slot)
    {
        if (vs_live_session() == _run) vs_live_discard();
        return;
    }
    if (_why != "") { vs_lobby_dl_fail(_why); return; }
    vs_lobby_dl_close();
    vs_lobby_dl_reready();
    send_packet(SendPlayerInfoPacket);
    vs_lobby_refresh_ui();
}

function vs_live_wp_cancel(_ready = false)
{
    var run = vs_live_session();
    if (run != undefined && run.origin == "wp" && (run.phase == "staging" || _ready && run.phase == "ready"))
        vs_live_discard();
}

function vs_live_wp_reset()
{
    vs_live_wp_cancel(true);
    global.vs_live_wp = { lookup: undefined, pin: "", slot: -1, info: undefined, localOK: false, checking: false, readyAfterInstall: false };
}
