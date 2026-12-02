// arg1:diff_name
var statName = baseName + ".stats";
var baseCustomName = vs_csm_stat_dir(arg0) + arg1;
var customLoadDir = vs_csm_load_dir_from_id(arg0);
var customChartName = customLoadDir + arg1 + ".vsc";
var customModName = customLoadDir + arg1 + ".vsm";
// Same GLOBAL.vsm fallback as load_text_mods: hash the file that actually
// supplies the gimmicks, or the .stats_custom cache goes stale.
if (!file_exists(customModName))
{
    customModName = customLoadDir + "GLOBAL.vsm";
    if (!file_exists(customModName))
        customModName = undefined;
}
var customStatName = baseCustomName + ".stats_custom";
var finalstatName = "";
var is_custom_chart = false;
