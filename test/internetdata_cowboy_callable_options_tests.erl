%% A `skip' or an `on_blocked' that cannot be called raised `badfun' or `badarity'
%% in the request that reached it, so a core built with one failed every request
%% (a 500 from Cowboy, for each visitor). It is refused when the core is built.
-module(internetdata_cowboy_callable_options_tests).

-include_lib("eunit/include/eunit.hrl").

an_adapter_option_that_cannot_be_called_is_refused_when_the_core_is_built_test_() ->
    Wrong = [5, undefined, null, <<"fun">>, "fun", {mod, fun_name}, fun() -> true end],
    [{lists:flatten(io_lib:format("~s => ~0p", [Name, Value])), fun() ->
        ?assertMatch({error, {bad_option, Name, Value, _}},
                     internetdata_cowboy:core(#{api_key => <<"k">>, Name => Value}))
     end} || Name <- [skip, on_blocked], Value <- Wrong].

%% The shared core's own callbacks, refused by internetdata and so through this
%% adapter's floor.
a_selector_or_a_warning_sink_that_cannot_be_called_is_refused_when_the_core_is_built_test_() ->
    [{lists:flatten(io_lib:format("~s => ~0p", [Name, Value])), fun() ->
        ?assertMatch({error, {bad_option, Name, Value, _}},
                     internetdata_cowboy:core(#{api_key => <<"k">>, Name => Value}))
     end} || Name <- [ip_selector, on_warn, on_error], Value <- [5, undefined, fun() -> <<"8.8.8.8">> end]].

a_bound_whose_limit_is_no_number_is_refused_when_the_core_is_built_test() ->
    Condition = #{resproxy => #{hits => #{lte => <<"5">>}}},
    ?assertMatch({error, {bad_option, block_condition, Condition, _}},
                 internetdata_cowboy:core(#{api_key => <<"k">>, block_condition => Condition})).

a_skip_of_the_wrong_arity_and_an_on_blocked_of_the_wrong_arity_are_refused_test_() ->
    [{"skip/2", ?_assertMatch({error, {bad_option, skip, _, _}},
                              internetdata_cowboy:core(#{api_key => <<"k">>, skip => fun(_, _) -> true end}))},
     {"on_blocked/1", ?_assertMatch({error, {bad_option, on_blocked, _, _}},
                                    internetdata_cowboy:core(#{api_key => <<"k">>, on_blocked => fun(_) -> ok end}))}].

a_callable_skip_and_on_blocked_still_build_test() ->
    {ok, #{core := Core, skip := Skip, on_blocked := OnBlocked}} =
        internetdata_cowboy:core(#{api_key => <<"k">>, skip => fun(_Req) -> true end,
                                   on_blocked => fun(Req, _Found) -> Req end}),
    ?assertEqual(true, Skip(undefined)),
    ?assertEqual(req, OnBlocked(req, undefined)),
    internetdata_middleware:close(Core).
