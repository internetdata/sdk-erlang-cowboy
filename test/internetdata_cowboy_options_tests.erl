%% An option the adapter does not read used to build without a word and do
%% nothing: a misspelled `on_blocked' answered a blocked visitor with the 403 the
%% default sends, and `block_conditon' blocked nobody. Building the core now warns
%% once for each such key, naming it and the nearest option, and still builds.
%%
%% The adapter's own keys, `on_blocked' and `skip', are options here and no strays
%% to the shared core, and a misspelling of either is caught and names it.
-module(internetdata_cowboy_options_tests).

-include_lib("eunit/include/eunit.hrl").

-export([log/2]).

%%% ------------------------------------------------------- the adapter's own keys

a_misspelled_on_blocked_warns_naming_both_keys_test() ->
    {{ok, Wrapper}, [{warning, Line}]} = build(#{api_key => <<"k">>, on_blocekd => fun refuse/2}),
    ?assertNotEqual(nomatch, binary:match(Line, <<"on_blocekd">>)),
    ?assertNotEqual(nomatch, binary:match(Line, <<"Did you mean on_blocked?">>)),
    %% It still builds, with the default answer in place of the one misspelled.
    ?assertEqual(error, maps:find(on_blocekd, Wrapper)),
    close(Wrapper).

a_misspelled_skip_warns_naming_both_keys_test() ->
    {{ok, Wrapper}, [{warning, Line}]} = build(#{api_key => <<"k">>, skp => fun(_) -> true end}),
    ?assertNotEqual(nomatch, binary:match(Line, <<"skp">>)),
    ?assertNotEqual(nomatch, binary:match(Line, <<"Did you mean skip?">>)),
    close(Wrapper).

%% Said once per key: the adapter and the core do not both say it.
a_misspelled_adapter_key_is_warned_of_once_test() ->
    {{ok, Wrapper}, Logged} = build(#{api_key => <<"k">>, on_blocekd => fun refuse/2, skp => fun(_) -> true end}),
    ?assertMatch([{warning, _}, {warning, _}], Logged),
    close(Wrapper).

the_adapters_own_keys_are_no_strays_test() ->
    {{ok, #{on_blocked := OnBlocked, skip := Skip} = Wrapper}, Logged} =
        build(#{api_key => <<"k">>, on_blocked => fun refuse/2, skip => fun(_) -> true end}),
    ?assertEqual([], Logged),
    ?assert(is_function(OnBlocked, 2)),
    ?assertEqual(true, Skip(undefined)),
    close(Wrapper).

%%% ------------------------------------------------------- the shared core's keys

%% A misspelling of an option the core reads is named through the adapter too.
a_misspelled_core_option_warns_naming_both_keys_test() ->
    {{ok, Wrapper}, [{warning, Line}]} = build(#{api_key => <<"k">>, block_conditon => #{is_vpn => true}}),
    ?assertNotEqual(nomatch, binary:match(Line, <<"block_conditon">>)),
    ?assertNotEqual(nomatch, binary:match(Line, <<"Did you mean block_condition?">>)),
    ?assertEqual(false, internetdata_middleware:blocking(maps:get(core, Wrapper))),
    close(Wrapper).

a_misspelled_allow_bots_warns_naming_both_keys_test() ->
    {{ok, Wrapper}, [{warning, Line}]} = build(#{api_key => <<"k">>, allow_bot => true}),
    ?assertNotEqual(nomatch, binary:match(Line, <<"allow_bot,">>)),
    ?assertNotEqual(nomatch, binary:match(Line, <<"Did you mean allow_bots?">>)),
    close(Wrapper).

a_key_that_resembles_no_option_warns_without_a_suggestion_test() ->
    {{ok, Wrapper}, [{warning, Line}]} = build(#{api_key => <<"k">>, bogus => 1}),
    ?assertNotEqual(nomatch, binary:match(Line, <<"bogus">>)),
    ?assertEqual(nomatch, binary:match(Line, <<"Did you mean">>)),
    close(Wrapper).

%% Through `on_warn', where the core's other warnings go.
a_stray_key_goes_to_on_warn_when_one_is_given_test() ->
    Self = self(),
    {{ok, Wrapper}, Logged} = build(#{api_key => <<"k">>, on_blocekd => fun refuse/2,
                                      on_warn => fun(Message) -> Self ! {warned, Message} end}),
    ?assertEqual([], Logged),
    receive {warned, Line} ->
        ?assertNotEqual(nomatch, binary:match(Line, <<"Did you mean on_blocked?">>))
    after 1000 -> erlang:error(no_warning)
    end,
    close(Wrapper).

%%% ----------------------------------------------------- a correct option set

a_full_correct_option_set_warns_nothing_test() ->
    {{ok, Wrapper}, Logged} = build(full_options()),
    ?assertEqual([], Logged),
    close(Wrapper).

%%% --------------------------------------------- named in the chain, never built

%% The middleware in the chain with no core in the protocol env looks nothing up,
%% whichever the request, so each listener says it once and not on every one.
a_chain_with_no_core_says_so_once_a_listener_and_lets_requests_through_test() ->
    Handler = log_to_self(),
    Env = #{},
    [?assertEqual({ok, Req, Env}, internetdata_cowboy:execute(Req, Env))
     || Listener <- [make_ref(), make_ref()], Path <- [<<"/a">>, <<"/b">>, <<"/c">>],
        Req <- [#{ref => Listener, path => Path}]],
    Logged = logged(),
    ok = logger:remove_handler(Handler),
    ?assertMatch([{warning, <<"internetdata: no `internetdata' key", _/binary>>},
                  {warning, <<"internetdata: no `internetdata' key", _/binary>>}], Logged).

%%% ------------------------------------------------------------- helpers

%% What `core/1' answers and what it logged at the default `on_warn'.
build(Options) ->
    Handler = log_to_self(),
    Result = internetdata_cowboy:core(Options),
    Logged = logged(),
    ok = logger:remove_handler(Handler),
    {Result, Logged}.

close(#{core := Core}) ->
    internetdata_middleware:close(Core).

%% Every option the adapter and the core read, spelled right.
full_options() ->
    #{api_key => <<"k">>,
      base_url => <<"https://api.example.test">>,
      timeout_ms => 1000,
      retries => 1,
      ip_selector => internetdata_selectors:header(<<"x-real-ip">>),
      block_condition => #{is_vpn => true},
      fail_closed => false,
      allow_bots => false,
      on_missing_field => warn,
      on_error => fun(_Message) -> ok end,
      on_blocked => fun refuse/2,
      skip => fun(_Req) -> false end}.

refuse(Req, _Found) ->
    Req.

log_to_self() ->
    Id = list_to_atom("internetdata_cowboy_options_" ++ integer_to_list(erlang:unique_integer([positive]))),
    ok = logger:add_handler(Id, ?MODULE, #{level => all, config => #{pid => self()}}),
    Id.

%% The logger handler: each event goes to the test process.
log(#{level := Level, msg := Msg}, #{config := #{pid := Pid}}) ->
    Line = case Msg of
        {string, Text} -> iolist_to_binary(Text);
        {Format, Args} when is_list(Format) -> iolist_to_binary(io_lib:format(Format, Args));
        {report, Report} -> iolist_to_binary(io_lib:format("~p", [Report]))
    end,
    Pid ! {logged, Level, Line},
    ok.

%% What was logged since the last read, in order, as `{Level, Line}'.
logged() ->
    receive
        {logged, Level, Line} -> [{Level, Line} | logged()]
    after 0 ->
        []
    end.
