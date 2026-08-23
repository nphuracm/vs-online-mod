            if (struct_exists(global.song_list[i], "is_custom"))
            {
                if (vs_online_is_custom())
                    scores[d] = vs_csm_hs_empty_row();
                else
                    scores[d] = load_score(global.song_list[i].chart_id, diff_names[d], true);
            }
            else
                scores[d] = load_score(string(i), diff_names[d]);
