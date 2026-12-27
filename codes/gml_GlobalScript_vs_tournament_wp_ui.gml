// Tournament participant room renderer.
function vs_tournament_wp_ui_active()
{
    return vs_online_is_custom()
        && variable_global_exists("vs_tournament_wp_room")
        && is_struct(global.vs_tournament_wp_room)
        && struct_get_fallback(global.vs_tournament_wp_room, "active", false);
}

// The seat card mirrors the stock Worldcross roster card: the class and rate
// are the profile values the game itself reports in SendPlayerInfoPacket
// (global.highest_class / global.rscore), carried on the seat view. They are not
// derived from the server's B40, which is a different number entirely.
function vs_tournament_wp_ui_draw_card(_member, _x, _y)
{
    draw_sprite(sp_wc_player, 0, _x, _y);
    // The mockup's empty seat says "Waiting for player" until that player
    // actually claims the seat; an assigned-but-absent player has no card yet.
    var claimed = is_struct(_member) && floor(real(struct_get_fallback(_member, "claimedAtMs", 0))) > 0;
    if (!claimed)
    {
        draw_set_color(c_white);
        draw_set_font(global.default_font);
        draw_text_o(_x + 32, _y + 13, "Waiting for player");
        return;
    }

    var playerId = string(struct_get_fallback(_member, "playerId", ""));
    var avatar = vs_online_avatar_sprite(string(struct_get_fallback(_member, "name", "Player")));
    var avatarUrl = string(struct_get_fallback(_member, "avatar", ""));
    if (avatarUrl != "" && playerId != "")
    {
        var cachedAvatar = vs_online_avatar_ensure(playerId, vs_online_avatar_abs_url(avatarUrl));
        if (cachedAvatar != undefined) avatar = cachedAvatar;
    }
    if (avatar != undefined && sprite_exists(avatar))
        draw_sprite_stretched(avatar, 0, _x + 5, _y + 5, 23, 23);

    draw_set_color(struct_get_fallback(_member, "ready", false) ? c_lime : c_white);
    draw_set_font(global.default_font);
    draw_text_o(_x + 32, _y + 4, truncate_string(string(struct_get_fallback(_member, "name", "Player")), 112));
    // A server that predates the seat card sends no rate/class at all; never
    // invent a 0 for it.
    if (variable_struct_exists(_member, "class") && variable_struct_exists(_member, "rate"))
    {
        var classNumber = floor(real(struct_get_fallback(_member, "class", 0)));
        draw_set_color(c_white);
        draw_text_o(_x + 32, _y + 13, classNumber == 0 ? "No Class" : (classNumber == 13 ? "Class Ω" : "Class " + string(classNumber)));
        draw_text_o(_x + 32, _y + 22, string(floor(real(struct_get_fallback(_member, "rate", 0)))));
    }
}

function vs_tournament_wp_draw()
{
    draw_set_default();
    // Brightness -127 corresponds to a 50% black overlay on the mockup.
    draw_set_alpha(0.5);
    draw_set_color(c_black);
    draw_rectangle(0, 0, 320, 180, false);
    draw_set_alpha(1);
    draw_set_color(c_white);

    var tournamentState = global.vs_tournament_wp_room;
    var match = struct_get_fallback(tournamentState, "match", undefined);
    if (!is_struct(match)) return;
    var seats = struct_get_fallback(match, "seats", []);
    if (!is_array(seats)) seats = [];
    var status = string(struct_get_fallback(match, "status", "waiting_for_players"));
    var currentRound = struct_get_fallback(match, "currentRound", 0);
    var rounds = struct_get_fallback(match, "rounds", []);
    var roundSelected = currentRound > 0 && is_array(rounds) && array_length(rounds) >= currentRound;
    var localPlayerId = string(struct_get_fallback(tournamentState, "localPlayerId", ""));
    var localSeat = undefined;
    for (var seatIndex = 0; seatIndex < array_length(seats); seatIndex++)
    {
        var seat = seats[seatIndex];
        if (string(struct_get_fallback(seat, "playerId", "")) == localPlayerId) localSeat = seat;
    }
    var localReady = is_struct(localSeat) && struct_get_fallback(localSeat, "ready", false);
    var localConnected = is_struct(localSeat) && struct_get_fallback(localSeat, "connected", false)
        && vs_ws_is_open();
    // The room owns the countdown so the stock cues and the overlay agree.
    var countdown = instance_exists(obj_multiplayer_lobby)
        ? obj_multiplayer_lobby.countdown : struct_get_fallback(tournamentState, "countdown", -1);
    var readyPrompt = roundSelected && localConnected && !localReady
        && (status == "ready" || status == "waiting_for_players");
    var code = string(struct_get_fallback(match, "code", ""));
    var operatorName = string(struct_get_fallback(match, "organizerName", "Tournament operator"));
    var round = roundSelected ? rounds[currentRound - 1] : undefined;
    // A blind round hides its chart until it starts: the server never sent the
    // identity, and the overlay must not invent one.
    var blind = is_struct(round) && struct_get_fallback(round, "blind", false)
        && struct_get_fallback(round, "completedAtMs", 0) == 0;
    var live = vs_live_session();
    var preparing = is_struct(round) && live != undefined && live.origin == "tournament"
        && live.phase == "staging"
        && string(struct_get_fallback(live.context, "roundId", "")) == vs_tournament_wp_round_id(round);

    draw_set_color(c_white);
    draw_set_font(global.default_font);
    // Header baselines follow the mockup: ink rows 16 / 27 / 38.
    var link = vs_tournament_link();
    if (is_struct(link)) link.draw_header();
    else
    {
        draw_text_o(11, 14, "Tournament Worldcross Play");
        draw_text_ext(11, 25, "Room code: " + code, 10, 298);
        draw_text_ext(11, 36, "Tournament operator: " + operatorName, 10, 298);
    }
    // The mockup leaves one free line between the header and the seat labels.
    // The selected chart lives there, and a transient status replaces it instead
    // of being drawn on top of it.
    var statusShown = vs_tournament_wp_draw_status(46);
    draw_set_color(c_white);
    if (!statusShown && is_struct(round))
    {
        if (is_struct(link)) draw_text_ext(11, 46, link.chartLabel, 10, 298);
        else if (blind)
        {
            draw_text_ext(11, 46, "Chart: ???????   (blind)", 10, 298);
        }
        else
        {
            var roundName = string(struct_get_fallback(round, "name", struct_get_fallback(round, "chartId", "Selected chart")));
            var roundDifficulty = struct_get_fallback(round, "backstage", false)
                ? "BACKSTAGE" : string_upper(string(struct_get_fallback(round, "difficulty", "")));
            draw_text_ext(11, 46, "Chart: " + roundName + "   " + roundDifficulty, 10, 298);
        }
    }
    draw_set_color(c_white);
    draw_text_o(9, 62, "1P");
    draw_text_o(165, 62, "2P");
    for (var seatNumber = 1; seatNumber <= 2; seatNumber++)
    {
        var seatMember = undefined;
        for (var memberIndex = 0; memberIndex < array_length(seats); memberIndex++)
            if (struct_get_fallback(seats[memberIndex], "seat", 0) == seatNumber) seatMember = seats[memberIndex];
        vs_tournament_wp_ui_draw_card(seatMember, seatNumber == 1 ? 8 : 164, 74);
    }

    // Footer prompts are the four maintextstate mockups: two lines whose ink
    // lands on rows 126 and 137, and only the actionable line is yellow.
    var line1 = "";
    var line2 = "";
    var line1Color = c_white;
    var line2Color = c_white;
    if (status == "in_progress" && countdown >= 0)
    {
        // maintextstate3.1: the countdown takes the first line alone.
        line1 = "Starting in " + string(countdown) + "...";
        line1Color = c_yellow;
    }
    else if (status == "in_progress" || status == "results_pending" || status == "round_complete"
        || status == "complete" || status == "cancelled")
    {
        // Tour-specific states the mockups do not cover. Keep the geometry and
        // leave the operator-facing outcome on the second line.
        line1 = "BACK: Leave";
        if (status == "in_progress") line2 = "Round in progress";
        else if (status == "results_pending") line2 = "Waiting for the opponent's result";
        else if (status == "round_complete") line2 = "Round complete. Waiting for the operator";
        else if (status == "complete") line2 = "Tournament complete";
        else line2 = "Tournament cancelled";
        if (status == "complete")
        {
            line1Color = c_lime;
            line2Color = c_lime;
        }
        else if (status == "cancelled") line2Color = c_red;
    }
    else if (!localConnected)
    {
        line1 = "BACK: Leave";
        line2 = "Connecting to tournament room...";
        line2Color = c_yellow;
    }
    else if (localReady)
    {
        // maintextstate3.
        line1 = "BACK: Not Ready";
        line1Color = c_yellow;
        line2 = is_struct(link) ? "Waiting for the other side..." : "Waiting for the operator to start...";
    }
    else if (preparing || struct_get_fallback(tournamentState, "pendingReady", false))
    {
        line1 = "BACK: Leave";
        line2 = preparing ? vs_live_transfer_label(live) : "Confirming readiness...";
        line2Color = c_yellow;
    }
    else if (readyPrompt)
    {
        // maintextstate2.
        line1 = "BACK: Leave";
        line2 = "CONFIRM: Options/Ready";
        line2Color = c_yellow;
    }
    else
    {
        // maintextstate1.
        line1 = "BACK: Leave";
        line2 = "Waiting for the operator to select a chart";
    }
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
    draw_set_font(global.default_font);
    if (line1 != "")
    {
        draw_set_color(line1Color);
        draw_text_o(11, 124, line1);
    }
    if (line2 != "")
    {
        draw_set_color(line2Color);
        draw_text_ext(11, 135, line2, 10, 298);
    }
    draw_set_color(c_white);
    draw_set_halign(fa_left);
    if (is_struct(link) && struct_exists(link, "draw_interference")) link.draw_interference();
}

// Cooperative results have no winner. Use the two-seat panel's footer for
// the judgement key and keep the ordinary Results detail toggle intact.
function vs_tournament_link_draw_results()
{
    draw_set_font(global.default_font);
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
    var members = o_st_handle.lobbyMembers;
    var w = sprite_width - 6;
    for (var i = 0; i < array_length(members); i++)
    {
        var m = members[i];
        var row = y + 3 + i * 34;
        draw_set_color(c_white);
        draw_text(x + 3, row, truncate_string(m.name, w));
        draw_text(x + 3, row + 10, format_score(vs_member_get_score(m)));
        var counts = m.judgements;
        var line = string(counts.acrit) + "/" + string(counts.crit) + "/" + string(counts.great)
            + "/" + string(counts.good) + "/" + string(counts.miss);
        draw_set_color(make_color_rgb(140, 231, 220));
        draw_text_transformed(x + 3, row + 20, line, min(1, w / string_width(line)), 1, 0);
    }
    draw_set_color(c_white);
    draw_text(x + 3, y + sprite_height - 13, "A.C/C/GR/GD/MS");
}

function vs_tournament_wp_draw_status(_y)
{
    var st = vs_tournament_wp_state();
    if (st.statusText != "" && current_time < struct_get_fallback(st, "statusUntil", 0))
    {
        draw_set_color(c_yellow);
        draw_set_halign(fa_left);
        draw_set_font(global.default_font);
        draw_text_ext(11, _y, st.statusText, 10, 298);
        return true;
    }
    return false;
}
