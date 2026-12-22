%% Options the shared core reads as of internetdata 2.7.0, and so through this
%% adapter's floor: an unset `timeout_ms' or `retries' is the middleware's default
%% and a bad one is refused when the core is built, an `xff' depth that is no count
%% is refused where the selector is built, and an empty `api_key' and a misspelled
%% bound operator are warned of, as a misspelled option is.
-module(internetdata_cowboy_option_floor_tests).

-include_lib("eunit/include/eunit.hrl").

an_unset_timeout_or_retries_reads_as_the_middlewares_default_test_() ->
    [{lists:flatten(io_lib:format("~p", [Unset])), fun() ->
        {ok, #{core := Core} = Wrapper} =
            internetdata_cowboy:core(#{api_key => <<"k">>, timeout_ms => Unset, retries => Unset}),
        Client = maps:get(client, Core),
        ?assertEqual({2500, 0}, {maps:get(timeout_ms, Client), maps:get(retries, Client)}),
        close(Wrapper)
     end} || Unset <- [undefined, null, nil]].

a_timeout_or_retries_that_is_no_number_is_refused_when_the_core_is_built_test_() ->
    [?_assertMatch({error, {bad_option, timeout_ms, -1, _}},
                   internetdata_cowboy:core(#{api_key => <<"k">>, timeout_ms => -1})),
     ?_assertMatch({error, {bad_option, timeout_ms, <<"x">>, _}},
                   internetdata_cowboy:core(#{api_key => <<"k">>, timeout_ms => <<"x">>})),
     ?_assertMatch({error, {bad_option, retries, -1, _}},
                   internetdata_cowboy:core(#{api_key => <<"k">>, retries => -1}))].

an_xff_depth_that_is_no_count_is_refused_where_the_selector_is_built_test_() ->
    [?_assertError({badarg, {depth, -1}}, internetdata_selectors:xff(-1)),
     ?_assertError({badarg, {depth, 1.5}}, internetdata_selectors:xff(1.5))].

an_empty_key_warns_through_on_warn_test_() ->
    [{lists:flatten(io_lib:format("~0p", [Key])), fun() ->
        {{ok, Wrapper}, [Line]} = built(#{api_key => Key}),
        ?assertNotEqual(nomatch, binary:match(Line, <<"api_key">>)),
        close(Wrapper)
     end} || Key <- ["", <<"  ">>]].

a_misspelled_bound_operator_warns_through_on_warn_test() ->
    {{ok, Wrapper}, [Line]} = built(#{api_key => <<"k">>,
                                      block_condition => #{resproxy => #{hits => #{gtee => 5}}}}),
    ?assertNotEqual(nomatch, binary:match(Line, <<"resproxy.hits.gtee">>)),
    ?assertNotEqual(nomatch, binary:match(Line, <<"Did you mean gte?">>)),
    close(Wrapper).

a_bound_spelled_right_warns_nothing_test() ->
    {{ok, Wrapper}, Lines} = built(#{api_key => <<"k">>,
                                     block_condition => #{resproxy => #{hits => #{gte => 5, lt => 9}}}}),
    ?assertEqual([], Lines),
    close(Wrapper).

%%% ------------------------------------------------------------- helpers

%% What `core/1' answers and what it warned of through `on_warn'.
built(Options) ->
    Self = self(),
    Result = internetdata_cowboy:core(Options#{on_warn => fun(Message) -> Self ! {warned, Message} end}),
    {Result, warned()}.

warned() ->
    receive
        {warned, Line} -> [Line | warned()]
    after 0 ->
        []
    end.

close(#{core := Core}) ->
    internetdata_middleware:close(Core).
