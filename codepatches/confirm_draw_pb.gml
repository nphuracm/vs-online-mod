        // Download Play can open this menu without an installed song or PB row.
        var pb_row = vs_csm_hs_row(song.song_id, diff_names[i]);
        if (!is_struct(pb_row)) continue;
        var pb = struct_get_fallback(pb_row, "score", undefined);
        if (pb == undefined) continue;
        if (!betweenspace_mode)
        {
            draw_set_halign(fa_right);
            var score_text = format_score(pb);
            draw_text_outlined(203, 11 + (i * 18), score_text, 16777215, 0);
            score_width = string_width(score_text);
        }
        draw_text_outlined(203 - score_width - 6, 11 + (i * 18), get_grade_string(get_score_grade(pb)), 16777215, 0);
