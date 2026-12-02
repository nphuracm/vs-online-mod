    var load_score = function(arg0, arg1, arg2 = false)
    {
        if (arg2)
            ini_open(working_directory + "custom_highscore");
        else
            ini_open(global.highscore_file);
