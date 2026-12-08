// Compare the resolved installed folder with the full published manifest.
// Ignore VSOL bookkeeping, not optional playback files.
function vs_local_manifest_matches(dir, _files)
{
    if (dir == "" || !is_array(_files) || array_length(_files) == 0 || array_length(_files) > 4096) return false;
    var expected = {};
    for (var i = 0; i < array_length(_files); ++i)
    {
        var f = _files[i];
        var rel = vs_songstore_safe_relpath(f.name);
        if (rel == "") return false;
        if (vs_songstore_skip_file(rel)) continue;
        var key = string_lower(rel);
        if (struct_exists(expected, key)) return false;
        var full = dir + rel;
        if (!file_exists(full) || string_lower(sha1_file(full)) != f.sha1) return false;
        variable_struct_set(expected, key, true);
    }
    // Extra local files can change a chart, even if every server file matches.
    // Compare the directory tree without assuming which extensions affect play.
    return array_length(struct_get_names(expected)) > 0 && vs_local_manifest_no_extra(dir, expected);
}

function vs_local_manifest_no_extra(_dir, _expected)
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
