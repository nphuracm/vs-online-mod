function vs_stock_index(_diff)
{
    switch (string_upper(string(_diff))) {
        case "OPENING": return 0;
        case "MIDDLE": return 1;
        case "FINALE": return 2;
        case "ENCORE":
        case "BACKSTAGE": return 3;
    }
    return -1;
}

function vs_community_score_key(_cid)
{
    return is_array(vs_stock_slots(_cid)) ? "community/"+_cid : _cid;
}

function vs_stock_row(_song)
{
    return is_struct(_song) && !variable_struct_exists(_song, "is_custom");
}

// Use the same file opener as read_binary_chart, including the runner sandbox.
function vs_stock_file_sha256(_path)
{
    if (_path == "") return "";
    var buf = buffer_load(_path);
    if (buf < 0) return "";
    var digest = string_lower(replay_hash_buffer(buf, buffer_get_size(buf)));
    buffer_delete(buf);
    return digest;
}

// Capture the file that LoadSong actually parsed, not a lookup at results time.
function vs_stock_capture_play(_song, _cid, _diff, _path)
{
    if (!vs_stock_row(_song) || global.song_shatter) return;
    var cid = string(_cid);
    var slot = vs_stock_index(_diff);
    var hashes = vs_stock_slots(cid);
    if (_song.chart_id != cid || slot < 0 || !is_array(hashes) || hashes[slot] == "")
    {
        vs_online_score_log("stock local only: chart or difficulty not in catalog " + cid + " " + string(_diff));
        return;
    }
    var digest = vs_stock_file_sha256(_path);
    if (digest != hashes[slot])
    {
        vs_online_score_log("stock local only: file hash mismatch " + cid + " " + string(_diff)
            + " expected=" + string_copy(hashes[slot], 1, 8) + " actual=" + string_copy(digest, 1, 8));
        return;
    }
    global.vs_stock_play = { cid: cid, slot: slot, sha: digest };
    vs_online_score_log("stock chart loaded " + cid + " " + string(_diff) + " sha=" + string_copy(digest, 1, 8));
}

// Only call with a local song-list ID and an allowlisted slot, never a wire path.
function vs_stock_digest(_cid, _slot, _fresh)
{
    var hashes = vs_stock_slots(_cid);
    if (!is_array(hashes) || _slot < 0 || _slot > 3 || hashes[_slot] == "") return "";
    if (!variable_global_exists("vs_stock_hashes")) global.vs_stock_hashes = {};
    var key = _cid + ":" + string(_slot);
    if (!_fresh && variable_struct_exists(global.vs_stock_hashes,key)) return variable_struct_get(global.vs_stock_hashes,key);
    var names = ["OPENING","MIDDLE","FINALE","ENCORE"];
    var p = vs_csm_official_vsb_path(_cid,names[_slot]);
    var sha = vs_stock_file_sha256(p);
    variable_struct_set(global.vs_stock_hashes,key,sha);
    return sha;
}

// Stock references identify the installed song, not a leaderboard revision.
// Accept the suffix on references from older clients, but do not use it to gate play.
function vs_stock_wp_slug(_wire)
{
    if (!string_starts_with(_wire, "stock/")) return "";
    var parts = string_split(_wire, "/");
    return array_length(parts) == 2 || array_length(parts) == 3 ? parts[1] : "";
}

function vs_stock_wp_has_slot(_song, _slot)
{
    if (!vs_stock_row(_song) || !vs_lobby_wp_has_slot(_slot)) return false;
    if (_slot == 3 && !vs_csm_meta_has_encore(_song)) return false;
    var names = vs_lobby_wp_difficulties();
    return vs_csm_official_vsb_path(_song.chart_id, names[_slot]) != "";
}

function vs_stock_wp_pick(_song, _slot)
{
    if (!vs_online_is_custom() || !vs_stock_row(_song) || vs_stock_wp_has_slot(_song, _slot)) return true;
    show_message("This stock difficulty is not available in your game installation.");
    return false;
}

function vs_stock_wp_error(_entry, _slot = undefined)
{
    var wire = vs_online_queue_chart_id(_entry);
    if (!string_starts_with(wire, "stock/")) return "";
    var cid = vs_stock_wp_slug(wire);
    if (cid == "") return "Invalid stock song reference.";
    var localSong = vs_online_song_from_id(_entry.songId);
    if (!vs_stock_row(localSong) || localSong.chart_id != cid)
        localSong = vs_online_song_from_id(vs_online_song_id_from_chart(wire));
    if (!vs_stock_row(localSong)) return "This stock song is missing in your game version.";
    if (_slot == undefined) _slot = _entry.difficulty;
    return vs_stock_wp_has_slot(localSong, _slot) ? "" : "This stock difficulty is missing in your game version.";
}

// A missing suggested slot does not stop a player with another installed slot.
function vs_stock_wp_default_slot(_entry)
{
    var slot = _entry.difficulty;
    if (vs_stock_wp_error(_entry, slot) == "") return slot;
    for (var i = 0; vs_lobby_wp_has_slot(i); ++i)
        if (i != slot && vs_stock_wp_error(_entry, i) == "") return i;
    return slot;
}
