function ReplayMeta() constructor {
    core = 2;
    game = "";
    ruleset = "";
    environment = {};
    chart_fingerprint = "";
    mapping = [];
    final_environment = {};

    song = {
        chart_id: "",       // global.ch_load
        title: "",          // global.songname
        artist: "",         // global.songartist
        difficulty: "",     // global.df_load
        note_count: 0       // global.notecount
    };

    // 内置谱面为 .vsb，自定义谱面为 .vsc / .vsm；文件不存在时留空
    sha256 = {
        chart: "",
        chart_file: "",
        mods: "",
        mods_file: "",
        data_win: ""
    };

    result = {
        acrit: 0,
        crit: 0,
        great: 0,
        good: 0,
        miss: 0,
        acc_score: 0,       // global.currentscore
        ex_score: 0,        // global.gamescore
        max_ex_score: 0,    // global.notecount * 3
        max_combo: 0,
        health_ratio: -1,   // [0,1]，谱面没有血条时为 -1
        completed: false
    };

    player = {
        name: "",           // global.name
        title: -1
    };

    // 影响判定时钟与回放速度的设置，回放播放时需要按此还原
    settings = {
        rate: 1,            // cc.song_speed
        timing_offset: 0,   // global.op_timing_offset，毫秒
        gimmick_offset: 0,  // global.op_gimmick_offset，毫秒
        autoplay: false,
        challenge: {
            soundscan_challenge: -1,
            arcade_vice_level: 0
        },
        // 判定上下文：不同 gauge / 挑战会改变 cc.timings 和血量增减，失败局必须一起还原
        judge: {
            has_context: false,
            blocking: "unknown",
            timings: [35, 70, 110, 150, 200],
            gauge_active: false,
            gauge_name: "",
            gauge_index: 0,
            gauge_gain: 0,
            gauge_loss: 0,
            gauge_max: 100,
            gauge_start: 100,
            gauge_no_fail: false
        }
    };

    created_ticks = "";      // 成绩创建时间，Windows FILETIME ticks
}


/// Frames use flat blocks to avoid allocating a struct per input poll.
/// us, song ms, judgement ms, rate, offset, slots, lanes, flags, phases
function Replay() constructor {
    meta = new ReplayMeta();
    blocks = [];
    frames = 0;
    ledger = [];
    decisions = [];
    changes = [];
    sealed = false;
    cancelled = false;

    static append = function(_us, _song, _judge, _rate, _offset, _slots, _lanes, _flags, _phases) {
        var _b = frames div 256;
        if ((frames mod 256) == 0) array_push(blocks, []);
        array_push(blocks[_b], _us, _song, _judge, _rate, _offset, _slots, _lanes, _flags, _phases);
        frames++;
    };

    static at = function(_i, _field) {
        return blocks[_i div 256][(_i mod 256) * 9 + _field];
    };

    static last_ms = function() {
        return frames == 0 ? 0 : at(frames - 1, 1);
    };
}
