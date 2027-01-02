%% The adapter against a REAL Cowboy server on a real socket, plus the shared
%% conformance corpus asserted end to end rather than against the core.
%%
%% What is NOT here is the condition matrix, fail-open and the selectors: those
%% are framework-independent and are asserted once for Erlang, in the
%% internetdata package's own suite. Repeating them per adapter is how two
%% adapters end up disagreeing about which copy is right.
%%
%% A loopback client makes `cowboy_req:peer/1' a bogon, which is answered
%% locally without a request. Anything that needs a served answer therefore has
%% to arrive wearing a public address, through a selector.
-module(internetdata_cowboy_tests).

-include_lib("eunit/include/eunit.hrl").

%% Cowboy calls init/2 on the handler MODULE, and both the app under test and
%% the stub API are handlers, so one callback serves both and the route's own
%% state says which.
-export([init/2]).
%% The logger handler callback of the test of the default `on_error'.
-export([log/2]).

-define(PUBLIC_IP, <<"45.83.91.1">>).
-define(GOOGLEBOT, <<"Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)">>).
-define(SPOOFED, <<"Mozilla/5.0 (compatible; bingbot/2.0; +http://www.bing.com/bingbot.htm)">>).

%% The README's first condition.
-define(COUNTRIES, #{location => #{country => [<<"CU">>, <<"IR">>, <<"KP">>]}}).

%%% ---------------------------------------------------------------- the corpus

corpus_conditions_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1,
     {inparallel,
      [{binary_to_list(Name), fun() -> assert_condition(Case) end}
       || #{<<"name">> := Name} = Case <- corpus(<<"conditions">>)]}}.

assert_condition(#{<<"condition">> := Condition, <<"expect">> := Expect, <<"why">> := Why} = Case) ->
    {Ip, Body} = fixture(Case),
    Api = api(Body),
    Warnings = collector(),
    App = app(#{
        base_url => base_url(Api),
        retries => 0,
        ip_selector => fun(_View) -> Ip end,
        block_condition => Condition,
        on_warn => sink(Warnings)
    }),

    {Status, Seen} = get(App, "/", []),

    Want = case maps:get(<<"blocked">>, Expect) of true -> 403; false -> 200 end,
    ?assertEqual({Want, Why}, {Status, Why}),
    %% The status alone passes every case the condition lets through with the
    %% middleware removed, so the handler must also see the answer it attached.
    case Status of
        403 -> ?assertEqual({#{<<"error">> => <<"access denied">>}, Why}, {Seen, Why});
        200 -> ?assertEqual({attached(Case, Ip), Why}, {maps:with(maps:keys(attached(Case, Ip)), Seen), Why})
    end,
    Missing = maps:get(<<"missing">>, Expect, []),
    Reported = [W || W <- seen(Warnings), binary:match(W, <<"can never match">>) =/= nomatch],
    ?assertEqual({min(length(Missing), 1), Why}, {length(Reported), Why}),
    [?assertNotEqual({M, nomatch}, {M, binary:match(hd(Reported), M)}) || M <- Missing],
    stop(App),
    stop(Api).

%%% ------------------------------------------------- what only Cowboy can show

enriches_the_request_and_leaves_the_decision_to_the_handler_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{<<"is_vpn">> => true}),
        App = app(#{base_url => base_url(Api), ip_selector => fun(_) -> ?PUBLIC_IP end}),

        {200, Body} = get(App, "/", []),

        ?assertEqual(true, maps:get(<<"attached">>, Body)),
        ?assertEqual(<<"AT">>, maps:get(<<"country">>, Body)),
        ?assertEqual(true, maps:get(<<"is_vpn">>, Body)),
        ?assertEqual(?PUBLIC_IP, maps:get(<<"ip">>, Body)),
        ?assertEqual([?PUBLIC_IP], asked(Api)),
        stop(App),
        stop(Api)
    end}.

a_blocked_request_never_reaches_the_handler_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(located(<<"IR">>)),
        App = app(#{base_url => base_url(Api), ip_selector => fun(_) -> ?PUBLIC_IP end,
                    block_condition => ?COUNTRIES}),

        {Status, Body} = get(App, "/", []),

        ?assertEqual(403, Status),
        ?assertEqual(#{<<"error">> => <<"access denied">>}, Body),
        ?assertEqual(error, maps:find(<<"attached">>, Body)),
        stop(App),
        stop(Api),

        Elsewhere = api(located(<<"AT">>)),
        Passing = app(#{base_url => base_url(Elsewhere), ip_selector => fun(_) -> ?PUBLIC_IP end,
                        block_condition => ?COUNTRIES}),
        {200, Passed} = get(Passing, "/", []),
        ?assertEqual(<<"AT">>, maps:get(<<"country">>, Passed)),
        stop(Passing),
        stop(Elsewhere)
    end}.

%% A condition on `is_bot' reaches the core through the adapter, and the flag is
%% attached under its atom: the corpus's verified crawler, served for its public
%% address, is refused, and an address no bot uses gets through on the basics' answer,
%% which carries no `is_bot', so it reads absent rather than false.
a_condition_on_is_bot_refuses_a_bot_and_lets_anyone_else_through_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Crawler = lookup_body(<<"paid-bot">>),
        Ip = maps:get(<<"ip">>, Crawler),
        Api = api(Crawler, 200),
        App = app(#{base_url => base_url(Api), ip_selector => fun(_) -> Ip end,
                    block_condition => #{is_bot => true}}),

        ?assertMatch({403, #{<<"error">> := <<"access denied">>}}, get(App, "/", [])),
        ?assertEqual([Ip], asked(Api)),
        stop(App),
        stop(Api),

        Elsewhere = api(#{}),
        Passing = app(#{base_url => base_url(Elsewhere), ip_selector => fun(_) -> ?PUBLIC_IP end,
                        block_condition => #{is_bot => true}}),
        {200, Passed} = get(Passing, "/", []),
        ?assertEqual(true, maps:get(<<"attached">>, Passed)),
        ?assertEqual(null, maps:get(<<"is_bot">>, Passed)),
        ?assertEqual([?PUBLIC_IP], asked(Elsewhere)),
        stop(Passing),
        stop(Elsewhere)
    end}.

%% A condition on `is_ispproxy' reaches the core through the adapter: a served true is refused, a served
%% false passes, and the basics' answer, which carries neither member, passes on the plan gap (the default
%% warns once) rather than reading as false.
a_condition_on_is_ispproxy_refuses_an_isp_proxy_and_lets_anyone_else_through_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Options = fun(Api) ->
            #{base_url => base_url(Api), ip_selector => fun(_) -> ?PUBLIC_IP end,
              block_condition => #{is_ispproxy => true}, on_warn => fun(_) -> ok end}
        end,
        Isp = api(#{<<"is_ispproxy">> => true, <<"ispproxy">> => #{<<"confidence">> => <<"medium">>}}),
        Refusing = app(Options(Isp)),
        ?assertMatch({403, #{<<"error">> := <<"access denied">>}}, get(Refusing, "/", [])),
        stop(Refusing),
        stop(Isp),

        No = api(#{<<"is_ispproxy">> => false, <<"ispproxy">> => #{}}),
        Passing = app(Options(No)),
        ?assertMatch({200, #{<<"attached">> := true}}, get(Passing, "/", [])),
        stop(Passing),
        stop(No),

        Free = api(#{}),
        Gapped = app(Options(Free)),
        ?assertMatch({200, #{<<"attached">> := true}}, get(Gapped, "/", [])),
        stop(Gapped),
        stop(Free)
    end}.

%% A condition on `is_place' or on `place''s category reaches the core through the adapter from a public
%% peer: an address in a place is refused whether its answer carries a point or serves the point as null,
%% one in no place passes, and the basics' answer, which carries neither member, passes on the plan gap
%% (reported once), never as a false.
a_condition_on_is_place_or_place_category_refuses_a_place_and_lets_anyone_else_through_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Place = #{<<"category">> => <<"airport">>, <<"name">> => <<"Heathrow Airport">>,
                  <<"iata">> => <<"LHR">>, <<"latitude">> => 51.4775, <<"longitude">> => -0.46139},
        Served = [Place, Place#{<<"latitude">> => null, <<"longitude">> => null}],
        [begin
             Options = fun(Api, Warned) ->
                 #{base_url => base_url(Api), api_key => <<"k">>, ip_selector => fun(_) -> ?PUBLIC_IP end,
                   block_condition => Condition, on_warn => fun(Message) -> Warned ! {warned, Message} end}
             end,
             [begin
                  Api = api(#{<<"is_place">> => true, <<"place">> => Wire}),
                  Refusing = app(Options(Api, self())),
                  ?assertMatch({403, #{<<"error">> := <<"access denied">>}}, get(Refusing, "/", [])),
                  ?assertEqual([?PUBLIC_IP], asked(Api)),
                  stop(Refusing),
                  stop(Api)
              end || Wire <- Served],

             No = api(#{<<"is_place">> => false, <<"place">> => #{}}),
             Passing = app(Options(No, self())),
             ?assertMatch({200, #{<<"attached">> := true}}, get(Passing, "/", [])),
             stop(Passing),
             stop(No),

             Free = api(#{}),
             Gapped = app(Options(Free, self())),
             ?assertMatch({200, #{<<"attached">> := true}}, get(Gapped, "/", [])),
             ?assertMatch({200, #{<<"attached">> := true}}, get(Gapped, "/", [])),
             stop(Gapped),
             stop(Free),
             ?assertMatch([_], warnings())
         end || Condition <- [#{is_place => true}, #{place => #{category => <<"airport">>}}]]
    end}.

on_blocked_replaces_the_refusal_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(located(<<"IR">>)),
        App = app(#{
            base_url => base_url(Api),
            ip_selector => fun(_) -> ?PUBLIC_IP end,
            block_condition => ?COUNTRIES,
            on_blocked => fun(Req, Found) ->
                Country = maps:get(country, maps:get(location, maps:get(result, Found))),
                cowboy_req:reply(451, #{<<"content-type">> => <<"text/plain">>}, Country, Req)
            end
        }),

        ?assertEqual({451, <<"IR">>}, raw(App, "/", [])),
        stop(App),
        stop(Api)
    end}.

skip_leaves_the_request_untouched_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(located(<<"IR">>)),
        App = app(#{
            base_url => base_url(Api),
            ip_selector => fun(_) -> ?PUBLIC_IP end,
            block_condition => ?COUNTRIES,
            skip => fun(Req) -> cowboy_req:path(Req) =:= <<"/healthz">> end
        }),

        {200, Body} = get(App, "/healthz", []),

        ?assertEqual(false, maps:get(<<"attached">>, Body)),
        ?assertEqual([], asked(Api)),
        stop(App),
        stop(Api)
    end}.

a_failing_lookup_lets_the_visitor_through_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{<<"error">> => <<"boom">>}, 500),
        App = app(#{base_url => base_url(Api), retries => 0,
                    ip_selector => fun(_) -> ?PUBLIC_IP end,
                    block_condition => ?COUNTRIES}),

        {200, Body} = get(App, "/", []),

        ?assertEqual(<<"server_error">>, maps:get(<<"error">>, Body)),
        stop(App),
        stop(Api)
    end}.

%% The test that matters. Every other assertion here would pass whether or not
%% the selector is right, because a direct connection has nothing to confuse.
a_forged_x_forwarded_for_is_ignored_by_default_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{<<"is_vpn">> => true}),
        App = app(#{base_url => base_url(Api)}),

        {200, Body} = get(App, "/", [{"X-Forwarded-For", binary_to_list(?PUBLIC_IP)}]),

        ?assertEqual(<<"127.0.0.1">>, maps:get(<<"ip">>, Body)),
        ?assertEqual(true, maps:get(<<"is_bogon">>, Body)),
        ?assertEqual([], asked(Api)),
        stop(App),

        Trusting = app(#{base_url => base_url(Api),
                         ip_selector => internetdata_selectors:xff(0)}),
        {200, Forwarded} = get(Trusting, "/", [{"X-Forwarded-For", binary_to_list(?PUBLIC_IP)}]),
        ?assertEqual(?PUBLIC_IP, maps:get(<<"ip">>, Forwarded)),
        ?assertEqual([?PUBLIC_IP], asked(Api)),
        stop(Trusting),
        stop(Api)
    end}.

a_header_selector_reads_the_edge_that_writes_it_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{<<"is_vpn">> => true}),
        App = app(#{base_url => base_url(Api),
                    ip_selector => internetdata_selectors:header(<<"CF-Connecting-IP">>)}),

        get(App, "/", [{"CF-Connecting-IP", "45.83.91.9"}]),

        ?assertEqual([<<"45.83.91.9">>], asked(Api)),
        stop(App),
        stop(Api)
    end}.

%% Behind a balancer speaking the PROXY protocol, every visitor arrives from the
%% balancer, and the header it writes first on the connection names the visitor.
%% Only a trusted peer's header is read: from anywhere else it is a forgery.
the_proxy_protocol_source_is_read_from_a_trusted_balancer_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{<<"is_vpn">> => true}),
        Options = #{base_url => base_url(Api)},
        Trusting = proxied_app(Options#{ip_selector => internetdata_selectors:proxy_protocol([<<"127.0.0.0/8">>])}),
        [begin
             {200, Body} = proxied_get(Trusting, proxy_header(Version, {45, 83, 91, 1})),
             ?assertEqual({Version, ?PUBLIC_IP}, {Version, maps:get(<<"ip">>, Body)}),
             ?assertEqual(true, maps:get(<<"is_vpn">>, Body))
         end || Version <- [1, 2]],
        ?assertEqual([?PUBLIC_IP], asked(Api)),
        %% A balancer's health check carries no source, so the peer answers.
        {200, Local} = proxied_get(Trusting, ranch_proxy_header:header(#{version => 2, command => local})),
        ?assertEqual(<<"127.0.0.1">>, maps:get(<<"ip">>, Local)),
        stop(Trusting),

        Elsewhere = proxied_app(Options#{ip_selector => internetdata_selectors:proxy_protocol([<<"10.9.9.9">>])}),
        {200, Forged} = proxied_get(Elsewhere, proxy_header(1, {45, 83, 91, 2})),
        ?assertEqual(<<"127.0.0.1">>, maps:get(<<"ip">>, Forged)),
        ?assertEqual(true, maps:get(<<"is_bogon">>, Forged)),
        ?assertEqual([?PUBLIC_IP], asked(Api)),
        stop(Elsewhere),

        %% Without the selector the header changes nothing: the default is the peer.
        Default = proxied_app(Options),
        {200, Peer} = proxied_get(Default, proxy_header(2, {45, 83, 91, 3})),
        ?assertEqual(<<"127.0.0.1">>, maps:get(<<"ip">>, Peer)),
        ?assertEqual([?PUBLIC_IP], asked(Api)),
        stop(Default),
        stop(Api)
    end}.

depth_counts_trusted_hops_from_the_right_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{<<"is_vpn">> => true}),
        App = app(#{base_url => base_url(Api), ip_selector => internetdata_selectors:xff(1)}),

        get(App, "/", [{"X-Forwarded-For", "45.83.91.1, 70.41.3.18, 150.172.238.178"}]),

        ?assertEqual([<<"150.172.238.178">>], asked(Api)),
        stop(App),
        stop(Api)
    end}.

%% Some proxies write the visitor's address with its port, which is no address: its lookup failed
%% and the request got past the condition.
an_address_forwarded_with_its_port_is_looked_up_without_it_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{<<"is_vpn">> => true}),
        App = app(#{base_url => base_url(Api), ip_selector => internetdata_selectors:xff(0),
                    block_condition => #{is_vpn => true}}),

        {Status, _} = get(App, "/", [{"X-Forwarded-For", "45.83.91.1:51234, 70.41.3.18:443"}]),
        {Six, _} = get(App, "/", [{"X-Forwarded-For", "[2001:4860:4860::8888]:443"}]),

        ?assertEqual({403, 403}, {Status, Six}),
        ?assertEqual([?PUBLIC_IP, <<"2001:4860:4860::8888">>], asked(Api)),
        stop(App),
        stop(Api)
    end}.

%% A repeated header is one list (RFC 9110 section 5.3): a visitor's own `X-Forwarded-For' line stands in
%% front of the proxy's, and the depth-1 selector must count the proxy's hop, never the visitor's.
%% Cowboy joins a repeated header with `, ' (measured on 2.21.0), which `cowboy_req:header/3' hands the
%% view, so the rightmost hop is the second line's address, a public one: a loopback or documentation
%% address would be answered locally and the test would pass without asking.
a_repeated_x_forwarded_for_is_one_list_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{<<"is_vpn">> => true}),
        App = app(#{base_url => base_url(Api), ip_selector => internetdata_selectors:xff(1)}),

        {200, _} = lines_get(App, [<<"X-Forwarded-For: 6.6.6.6\r\n">>, <<"X-Forwarded-For: 8.8.4.4\r\n">>]),
        ?assertEqual([<<"8.8.4.4">>], asked(Api)),

        %% A comma list on the first line and a differently cased name on the second: still one list.
        {200, _} = lines_get(App, [<<"X-Forwarded-For: 6.6.6.6, 7.7.7.7\r\n">>,
                                   <<"x-forwarded-for: 45.83.91.1\r\n">>]),
        ?assertEqual([<<"8.8.4.4">>, <<"45.83.91.1">>], asked(Api)),
        stop(App),
        stop(Api)
    end}.

%% Cowboy's peer is the socket peer with no trusted-proxy setting at all, so on
%% loopback the answer is computed locally and can never block. Local
%% development must not lock you out of your own app.
a_private_client_address_is_answered_locally_and_never_blocks_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(located(<<"IR">>)),
        App = app(#{base_url => base_url(Api), block_condition => ?COUNTRIES}),

        {Status, Body} = get(App, "/", []),

        ?assertEqual(200, Status),
        ?assertEqual(true, maps:get(<<"is_bogon">>, Body)),
        ?assertEqual([], asked(Api)),
        stop(App),
        stop(Api)
    end}.

%% A header the visitor writes can name a new private address on every request, so the
%% warning that the address is not public comes out once, whatever the address, and with
%% no part of a zone, which is any text. A warning of another kind still comes out after it.
corpus_private_client_addresses_warn_once_however_many_there_are_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        #{<<"ips">> := Ips, <<"warnings">> := Want,
          <<"zoned">> := #{<<"ip">> := Zoned, <<"names">> := Named}} = corpus(<<"bogonWarning">>),
        Api = api(#{}),
        Warnings = collector(),
        Options = #{base_url => base_url(Api), api_key => <<"k">>,
                    ip_selector => internetdata_selectors:header(<<"x-real-ip">>),
                    block_condition => #{is_hosting => true}, on_warn => sink(Warnings)},
        App = app(Options),
        Ask = fun(Server, Ip) -> lines_get(Server, [<<"x-real-ip: ">>, Ip, <<"\r\n">>]) end,

        [?assertMatch({200, #{<<"ip">> := Ip, <<"is_bogon">> := true}}, Ask(App, Ip)) || Ip <- Ips],
        ?assertEqual(Want, length(seen(Warnings))),
        ?assertEqual([], asked(Api)),

        {200, _} = Ask(App, ?PUBLIC_IP),
        {200, _} = Ask(App, ?PUBLIC_IP),
        ?assertEqual(Want + 1, length(seen(Warnings))),
        ?assertNotEqual(nomatch, binary:match(lists:last(seen(Warnings)), <<"is_hosting">>)),
        stop(App),

        %% A middleware of its own, for the zoned address.
        ZonedWarnings = collector(),
        Other = app(Options#{on_warn => sink(ZonedWarnings)}),
        ?assertMatch({200, #{<<"ip">> := Zoned, <<"is_bogon">> := true}}, Ask(Other, Zoned)),
        [Warning] = seen(ZonedWarnings),
        ?assertNotEqual(nomatch, binary:match(Warning, <<"as ", Named/binary, ", which is not a public address">>)),
        ?assertEqual(nomatch, binary:match(Warning, <<"forged">>)),
        ?assertEqual(nomatch, binary:match(Warning, <<27>>)),
        stop(Other),
        stop(Api)
    end}.

%% A condition a config file left `null', or none at all, refuses nobody; an empty list is refused.
an_unset_block_condition_lets_a_vpn_through_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{<<"is_vpn">> => true}),
        Options = #{base_url => base_url(Api), ip_selector => fun(_) -> ?PUBLIC_IP end},
        [begin
             App = app(Given),
             {Status, Body} = get(App, "/", []),
             ?assertEqual({200, true}, {Status, maps:get(<<"is_vpn">>, Body)}),
             stop(App)
         end || Given <- [Options, Options#{block_condition => null},
                          Options#{block_condition => undefined}]],
        stop(Api)
    end}.

an_empty_list_of_conditions_is_refused_when_the_core_is_built_test() ->
    ?assertMatch({error, {constrains_nothing, [], _}},
                 internetdata_cowboy:core(#{block_condition => []})).

%% The core builds its own client, and still warns once, through `on_warn'.
a_key_given_empty_warns_once_and_is_not_sent_test_() ->
    [{lists:flatten(io_lib:format("~0p", [Key])), fun() ->
        Warnings = collector(),
        {ok, #{core := Core}} = internetdata_cowboy:core(#{api_key => Key, on_warn => sink(Warnings)}),
        ?assertEqual(undefined, maps:get(api_key, maps:get(client, Core))),
        ?assertMatch([_], seen(Warnings)),
        internetdata_middleware:close(Core)
     end} || Key <- [undefined, false, nil, <<>>, "  "]].

a_condition_that_constrains_nothing_is_refused_when_the_core_is_built_test() ->
    ?assertMatch({error, {constrains_nothing, _, _}},
                 internetdata_cowboy:core(#{block_condition => #{is_vpn => false}})).

%% `os:getenv/1' answers `false' for an unset variable, which the core runs with
%% no key, saying so once.
the_readme_setup_builds_with_the_variable_set_or_unset_test() ->
    Previous = os:getenv("INTERNETDATA_API_KEY"),
    try
        os:putenv("INTERNETDATA_API_KEY", "sekrit"),
        {ok, #{core := Keyed}} = internetdata_cowboy:core(#{api_key => os:getenv("INTERNETDATA_API_KEY")}),
        ?assertEqual(<<"sekrit">>, (maps:get(api_key, maps:get(client, Keyed)))()),
        internetdata_middleware:close(Keyed),

        os:unsetenv("INTERNETDATA_API_KEY"),
        Self = self(),
        {ok, #{core := Keyless}} = internetdata_cowboy:core(#{api_key => os:getenv("INTERNETDATA_API_KEY"),
                                                              on_warn => fun(M) -> Self ! {warned, M} end}),
        ?assertEqual(undefined, maps:get(api_key, maps:get(client, Keyless))),
        ?assertMatch([_], warnings()),
        internetdata_middleware:close(Keyless)
    after
        case Previous of
            false -> os:unsetenv("INTERNETDATA_API_KEY");
            Value -> os:putenv("INTERNETDATA_API_KEY", Value)
        end
    end.

warnings() ->
    receive {warned, Message} -> [Message | warnings()] after 0 -> [] end.

%% The README's setup again, from a PUBLIC peer with a forged X-Forwarded-For, the
%% lookup answered by the stub: a core that dropped the key, or read the header by
%% default, would pass the test above. Cowboy's peer is the socket's, which a
%% client on this machine cannot make public, so the request goes to the
%% middleware callback with the peer set where Cowboy sets it.
the_readme_key_reaches_the_api_for_a_public_peer_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Previous = os:getenv("INTERNETDATA_API_KEY"),
        try
            [begin
                 Api = api(#{}),
                 case Key of
                     false -> os:unsetenv("INTERNETDATA_API_KEY");
                     _ -> os:putenv("INTERNETDATA_API_KEY", Key)
                 end,
                 {ok, Configured} = internetdata_cowboy:core(#{
                     api_key => os:getenv("INTERNETDATA_API_KEY"),
                     base_url => base_url(Api),
                     on_warn => fun(_) -> ok end
                 }),
                 Req = #{peer => {{45, 83, 91, 1}, 40000},
                         headers => #{<<"x-forwarded-for">> => <<"1.1.1.1">>}},
                 {ok, Enriched, _Env} =
                     internetdata_cowboy:execute(Req, #{internetdata => Configured}),
                 Found = internetdata_cowboy:lookup(Enriched),
                 ?assertEqual(?PUBLIC_IP, maps:get(ip, Found)),
                 ?assertEqual(<<"AT">>, maps:get(country, maps:get(location, maps:get(result, Found)))),
                 ?assertEqual([?PUBLIC_IP], asked(Api)),
                 ?assertEqual({Key, [Sent]}, {Key, authorizations(Api)}),
                 internetdata_middleware:close(maps:get(core, Configured)),
                 stop(Api)
             end || {Key, Sent} <- [{"sekrit", <<"Bearer sekrit">>}, {false, undefined}]]
        after
            case Previous of
                false -> os:unsetenv("INTERNETDATA_API_KEY");
                Value -> os:putenv("INTERNETDATA_API_KEY", Value)
            end
        end
    end}.

%% `allow_bots' as the README sets it up, from a PUBLIC peer: the request's own
%% User-Agent reaches the API, a crawler its operator vouches for passes the
%% condition it otherwise meets with its answer attached, a spoofed one and a
%% request with no User-Agent are refused, and off sends no agent. The request
%% is built here, so it carries no User-Agent a test client would add.
allow_bots_lets_a_verified_crawler_through_for_a_public_peer_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = verdict_api(),
        Run = fun(Options, Headers) ->
            {ok, Configured} = internetdata_cowboy:core(Options#{
                api_key => <<"k">>,
                base_url => base_url(Api),
                block_condition => #{is_vpn => true},
                on_blocked => fun(Req, _Found) -> Req#{refused => true} end,
                on_warn => fun(_) -> ok end
            }),
            Req = #{peer => {{66, 249, 66, 1}, 40000}, headers => Headers},
            Outcome = internetdata_cowboy:execute(Req, #{internetdata => Configured}),
            internetdata_middleware:close(maps:get(core, Configured)),
            Outcome
        end,

        {ok, Passed, _Env} = Run(#{allow_bots => true}, #{<<"user-agent">> => ?GOOGLEBOT}),
        ?assertMatch(#{blocked := false, ip := <<"66.249.66.1">>,
                       result := #{is_vpn := true, user_agent := #{verdict := <<"verified">>}}},
                     internetdata_cowboy:lookup(Passed)),
        {stop, Spoofed} = Run(#{allow_bots => true}, #{<<"user-agent">> => ?SPOOFED}),
        ?assertMatch(#{refused := true}, Spoofed),
        {stop, Absent} = Run(#{allow_bots => true}, #{}),
        ?assertMatch(#{refused := true}, Absent),
        {stop, Off} = Run(#{}, #{<<"user-agent">> => ?GOOGLEBOT}),
        ?assertMatch(#{refused := true}, Off),
        ?assertEqual([?GOOGLEBOT, ?SPOOFED, none, none], [A || {agent, A} <- seen(asked_by(Api))]),
        stop(Api)
    end}.

%% The basics' answer carries no `company' and no `abuse': through the adapter the request still
%% carries it, each a missing key, and `raw' shows the API sent neither. A condition on a member of
%% `company' is a plan gap reported by the object's name,
%% which refuses nobody under the default and answers a 500 under `on_missing_field => error'.
an_answer_without_company_and_abuse_reaches_the_request_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{}),
        Warnings = collector(),
        App = app(#{base_url => base_url(Api), retries => 0, ip_selector => fun(_) -> ?PUBLIC_IP end,
                    block_condition => #{company => #{type => <<"hosting">>}}, on_warn => sink(Warnings)}),
        {200, Body} = get(App, "/", []),
        ?assertEqual(true, maps:get(<<"attached">>, Body)),
        ?assertEqual(null, maps:get(<<"error">>, Body)),
        [Reported] = [W || W <- seen(Warnings), binary:match(W, <<"does not include">>) =/= nomatch],
        ?assertNotEqual(nomatch, binary:match(Reported, <<"company">>)),
        ?assertEqual(nomatch, binary:match(Reported, <<"company.type">>)),
        stop(App),

        {ok, Configured} = internetdata_cowboy:core(#{
            base_url => base_url(Api), retries => 0, ip_selector => fun(_) -> ?PUBLIC_IP end,
            block_condition => #{abuse => #{phone => <<"+1">>}}, on_warn => fun(_) -> ok end
        }),
        Req = #{peer => {{45, 83, 91, 1}, 40000}, headers => #{}},
        {ok, Enriched, _Env} = internetdata_cowboy:execute(Req, #{internetdata => Configured}),
        #{blocked := false, result := Result} = internetdata_cowboy:lookup(Enriched),
        ?assertEqual([error, error], [maps:find(Member, Result) || Member <- [company, abuse]]),
        Raw = maps:get(raw, Result),
        ?assertEqual([], [K || K <- [<<"company">>, <<"abuse">>], maps:is_key(K, Raw)]),
        internetdata_middleware:close(maps:get(core, Configured)),

        Strict = app(#{base_url => base_url(Api), retries => 0, ip_selector => fun(_) -> ?PUBLIC_IP end,
                       block_condition => #{company => #{type => <<"hosting">>}},
                       on_missing_field => error, on_warn => fun(_) -> ok end}),
        ?assertMatch({500, _}, raw(Strict, "/", [])),
        stop(Strict),
        stop(Api)
    end}.

%% A capped answer is a failed lookup, through the adapter: the request is let through with the lookup's
%% `quota_exceeded' error and no result, or refused under `fail_closed', and the failure is logged at
%% error level, naming it, once however many requests fail open.
a_capped_lookup_fails_open_with_nothing_attached_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        #{<<"body">> := Body, <<"expect">> := Expect} = corpus(<<"capped">>),
        ?assertEqual(false, maps:get(<<"attached">>, Expect)),
        Api = api(Body, 200),
        Errors = collector(),
        App = app(#{base_url => base_url(Api), retries => 0, ip_selector => fun(_) -> ?PUBLIC_IP end,
                    block_condition => #{is_vpn => true}, on_error => sink(Errors)}),

        Passed = [get(App, "/", []) || _ <- lists:seq(1, 5)],

        [begin
             ?assertEqual(200, Status),
             ?assertEqual(true, maps:get(<<"attached">>, Seen)),
             ?assertEqual(<<"quota_exceeded">>, maps:get(<<"error">>, Seen)),
             ?assertEqual(null, maps:get(<<"is_vpn">>, Seen)),
             ?assertEqual(null, maps:get(<<"country">>, Seen))
         end || {Status, Seen} <- Passed],
        ?assertMatch([_], seen(Errors)),
        ?assertNotEqual(nomatch, binary:match(hd(seen(Errors)), <<"quota_exceeded">>)),
        stop(App),

        Closed = app(#{base_url => base_url(Api), retries => 0, ip_selector => fun(_) -> ?PUBLIC_IP end,
                       block_condition => #{is_vpn => true}, fail_closed => true,
                       on_error => fun(_) -> ok end}),
        ?assertMatch({403, _}, raw(Closed, "/", [])),
        stop(Closed),
        stop(Api)
    end}.

%% A spent quota's 429 is a failed lookup the same way, through the adapter, and is logged too: the
%% request is let through with the `quota_exceeded' error, or refused under `fail_closed', and the
%% failure is logged once at the level the corpus names however many requests fail open.
a_spent_quota_fails_open_with_nothing_attached_and_is_logged_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        #{<<"status">> := Status, <<"body">> := Body, <<"condition">> := Condition,
          <<"expect">> := #{<<"log">> := Log}} = corpus(<<"quotaSpent">>),
        Api = api(Body, Status),
        Errors = collector(),
        App = app(#{base_url => base_url(Api), retries => 0, ip_selector => fun(_) -> ?PUBLIC_IP end,
                    block_condition => Condition, on_error => sink(Errors)}),

        Passed = [get(App, "/", []) || _ <- lists:seq(1, 5)],

        [begin
             ?assertEqual(200, Code),
             ?assertEqual(true, maps:get(<<"attached">>, Seen)),
             ?assertEqual(<<"quota_exceeded">>, maps:get(<<"error">>, Seen)),
             ?assertEqual(null, maps:get(<<"is_vpn">>, Seen))
         end || {Code, Seen} <- Passed],
        ?assertMatch([_], seen(Errors)),
        ?assertNotEqual(nomatch, binary:match(hd(seen(Errors)), maps:get(<<"names">>, Log))),
        stop(App),

        Closed = app(#{base_url => base_url(Api), retries => 0, ip_selector => fun(_) -> ?PUBLIC_IP end,
                       block_condition => Condition, fail_closed => true, on_error => fun(_) -> ok end}),
        ?assertMatch({403, _}, raw(Closed, "/", [])),
        stop(Closed),
        stop(Api)
    end}.

%% A visitor inventing an agent a request spends at most four lookups, through the
%% adapter: from a PUBLIC peer with five crawler agents and a stub answering
%% `verified' to any agent, four reach the API, the fifth arrives bare, is
%% refused and says its agent was withheld, a known one is sent again, and another
%% address has its own four. The client is built without a cache, or a known agent
%% would never reach the stub.
allow_bots_sends_at_most_four_crawler_agents_an_address_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = verdict_api(verified_any),
        {ok, Configured} = internetdata_cowboy:core(#{
            client => internetdata:new(#{api_key => <<"k">>, base_url => base_url(Api), cache => false,
                                         retries => 0}),
            allow_bots => true,
            block_condition => #{is_vpn => true},
            on_blocked => fun(Req, Found) -> Req#{refused => true, found => Found} end,
            on_warn => fun(_) -> ok end
        }),
        Agent = fun(N) ->
            iolist_to_binary(io_lib:format("Mozilla/5.0 (compatible; Examplebot/~b.0)", [N]))
        end,
        Run = fun(Peer, N) ->
            Req = #{peer => {Peer, 40000}, headers => #{<<"user-agent">> => Agent(N)}},
            internetdata_cowboy:execute(Req, #{internetdata => Configured})
        end,
        First = {66, 249, 66, 1},
        Second = {66, 249, 66, 2},

        [?assertMatch({ok, _, _}, Run(First, N)) || N <- [1, 2, 3, 4]],
        ?assertMatch({stop, #{refused := true, found := #{agent_withheld := true}}}, Run(First, 5)),
        ?assertMatch({ok, _, _}, Run(First, 1)),
        ?assertMatch({ok, _, _}, Run(Second, 5)),
        ?assertEqual([Agent(1), Agent(2), Agent(3), Agent(4), none, Agent(1), Agent(5)],
                     [A || {agent, A} <- seen(asked_by(Api))]),
        internetdata_middleware:close(maps:get(core, Configured)),
        stop(Api)
    end}.

%% Named in the chain but never configured: every request would otherwise crash
%% on a missing env key, which is the opposite of the fail-open this middleware
%% promises everywhere else.
an_unconfigured_middleware_lets_the_request_through_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        App = listen(#{dispatch => dispatch()}),
        {200, Body} = get(App, "/", []),
        ?assertEqual(false, maps:get(<<"attached">>, Body)),
        stop(App)
    end}.

%%% ------------------------------------------------- a field the plan does not serve

%% The message names what the site blocks on, which is the developer's to read and
%% not the visitor's, and comes with every request, so it is logged once a minute.
a_condition_the_plan_cannot_answer_is_a_500_that_names_nothing_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{}),
        Errors = collector(),
        App = app(#{base_url => base_url(Api), api_key => <<"k">>,
                    ip_selector => fun(_) -> ?PUBLIC_IP end, block_condition => #{is_hosting => true},
                    on_missing_field => error, on_error => sink(Errors)}),

        [?assertEqual({500, <<"{\"error\":\"internal error\"}">>}, raw(App, "/", [])) || _ <- [1, 2, 3]],

        ?assertMatch([_], seen(Errors)),
        ?assertNotEqual(nomatch, binary:match(hd(seen(Errors)), <<"is_hosting">>)),
        stop(App),
        stop(Api)
    end}.

%% A core built by 2.0.10 and kept across a release upgrade has no log of its own.
a_core_built_before_the_500_was_logged_still_answers_it_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{}),
        {ok, Core} = internetdata_cowboy:core(#{base_url => base_url(Api), api_key => <<"k">>,
                                                ip_selector => fun(_) -> ?PUBLIC_IP end,
                                                block_condition => #{is_hosting => true},
                                                on_missing_field => error}),
        Older = maps:without([on_error, missing_log], Core),
        App = listen(#{dispatch => dispatch(), internetdata => Older}),
        ?assertEqual({500, <<"{\"error\":\"internal error\"}">>}, raw(App, "/", [])),
        stop(App),
        stop(Api)
    end}.

that_500_is_logged_to_the_logger_when_no_on_error_is_given_test_() ->
    {setup, fun start_apps/0, fun stop_apps/1, fun() ->
        Api = api(#{}),
        App = app(#{base_url => base_url(Api), api_key => <<"k">>,
                    ip_selector => fun(_) -> ?PUBLIC_IP end, block_condition => #{is_hosting => true},
                    on_missing_field => error}),
        Handler = internetdata_cowboy_missing_log,
        ok = logger:add_handler(Handler, ?MODULE, #{level => error, config => #{to => self()}}),
        try
            ?assertMatch({500, _}, raw(App, "/", [])),
            receive
                {logged, Line} -> ?assertNotEqual(nomatch, binary:match(Line, <<"is_hosting">>))
            after 2000 ->
                ?assert(false)
            end
        after
            logger:remove_handler(Handler)
        end,
        stop(App),
        stop(Api)
    end}.

log(#{msg := {string, Text}}, #{config := #{to := Pid}}) ->
    Pid ! {logged, iolist_to_binary(Text)};
log(_Event, _Config) ->
    ok.

%%% ------------------------------------------------- a failed lookup and a missing key

corpus_a_failed_lookup_is_told_by_its_kind_test_() ->
    #{<<"cases">> := Cases, <<"condition">> := Condition, <<"expect">> := Expect} = corpus(<<"failedLookups">>),
    {setup, fun start_apps/0, fun stop_apps/1,
     [{lists:flatten(io_lib:format("~s, ~s", [Name, Side])),
       fun() -> assert_failed(Case, Condition, Side, maps:get(Side, Expect)) end}
      || #{<<"name">> := Name} = Case <- Cases, Side <- [<<"failOpen">>, <<"failClosed">>]]}.

assert_failed(#{<<"status">> := Status, <<"headers">> := Headers, <<"body">> := Body, <<"log">> := Log},
              Condition, Side, #{<<"passes">> := Passes}) ->
    Api = refusing_api(Status, Headers, Body),
    Errors = collector(),
    Warnings = collector(),
    App = app(#{base_url => base_url(Api), api_key => <<"k">>, retries => 0,
                ip_selector => fun(_) -> ?PUBLIC_IP end, block_condition => Condition,
                fail_closed => Side =:= <<"failClosed">>, on_error => sink(Errors),
                on_warn => sink(Warnings)}),

    [begin
         {Got, Seen} = get(App, "/", []),
         case Passes of
             true -> ?assertMatch({200, #{<<"country">> := null}}, {Got, Seen});
             false -> ?assertEqual(403, Got)
         end
     end || _ <- [1, 2, 3, 4, 5]],

    case Log of
        null ->
            ?assertEqual({[], []}, {seen(Errors), seen(Warnings)});
        #{<<"level">> := Level, <<"names">> := Kind} ->
            {Told, Silent} = case Level of
                <<"error">> -> {Errors, Warnings};
                <<"warn">> -> {Warnings, Errors}
            end,
            ?assertMatch([_], seen(Told)),
            ?assertEqual([], seen(Silent)),
            ?assertNotEqual(nomatch, binary:match(hd(seen(Told)), Kind))
    end,
    stop(App),
    stop(Api).

corpus_a_core_built_with_no_key_warns_once_test_() ->
    #{<<"keys">> := Keys, <<"warnings">> := Want, <<"names">> := Names} = corpus(<<"noKey">>),
    [{lists:flatten(io_lib:format("~0p", [Options])), fun() ->
        Warnings = collector(),
        {ok, #{core := Core}} = internetdata_cowboy:core(Options#{on_warn => sink(Warnings)}),
        ?assertEqual(Want, length(seen(Warnings))),
        ?assertNotEqual(nomatch, binary:match(hd(seen(Warnings)), Names)),
        internetdata_middleware:close(Core)
     end} || Options <- [#{} | [#{api_key => Key} || Key <- Keys]]].

%%% ------------------------------------------------- an agent longer than the API reads

%% The agent travels in the lookup's URL, which the stub API, like a real server,
%% refuses past a length.
corpus_a_long_agent_is_cut_and_still_refused_test_() ->
    #{<<"ip">> := Ip, <<"condition">> := Condition, <<"agents">> := Agents,
      <<"expect">> := #{<<"requests">> := Requests}} = corpus(<<"longAgent">>),
    {setup, fun start_apps/0, fun stop_apps/1,
     [{lists:flatten(io_lib:format("~b bytes", [SentBytes])), fun() ->
        Agent = iolist_to_binary([Prefix, lists:duplicate(Times, Repeat)]),
        Api = verdict_api(),
        App = app(#{base_url => base_url(Api), api_key => <<"k">>, retries => 0, allow_bots => true,
                    ip_selector => fun(_) -> Ip end, block_condition => Condition},
                  #{max_header_value_length => 16384}),

        ?assertEqual(403, raw_get(App, Agent)),
        Sent = [A || {agent, A} <- seen(asked_by(Api))],
        ?assertEqual(Requests, length(Sent)),
        ?assertEqual([binary:part(Agent, 0, SentBytes)], Sent),
        stop(App),
        stop(Api)
      end} || #{<<"prefix">> := Prefix, <<"repeat">> := Repeat, <<"times">> := Times,
                <<"sentBytes">> := SentBytes} <- Agents]}.

%% A header of UTF-8 bytes goes out as they are, which `httpc' does not do for a
%% binary.
raw_get({_Name, Port}, Agent) ->
    {ok, Socket} = gen_tcp:connect("127.0.0.1", Port, [binary, {active, false}]),
    ok = gen_tcp:send(Socket, [<<"GET / HTTP/1.1\r\nhost: localhost\r\nconnection: close\r\nuser-agent: ">>,
                               Agent, <<"\r\n\r\n">>]),
    <<"HTTP/1.1 ", Code:3/binary, _/binary>> = read_all(Socket, <<>>),
    binary_to_integer(Code).

%%% ------------------------------------------------------------------- the app

%% A handler that reports back what the middleware attached.
init(Req, {refusing, Status, Headers, Body} = State) ->
    All = Headers#{<<"content-type">> => <<"application/json">>},
    {ok, cowboy_req:reply(Status, All, json:encode(Body), Req), State};
init(Req, {Kind, Asked} = State) when Kind =:= verdicts; Kind =:= verified_any ->
    Address = iolist_to_binary(lists:join($/, cowboy_req:path_info(Req))),
    Agent = proplists:get_value(<<"user_agent">>, cowboy_req:parse_qs(Req), none),
    Asked ! {agent, Agent},
    Verdict = case {Kind, Agent} of
        {_, none} -> #{};
        {verified_any, _} -> #{<<"user_agent">> => #{<<"agent">> => <<"Examplebot">>, <<"kind">> => <<"bot">>,
                                                     <<"verdict">> => <<"verified">>}};
        {_, ?GOOGLEBOT} -> #{<<"user_agent">> => #{<<"agent">> => <<"Googlebot">>, <<"kind">> => <<"bot">>,
                                                   <<"verdict">> => <<"verified">>}};
        _ -> #{<<"user_agent">> => #{<<"agent">> => <<"Bingbot">>, <<"kind">> => <<"bot">>,
                                     <<"verdict">> => <<"spoofed">>}}
    end,
    Answer = json:encode(maps:merge(basics(), Verdict#{<<"ip">> => Address, <<"is_vpn">> => true})),
    {ok, cowboy_req:reply(200, #{<<"content-type">> => <<"application/json">>}, Answer, Req), State};
init(Req, {api, Body, Status, Asked} = State) ->
    Address = iolist_to_binary(lists:join($/, cowboy_req:path_info(Req))),
    Asked ! {asked, Address},
    Asked ! {authorization, cowboy_req:header(<<"authorization">>, Req, undefined)},
    Answer = json:encode(Body#{<<"ip">> => Address}),
    {ok,
        cowboy_req:reply(Status, #{<<"content-type">> => <<"application/json">>}, Answer, Req),
        State};
init(Req, State) ->
    Found = internetdata_cowboy:lookup(Req),
    Body = json:encode(#{
        <<"attached">> => Found =/= undefined,
        <<"ip">> => at(Found, ip),
        <<"country">> => country(Found),
        <<"is_vpn">> => flag(Found, is_vpn),
        <<"is_bot">> => flag(Found, is_bot),
        <<"is_bogon">> => flag(Found, is_bogon),
        <<"error">> => error_kind(Found)
    }),
    {ok, cowboy_req:reply(200, #{<<"content-type">> => <<"application/json">>}, Body, Req), State}.

at(undefined, _Key) -> null;
at(Found, Key) -> null_for_undefined(maps:get(Key, Found, undefined)).

flag(undefined, _Key) -> null;
flag(#{result := undefined}, _Key) -> null;
flag(#{result := Result}, Key) -> null_for_undefined(maps:get(Key, Result, undefined)).

country(undefined) -> null;
country(#{result := undefined}) -> null;
country(#{result := #{location := #{country := Country}}}) -> Country.

error_kind(undefined) -> null;
error_kind(#{error := undefined}) -> null;
error_kind(#{error := Error}) -> atom_to_binary(maps:get(kind, Error), utf8).

null_for_undefined(undefined) -> null;
null_for_undefined(Value) -> Value.

app(Options) ->
    app(Options, #{}).

app(Options, Protocol) ->
    {ok, Core} = internetdata_cowboy:core(Options),
    listen(#{dispatch => dispatch(), internetdata => Core}, Protocol).

dispatch() ->
    cowboy_router:compile([{'_', [{"/[...]", ?MODULE, []}]}]).

listen(Env) ->
    listen(Env, #{}).

listen(Env, Protocol) ->
    Name = {app, make_ref()},
    {ok, _} = cowboy:start_clear(Name, [{port, 0}], Protocol#{
        env => Env,
        middlewares => [cowboy_router, internetdata_cowboy, cowboy_handler]
    }),
    {Name, ranch:get_port(Name)}.

proxied_app(Options) ->
    {ok, Core} = internetdata_cowboy:core(Options),
    Name = {app, make_ref()},
    {ok, _} = cowboy:start_clear(Name, [{port, 0}], #{
        proxy_header => true,
        env => #{dispatch => dispatch(), internetdata => Core},
        middlewares => [cowboy_router, internetdata_cowboy, cowboy_handler]
    }),
    {Name, ranch:get_port(Name)}.

proxy_header(Version, Source) ->
    ranch_proxy_header:header(#{
        version => Version, command => proxy,
        transport_family => ipv4, transport_protocol => stream,
        src_address => Source, src_port => 40000,
        dest_address => {127, 0, 0, 1}, dest_port => 80
    }).

%% httpc cannot write a PROXY header, so the request goes out by hand.
proxied_get({_Name, Port}, Header) ->
    {ok, Socket} = gen_tcp:connect("127.0.0.1", Port, [binary, {active, false}]),
    ok = gen_tcp:send(Socket, [Header, <<"GET / HTTP/1.1\r\nhost: localhost\r\nconnection: close\r\n\r\n">>]),
    Reply = read_all(Socket, <<>>),
    [<<"HTTP/1.1 ", Code:3/binary, _/binary>> = _Head, Body] = binary:split(Reply, <<"\r\n\r\n">>),
    {binary_to_integer(Code), json:decode(Body)}.

%% httpc may fold a repeated header before it writes it, so the request goes out by hand.
lines_get({_Name, Port}, Lines) ->
    {ok, Socket} = gen_tcp:connect("127.0.0.1", Port, [binary, {active, false}]),
    ok = gen_tcp:send(Socket, [<<"GET / HTTP/1.1\r\nhost: localhost\r\nconnection: close\r\n">>, Lines,
                               <<"\r\n">>]),
    Reply = read_all(Socket, <<>>),
    [<<"HTTP/1.1 ", Code:3/binary, _/binary>> = _Head, Body] = binary:split(Reply, <<"\r\n\r\n">>),
    {binary_to_integer(Code), json:decode(Body)}.

read_all(Socket, Acc) ->
    case gen_tcp:recv(Socket, 0, 5000) of
        {ok, Data} -> read_all(Socket, <<Acc/binary, Data/binary>>);
        {error, closed} -> Acc
    end.

%%% ------------------------------------------------------------- the stub API

%% A stand-in API, served by Cowboy on a random port, that answers every lookup
%% from one body and records what it was asked about - so "never touched the
%% network" is asserted rather than assumed. A served answer carries every member
%% the spec requires, so a test's own members go over the basics' answer.
api(Members) ->
    api(maps:merge(basics(), Members), 200).

api(Body, Status) ->
    Asked = collector(),
    Name = {api, make_ref()},
    Dispatch = cowboy_router:compile([
        {'_', [{"/[...]", ?MODULE, {api, maps:without([<<"ip">>], Body), Status, Asked}}]}
    ]),
    {ok, _} = cowboy:start_clear(Name, [{port, 0}], #{env => #{dispatch => Dispatch}}),
    {Name, ranch:get_port(Name), Asked}.

%% Answers every address as a VPN, with the verdict for the agent it was sent:
%% `verified' for Googlebot's, `spoofed' for any other, none when none came.
verdict_api() ->
    verdict_api(verdicts).

verdict_api(Kind) ->
    Asked = collector(),
    Name = {api, make_ref()},
    Dispatch = cowboy_router:compile([{'_', [{"/[...]", ?MODULE, {Kind, Asked}}]}]),
    {ok, _} = cowboy:start_clear(Name, [{port, 0}], #{env => #{dispatch => Dispatch}}),
    {Name, ranch:get_port(Name), Asked}.

%% A stand-in API that answers every lookup with one refusal.
refusing_api(Status, Headers, Body) ->
    Name = {api, make_ref()},
    Dispatch = cowboy_router:compile([{'_', [{"/[...]", ?MODULE, {refusing, Status, Headers, Body}}]}]),
    {ok, _} = cowboy:start_clear(Name, [{port, 0}], #{env => #{dispatch => Dispatch}}),
    {Name, ranch:get_port(Name), collector()}.

asked_by({_Name, _Port, Collector}) ->
    Collector.

base_url({_Name, Port, _Asked}) ->
    iolist_to_binary(["http://127.0.0.1:", integer_to_list(Port)]).

asked({_Name, _Port, Collector}) ->
    [A || {asked, A} <- seen(Collector)].

authorizations({_Name, _Port, Collector}) ->
    [A || {authorization, A} <- seen(Collector)].

%% The corpus's free answer, with no key: the basics with nothing flagged, and neither
%% `company' nor `abuse'.
basics() ->
    lookup_body(<<"free-answer">>).

%% The body of the corpus's lookup case of that name.
lookup_body(Name) ->
    {ok, Raw} = file:read_file(testdata_path()),
    [Body] = [B || #{<<"name">> := N, <<"body">> := B} <- maps:get(<<"lookup">>, json:decode(Raw)), N =:= Name],
    Body.

located(Country) ->
    #{<<"location">> := Location} = basics(),
    #{<<"location">> => Location#{<<"country">> => Country}}.

stop({Name, _Port}) -> ok = cowboy:stop_listener(Name);
stop({Name, _Port, _Asked}) -> ok = cowboy:stop_listener(Name).

%%% ------------------------------------------------------------------ helpers

start_apps() ->
    {ok, Started} = application:ensure_all_started([cowboy, inets, ssl]),
    Started.

stop_apps(_Started) ->
    ok.

get(App, Path, Headers) ->
    {Status, Body} = raw(App, Path, Headers),
    {Status, json:decode(Body)}.

raw({_Name, Port}, Path, Headers) ->
    Url = "http://127.0.0.1:" ++ integer_to_list(Port) ++ Path,
    {ok, {{_, Status, _}, _, Body}} =
        httpc:request(get, {Url, Headers}, [], [{body_format, binary}]),
    {Status, Body}.

%% eunit runs each test in its own process, so a plain collector process is
%% enough and needs no cleanup beyond the test's own lifetime.
collector() ->
    spawn(fun() -> collect([]) end).

collect(Seen) ->
    receive
        {seen, From} ->
            From ! {seen, Seen},
            collect(Seen);
        Message ->
            collect(Seen ++ [Message])
    end.

sink(Pid) ->
    fun(Message) -> Pid ! Message end.

seen(Pid) ->
    Pid ! {seen, self()},
    receive
        {seen, Messages} -> Messages
    after 5000 -> erlang:error(timeout)
    end.

%% What the handler echoes of the answer a corpus case let through.
attached(#{<<"bogon">> := _}, Ip) ->
    #{<<"attached">> => true, <<"ip">> => Ip, <<"is_bogon">> => true, <<"is_bot">> => false,
      <<"error">> => null};
attached(#{<<"body">> := Body}, Ip) ->
    #{<<"attached">> => true, <<"ip">> => Ip, <<"is_bogon">> => maps:get(<<"is_bogon">>, Body, null),
      <<"is_bot">> => maps:get(<<"is_bot">>, Body, null), <<"error">> => null}.

fixture(#{<<"bogon">> := Ip}) ->
    %% Answered locally, so the stub is never asked and the synthesized shape is
    %% what gets pinned rather than a fixture's idea of it.
    {Ip, #{}};
fixture(#{<<"body">> := Body}) ->
    {maps:get(<<"ip">>, Body), Body}.

corpus(Section) ->
    {ok, Raw} = file:read_file(testdata_path()),
    maps:get(Section, maps:get(<<"middleware">>, json:decode(Raw))).

%% rebar3 runs from the project root, but a bare eunit run from anywhere else
%% would not, so fall back to walking up from the built application.
testdata_path() ->
    case filelib:is_regular("testdata/testdata.json") of
        true ->
            "testdata/testdata.json";
        false ->
            filename:join([code:lib_dir(internetdata_cowboy), "..", "..", "..", "..",
                           "testdata", "testdata.json"])
    end.
