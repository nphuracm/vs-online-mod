// CSM image provider. Only this binding opens the separately built WIC DLL.
function csm_vfs_image_calls()
{
    static tried = false;
    static api = undefined;
    if (tried) return api;
    tried = true;
    var dll = program_directory + "csm_vfs_image.dll";
    if (os_type != os_windows || !file_exists(dll)) return undefined;
    try
    {
        var version = external_define(dll, "csm_vfs_image_version", dll_cdecl, ty_real, 0);
        global.csm_image_observed_version = external_call(version);
        if (global.csm_image_observed_version == 2)
            api = {
                layout: external_define(dll, "csm_vfs_image_layout", dll_cdecl, ty_real, 2, ty_real, ty_real),
                decode: external_define(dll, "csm_vfs_image_decode", dll_cdecl, ty_real, 4, ty_real, ty_real, ty_real, ty_real)
            };
    }
    catch (_e) { show_debug_message("[CSM VFS Image] Could not load the decoder: " + string(_e)); }
    return api;
}

function csm_vfs_image_ready()
{
    return csm_vfs_image_calls() != undefined;
}

function csm_vfs_image_load_sprite(_buf, _size, _frames, _removeback, _smooth, _x, _y)
{
    if (!buffer_exists(_buf) || _size < 8 || _size > 67108864 || _size != buffer_get_size(_buf)
        || _frames < 1 || _frames > 512 || floor(_frames) != _frames) return -1;
    // GameMaker imports only the first GIF image, not a horizontal strip.
    if ((buffer_peek(_buf, 0, buffer_u32) & 0xFFFFFF) == 0x464947) _frames = 1;
    var api = csm_vfs_image_calls();
    if (api == undefined) return -1;
    var address = real(int64(buffer_get_address(_buf)));
    var bytes = _size;
    var layout = external_call(api.layout, address, bytes);
    if (layout <= 0) {
        show_debug_message("[CSM VFS Image] Cannot read image header, bytes=" + string(bytes));
        return -1;
    }
    var h = floor(layout / 65536), w = layout - h * 65536;
    var fw = floor(w / _frames);
    if (fw < 1 || h < 1 || fw * _frames != w || w > 8192 || h > 8192 || w * h > 16777216) return -1;

    var pixels = buffer_create(w * h * 4, buffer_fixed, 1);
    if (!buffer_exists(pixels)) return -1;
    var spr = -1, surf = -1;
    try
    {
        if (external_call(api.decode, address, bytes, real(int64(buffer_get_address(pixels))), w * h * 4) == layout)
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
        show_debug_message("[CSM VFS Image] Sprite load failed: " + string(_e));
    }
    if (surface_exists(surf)) surface_free(surf);
    buffer_delete(pixels);
    if (!sprite_exists(spr)) show_debug_message("[CSM VFS Image] Could not create sprite " + string(w) + "x" + string(h));
    return spr;
}

