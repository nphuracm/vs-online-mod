// VS Online owns Ready state for the current Next Track. REST and SendQueue
// carry roster data, but their ready bytes do not identify a track.
function vs_lobby_wp_difficulties()
{
    return ["OPENING", "MIDDLE", "FINALE", "ENCORE"];
}

function vs_lobby_wp_has_slot(_slot)
{
    // buffer_read(..., buffer_s8) returns int32, which is_real() rejects.
    return (is_real(_slot) || is_int32(_slot) || is_int64(_slot))
        && _slot >= 0 && _slot < 4 && floor(_slot) == _slot;
}

function vs_lobby_wp_slot(_diff)
{
    return array_get_index(vs_lobby_wp_difficulties(), string_upper(vs_online_diff_api(_diff)));
}

function vs_lobby_ready_state()
{
    if (!variable_global_exists("vs_wp_ready")) global.vs_wp_ready = { key: "", slot: -1 };
    return global.vs_wp_ready;
}

function vs_lobby_round_id(_entry)
{
    return is_struct(_entry) ? struct_get_fallback(_entry, "vs_round", "") : "";
}

function vs_lobby_round_key(_entry)
{
    if (!is_struct(_entry)) return "";
    var key = vs_lobby_round_id(_entry);
    if (key != "") return key;
    return "legacy/" + vs_online_queue_chart_id(_entry) + "/" + string(_entry.difficulty) + "/" + vs_live_wp_pin(_entry);
}

function vs_lobby_new_round_id()
{
    static serial = 0;
    serial += 1;
    return sha1_string_utf8(string(vs_online_player_id()) + ":" + string(current_time)
        + ":" + string(serial) + ":" + string(irandom(999999)));
}

function vs_lobby_read_round_id(_buf)
{
    if (buffer_tell(_buf) >= buffer_get_size(_buf)) return "";
    var key = buffer_read(_buf, buffer_string);
    return is_string(key) && string_length(key) == 40 ? key : "";
}

function vs_lobby_read_queue_round(_entry, _buf)
{
    _entry.vs_round = vs_lobby_read_round_id(_buf);
}

function vs_lobby_ready_reset()
{
    global.vs_wp_ready = { key: "", slot: -1 };
}

function vs_lobby_receive_queue(_queue, _new_track)
{
    if (array_length(_queue) > 0 && !vs_lobby_wp_has_slot(struct_get_fallback(_queue[0], "difficulty", -1)))
    {
        vs_lobby_log("ignore next track: invalid Worldcross difficulty");
        return;
    }
    o_st_handle.songQueue = _queue;
    var entry = vs_live_wp_head();
    var key = vs_lobby_round_key(entry);
    var st = vs_lobby_ready_state();
    var sent = false;
    if (_new_track || st.key != key)
    {
        vs_lobby_log("queue change: resetting readiness newTrack=" + string(_new_track) + " empty=" + string(entry == undefined));
        st.key = key;
        st.slot = entry == undefined ? -1 : vs_stock_wp_default_slot(entry);
        vs_lobby_dl_cancel();
        var dl = vs_lobby_dl_st();
        dl.need_upd = false;
        dl.checkedId = "";
        if (instance_exists(obj_multiplayer_lobby))
        {
            with (obj_multiplayer_lobby)
            {
                cancelCountdown();
                countdown = -1;
                if (confirmMenu != undefined && instance_exists(confirmMenu))
                {
                    if (variable_instance_exists(confirmMenu, "preflight_full")) vs_song_preflight_close(confirmMenu);
                    else instance_destroy(confirmMenu);
                }
                confirmMenu = undefined;
                isReady = false;
            }
        }
        var members = o_st_handle.lobbyMembers;
        for (var i = 0; i < array_length(members); i++)
        {
            var member = members[i];
            if (!is_struct(member) || member.npc) continue;
            member.ready = 0;
            member.vs_ready_round = "";
            member.vs_ready_slot = -1;
            member.stock_ack = "";
            member.need_dl = 0;
        }
        var pin = vs_live_wp_pin(entry);
        var live = vs_live_wp_state();
        var host = _new_track && vs_lobby_is_owner();
        live.autoReady = host && pin != "";
        if (live.hostFetchPin != pin) live.hostFetchPin = "";
        vs_lobby_dl_on_queue();
        if (host && pin == "") sent = vs_lobby_dl_reready();
    }
    if (!sent) send_packet(SendPlayerInfoPacket);
    // Late joiners receive the snapshot before the room restates its Ready votes.
    if (!_new_track) vs_lobby_restate_ready();
    vs_lobby_refresh_ui();
}

function vs_lobby_restate_ready()
{
    var me = vs_lobby_find_member(vs_online_player_id());
    if (vs_lobby_has_queued_song() && vs_lobby_member_ready(me) && !vs_lobby_local_need_dl())
        send_packet(SendReadyPacket, true);
}

function vs_lobby_ready_write(_buf, _ready)
{
    buffer_write(_buf, buffer_string, vs_lobby_round_id(vs_live_wp_head()));
    buffer_write(_buf, buffer_s8, _ready ? vs_lobby_local_play_diff() : -1);
}

function vs_lobby_ready_read(_buf, _ready)
{
    var key = vs_lobby_read_round_id(_buf);
    var slot = buffer_tell(_buf) < buffer_get_size(_buf) ? buffer_read(_buf, buffer_s8) : -1;
    return { value: _ready == 1, round: key, slot: slot };
}

function vs_lobby_receive_ready(_vote, _sender)
{
    var entry = vs_live_wp_head();
    if (entry == undefined || _vote.round != vs_lobby_round_id(entry)) return;
    if (_vote.value && _vote.round != "" && !vs_lobby_ready_slot_allowed(entry, _vote.slot)) return;
    var member = vs_lobby_find_member(_sender);
    if (member == undefined) return;
    var changed = (member.ready == 1) != _vote.value
        || _vote.value && struct_get_fallback(member, "vs_ready_slot", -1) != _vote.slot;
    member.ready = _vote.value ? 1 : 0;
    member.vs_ready_round = _vote.round;
    member.vs_ready_slot = _vote.slot;
    if (instance_exists(obj_multiplayer_lobby))
    {
        if (_sender == vs_online_player_id()) obj_multiplayer_lobby.isReady = _vote.value;
        if (changed) obj_multiplayer_lobby.cancelCountdown();
    }
    if (changed) vs_lobby_log("ready from=" + string(_sender) + " ready=" + string(_vote.value) + " slot=" + string(_vote.slot));
}

function vs_lobby_ready_slot_allowed(_entry, _slot)
{
    if (!vs_lobby_wp_has_slot(_slot)) return false;
    if (vs_blind_round(_entry) != "") return _slot == 0;
    // Each player checks stock file availability against their own installation.
    if (vs_live_wp_pin(_entry) != "" && is_struct(vs_live_wp_state().info))
        return array_contains(vs_live_wp_slots(vs_live_wp_state().info), _slot);
    return true;
}

function vs_lobby_member_ready(_m)
{
    if (!is_struct(_m) || _m.ready != 1) return false;
    var entry = vs_live_wp_head();
    var key = vs_lobby_round_id(entry);
    return key == "" || (struct_get_fallback(_m, "vs_ready_round", "") == key
        && vs_lobby_ready_slot_allowed(entry, struct_get_fallback(_m, "vs_ready_slot", -1)));
}

function vs_lobby_need_code()
{
    if (!vs_lobby_local_need_dl()) return 0;
    if (string_starts_with(vs_lobby_queued_chart_id(), "stock/")) return 2;
    if (vs_live_wp_pin(vs_live_wp_head()) != "")
    {
        var live = vs_live_wp_state();
        if (live.checking) return 4;
        if (live.error != "") return 6;
        if (!vs_lobby_local_missing()) return 5;
    }
    return 1;
}

function vs_lobby_write_chart_ack(_buf)
{
    var ack = vs_live_wp_ack();
    if (ack != "" && !vs_lobby_local_need_dl()) buffer_write(_buf, buffer_string, ack);
}

function vs_lobby_confirm_ready(_key, _slot)
{
    var entry = vs_live_wp_head();
    if (entry == undefined || _key != vs_lobby_round_key(entry) || !vs_lobby_wp_has_slot(_slot)) return;
    var pin = vs_live_wp_pin(entry);
    if (pin != "")
    {
        vs_live_wp_confirm(pin, _slot);
        return;
    }
    vs_lobby_ready_state().slot = _slot;
    vs_lobby_dl_reready();
}
