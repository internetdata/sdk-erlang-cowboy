%% A core given options that are no map raised `badmap', which carries them, the API
%% key among them, into the crash report.
-module(internetdata_cowboy_options_shape_tests).

-include_lib("eunit/include/eunit.hrl").

-define(KEY, <<"idk_kept-out-of-logs-3c7a">>).

a_core_given_options_that_are_no_map_is_refused_without_printing_them_test() ->
    Got = try internetdata_cowboy:core([{api_key, ?KEY}])
    catch
        Class:Reason:Stack -> {Class, Reason, Stack}
    end,
    ?assertMatch({error, {bad_option, options, not_a_map, _}}, Got),
    ?assertEqual(nomatch, binary:match(unicode:characters_to_binary(io_lib:format("~0p", [Got])), ?KEY)).
