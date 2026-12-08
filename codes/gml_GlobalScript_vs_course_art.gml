// Resolve stock jackets from the installed song metadata. Use the same media
// cache as Chart Downloader for the server's pinned community artwork.
function vs_courses_resolve_card_art(_card)
{
    var out = [];
    for (var i = 0; i < array_length(_card.jackets); ++i)
    {
        var pin = _card.jackets[i];
        if (!is_struct(pin) || !vs_lobby_wp_has_slot(pin.slot))
        {
            array_push(out, undefined);
            continue;
        }
        var url = struct_get_fallback(pin, "jacketUrl", "");
        var tile = { spr: -1, key: "", url: url };
        if (pin.stock || struct_get_fallback(pin, "installed", false))
        {
            var row = pin.stock ? vs_course_stock_row(pin.chartSlug) : vs_course_community_row(pin.chartSlug);
            if (row != undefined) tile.spr = song_get_info(row, "jacket", pin.slot);
        }
        else if (url != "")
        {
            tile.key = "course-jacket-" + sha1_string_utf8(screen_server + "|" + url + "|" + struct_get_fallback(pin, "assetKey", ""));
        }
        array_push(out, tile);
    }
    _card.art = out;
}

function vs_courses_queue_art()
{
    // Nearest cards first. The shared downloader caps its queue; feed it at
    // most one request per Step and let rapid scrolling settle before we queue.
    var slots = [catalog_index, catalog_index - 1, catalog_index + 1, catalog_index - 2, catalog_index + 2];
    var settled = abs(rail_position - catalog_index) < 0.15;
    var can_queue = settled && array_length(global.vs_media_q) < 3;
    for (var i = 0; i < array_length(slots); ++i)
    {
        var idx = slots[i];
        if (idx < 0 || idx >= array_length(catalog)) continue;
        var card = catalog[idx];
        if (card.art == undefined) vs_courses_resolve_card_art(card);
        if (!can_queue) continue;
        for (var j = 0; j < array_length(card.art); ++j)
        {
            var tile = card.art[j];
            if (tile == undefined || tile.key == "" || struct_get_fallback(global.vs_jk_fail, tile.key, false)) continue;
            if (vs_media_jacket(tile.key) != -1 || vs_courses_jacket_pending(tile.key)) continue;
            vs_media_request("jacket", tile.key, tile.url);
            can_queue = false;
            break;
        }
    }
}

function vs_courses_jacket_pending(_key)
{
    if (_key == global.vs_media_id || _key == global.vs_jk_load_key) return true;
    for (var i = 0; i < array_length(global.vs_media_q); ++i)
        if (global.vs_media_q[i].id == _key) return true;
    return false;
}

function vs_courses_retry_art()
{
    for (var i = 0; i < array_length(catalog); ++i)
    {
        var art = catalog[i].art;
        if (!is_array(art)) continue;
        for (var j = 0; j < array_length(art); ++j)
            if (art[j] != undefined && art[j].key != "") variable_struct_remove(global.vs_jk_fail, art[j].key);
    }
}

function vs_courses_draw_jacket(_sprite, _x, _y, _w, _h)
{
    var sw = sprite_get_width(_sprite), sh = sprite_get_height(_sprite);
    if (sw <= 0 || sh <= 0) return;
    // Center crop each jacket to its stage strip without stretching it.
    var scale = max(_w / sw, _h / sh);
    var cw = _w / scale, ch = _h / scale;
    draw_sprite_part_ext(_sprite, 0, (sw - cw) / 2, (sh - ch) / 2, cw, ch, _x, _y,
        scale, scale, c_white, 1);
}
