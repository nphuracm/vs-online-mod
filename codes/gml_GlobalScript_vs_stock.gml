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
function vs_stock_file_sha1(_path)
{
    if (_path == "") return "";
    var buf = buffer_load(_path);
    if (buf < 0) return "";
    var digest = string_lower(buffer_sha1(buf, 0, buffer_get_size(buf)));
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
    var digest = vs_stock_file_sha1(_path);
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
    var sha = vs_stock_file_sha1(p);
    variable_struct_set(global.vs_stock_hashes,key,sha);
    return sha;
}

function vs_stock_wp_error(_entry)
{
    var wire = vs_online_queue_chart_id(_entry);
    if (!string_starts_with(wire,"stock/")) return "";
    var parts = string_split(wire,"/");
    if (array_length(parts) != 3) return "Unsupported stock chart";
    var localSong = vs_online_song_from_id(struct_get_fallback(_entry,"songId",-1));
    if (!vs_stock_row(localSong) || localSong.chart_id != parts[1]) localSong=vs_online_song_from_id(vs_online_song_id_from_chart(wire));
    if (!vs_stock_row(localSong)) return "Chart missing in this game version";
    var slots = vs_stock_slots(parts[1]);
    var d = struct_get_fallback(_entry,"difficulty",-1);
    if (!is_real(d) || floor(d)!=d || d<0 || d>3 || !is_array(slots) || slots[d]=="") return "Unsupported stock difficulty";
    var localSha=vs_stock_digest(parts[1],d,false);
    if (localSha=="") return "Chart missing in this game version";
    if (wire != vs_online_selected_chart_id(localSong) || localSha != slots[d]) return "Chart versions do not match";
    return "";
}

// An older peer has no acknowledgement trailer. It may still play customs,
// but cannot start a stock queue by reusing a stale Ready or numeric song ID.
function vs_stock_ack_key()
{
    if (!vs_lobby_has_queued_song()) return "";
    var item=o_st_handle.songQueue[0];
    var wire=vs_online_queue_chart_id(item);
    if (!string_starts_with(wire,"stock/")) return "";
    return wire; // Each player can select a different regular difficulty.
}

function vs_lobby_need_code()
{
    if (vs_stock_ack_key()!="") {
        var why=vs_stock_wp_error(o_st_handle.songQueue[0]);
        if (why=="Chart missing in this game version") return 2;
        if (why!="") return 3;
    }
    return vs_lobby_local_need_dl() ? 1 : 0;
}

function vs_lobby_chart_ack_key()
{
    var ack = vs_stock_ack_key();
    return ack != "" ? ack : vs_live_wp_ack();
}

function vs_stock_write_ack(_buf)
{
    var ack = vs_lobby_chart_ack_key();
    if (ack!="" && !vs_lobby_local_need_dl()) buffer_write(_buf,buffer_string,ack);
}

// Worldcross can change difficulty after queueing. Identify the four-slot set.
function vs_stock_wp_revision(_slots)
{
    return sha1_string_utf8(_slots[0]+":"+_slots[1]+":"+_slots[2]+":"+_slots[3]);
}
