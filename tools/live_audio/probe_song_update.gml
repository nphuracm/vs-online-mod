// Run as pre-init Create on a disposable install, not a player profile.
function vs_update_probe_write(_path, _text)
{
    vs_songstore_ensure_dir(vs_songstore_parent(_path));
    var handle = file_text_open_write(_path);
    if (handle < 0) throw "Could not create fixture " + _path;
    file_text_write_string(handle, _text);
    file_text_close(handle);
    return vs_song_update_hash(_path);
}

function vs_update_probe_check(_ok, _label)
{
    if (!_ok) throw "VS_UPDATE_PROBE FAIL " + _label;
    show_debug_message("VS_UPDATE_PROBE ok " + _label);
}

var charts = vs_csm_save_songs_root();
var cid = "vsol-update-probe-" + string(get_timer());
var root = charts + cid + "/";
var fixture = charts + ".vsol-stage/" + cid + "/fixture/";
vs_update_probe_check(!directory_exists(root) && !directory_exists(fixture), "fresh fixture");
var info = vs_update_probe_write(root + "info.json", "{}");
var local = vs_update_probe_write(root + "FINALE.vsc", "local");
var extra = vs_update_probe_write(root + "cmpf/old.vsmpf", "extra");
var upstream = vs_update_probe_write(fixture + "next.vsc", "upstream");
var newer = vs_update_probe_write(fixture + "newer.vsc", "newer");
var old = { chartId: cid, serverId: "probe", downloadedAt: 10 };
var marker = root + ".vs_download.json";
vs_update_probe_write(marker, json_stringify(old));
var st = { chartId: cid, serverId: "probe", name: "Probe", need: [], update: undefined, backups: 0, backupPath: "" };
var detail = { chartId: cid, liveRevision: "test-1", files: [
    { name: "info.json", sha256: info, url: "fixture" },
    { name: "FINALE.vsc", sha256: upstream, url: "fixture" }
] };
var why = vs_song_update_start(st, detail);
vs_update_probe_check(why == "" && array_length(st.need) == 1, "plan legacy update " + why);
vs_songstore_ensure_dir(vs_songstore_parent(st.need[0].localPath));
file_copy(fixture + "next.vsc", st.need[0].localPath);
vs_update_probe_check(vs_song_update_hash(root + "FINALE.vsc") == local, "original untouched until commit");
why = vs_song_update_commit(st);
vs_update_probe_check(why == "" && st.backups == 2, "commit legacy update " + why);
var backups = st.backupPath;
vs_update_probe_check(vs_song_update_hash(backups + "FINALE.vsc.vsolbak") == local
    && vs_song_update_hash(backups + "cmpf/old.vsmpf.vsolbak") == extra, "preserve both originals");
vs_update_probe_check(!file_exists(root + "cmpf/old.vsmpf") && vs_song_update_hash(root + "FINALE.vsc") == upstream, "publish exact folder");
vs_songstore_destroy_dir(st.update.stage);
var saved = vs_csm_read_json_file(marker);
vs_update_probe_check(saved.revision == "test-1" && struct_get(saved.files, "finale.vsc") == upstream
    && saved.downloadedAt == 10, "record installed baseline");

st.need = [];
detail.liveRevision = "test-2";
detail.files[1].sha256 = newer;
why = vs_song_update_start(st, detail);
vs_update_probe_check(why == "" && array_length(st.need) == 1, "plan clean update");
vs_songstore_ensure_dir(vs_songstore_parent(st.need[0].localPath));
file_copy(fixture + "newer.vsc", st.need[0].localPath);
why = vs_song_update_commit(st);
vs_update_probe_check(why == "" && st.backups == 0 && vs_song_update_hash(root + "FINALE.vsc") == newer,
    "do not back up an untouched prior revision " + why);
vs_songstore_destroy_dir(st.update.stage);

st.need = [];
vs_update_probe_write(root + "blocked/engine.stats", "keep");
detail.liveRevision = "test-3";
detail.files[1].sha256 = upstream;
array_push(detail.files, {name: "blocked", sha256: newer, url: "fixture"});
why = vs_song_update_start(st, detail);
vs_update_probe_check(why == "" && array_length(st.need) == 2, "plan blocked update");
for (var i = 0; i < array_length(st.need); i++)
{
    var item = st.need[i];
    vs_songstore_ensure_dir(vs_songstore_parent(item.localPath));
    file_copy(fixture + (item.name == "blocked" ? "newer.vsc" : "next.vsc"), item.localPath);
}
why = vs_song_update_commit(st);
vs_update_probe_check(why != "" && !st.update.recover && vs_song_update_hash(root + "FINALE.vsc") == newer
    && file_exists(root + "blocked/engine.stats") && vs_csm_read_json_file(marker).revision == "test-2", "roll back on commit failure");
vs_songstore_destroy_dir(st.update.stage);
file_delete(marker);
why = vs_song_update_start(st, detail);
vs_update_probe_check(why != "" && vs_song_update_hash(root + "FINALE.vsc") == newer, "protect untracked folder");
vs_songstore_destroy_dir(root);
vs_songstore_destroy_dir(charts + ".vsolbak/" + cid + "/");
vs_songstore_destroy_dir(charts + ".vsol-stage/" + cid + "/");
show_debug_message("VS_UPDATE_PROBE PASS");
game_end();
