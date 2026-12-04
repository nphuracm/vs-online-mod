function vs_live_decode_sprite(_buf, _size, _frames, _removeback, _smooth, _x, _y)
{
    if (_size <= 0 || _frames < 1 || _frames > 512) return -1;
    var api = vs_live_image_api();
    if (api == undefined) return -1;
    var addr = string(buffer_get_address(_buf));
    var layout;
    try { layout = external_call(api.layout, addr, _size); }
    catch (_e) { return -1; }
    var h = floor(layout / 65536), w = layout - h * 65536;
    var fw = floor(w / _frames);
    if (fw < 1 || h < 1 || fw * _frames != w) return -1;
    var pixels = buffer_create(w * h * 4, buffer_fixed, 1);
    if (!buffer_exists(pixels)) return -1;
    var spr = -1, surf = -1;
    try
    {
        if (external_call(api.decode, addr, _size, string(buffer_get_address(pixels)), w * h * 4) == 1)
        {
            surf = surface_create(w, h);
            if (surface_exists(surf))
            {
                buffer_set_surface(pixels, surf, 0);
                spr = sprite_create_from_surface(surf, 0, 0, fw, h, _removeback, _smooth, _x, _y);
                if (sprite_exists(spr))
                    for (var i = 1; i < _frames; i++) sprite_add_from_surface(spr, surf, i * fw, 0, fw, h, _removeback, _smooth);
            }
        }
    }
    catch (_e)
    {
        if (sprite_exists(spr)) sprite_delete(spr);
        spr = -1;
    }
    if (surface_exists(surf)) surface_free(surf);
    buffer_delete(pixels);
    return spr;
}

function vs_live_image_api()
{
    if (!variable_global_exists("vs_live_image_calls"))
    {
        var dll = program_directory + "vividstasis_optimization.dll";
        try
        {
            global.vs_live_image_calls = {
                layout: external_define(dll, "vs_live_image_layout", dll_cdecl, ty_real, 2, ty_string, ty_real),
                decode: external_define(dll, "vs_live_image_decode", dll_cdecl, ty_real, 4, ty_string, ty_real, ty_string, ty_real)
            };
        }
        catch (_e) { global.vs_live_image_calls = undefined; }
    }
    return global.vs_live_image_calls;
}
