%% A core is built once and kept in the listener's env, so a release upgrade loads new
%% versions of the modules under it. A fun made in a module dies with the second such
%% load unless it names an exported function, and each request then raised `badfun'.
-module(internetdata_cowboy_kept_core_tests).

-include_lib("eunit/include/eunit.hrl").

-export([init/2]).

-define(VPN_IP, "45.83.91.1").

a_listener_kept_across_two_hot_loads_still_judges_requests_test_() ->
    {timeout, 60, fun() ->
        {ok, _} = application:ensure_all_started(cowboy),
        {ok, _} = application:ensure_all_started(inets),
        Client = internetdata:new(#{http => fun vpn/1, cache => false}),
        {ok, Core} = internetdata_cowboy:core(#{client => Client, block_condition => #{is_vpn => true},
                                                ip_selector => internetdata_selectors:header("x-real-ip")}),
        Dispatch = cowboy_router:compile([{'_', [{"/", ?MODULE, []}]}]),
        {ok, _} = cowboy:start_clear(?MODULE, [{port, 0}], #{
            env => #{dispatch => Dispatch, internetdata => Core},
            middlewares => [cowboy_router, internetdata_cowboy, cowboy_handler]
        }),
        Loaded = [internetdata_upgrade:load_changed(Module)
                  || Module <- [internetdata, internetdata_middleware, internetdata_selectors,
                                internetdata_cowboy]]
            ++ [internetdata_upgrade:load_unchanged(internetdata_selector_funs)
                || code:which(internetdata_selector_funs) =/= non_existing],
        try
            Url = "http://127.0.0.1:" ++ integer_to_list(ranch:get_port(?MODULE)) ++ "/",
            ?assertEqual({403, <<"{\"error\":\"access denied\"}">>}, get(Url, [{"x-real-ip", ?VPN_IP}])),
            %% The socket peer is loopback, which is answered locally and passes.
            ?assertEqual({200, <<"hello">>}, get(Url, []))
        after
            [internetdata_upgrade:restore(Original) || Original <- Loaded],
            ok = cowboy:stop_listener(?MODULE)
        end
    end}.

init(Req, State) ->
    {ok, cowboy_req:reply(200, #{}, <<"hello">>, Req), State}.

%% A VPN's answer as the free plan's carries it, with the flag set.
vpn(_Request) ->
    Location = maps:from_keys([<<"continent">>, <<"continent_name">>, <<"country">>, <<"country_name">>,
                               <<"timezone">>, <<"currency_code">>, <<"currency_name">>,
                               <<"currency_symbol">>, <<"flag_emoji">>, <<"flag_unicode">>], <<>>),
    Asn = maps:from_keys([<<"name">>, <<"domain">>, <<"prefix">>, <<"country">>, <<"rpki_status">>], <<>>),
    Flags = maps:from_keys([<<"is_bogon">>, <<"is_tor">>, <<"is_relay">>, <<"is_anycast">>], false),
    Body = Flags#{<<"ip">> => <<?VPN_IP>>, <<"is_vpn">> => true, <<"tor">> => #{}, <<"relay">> => #{},
                  <<"location">> => Location, <<"asn">> => Asn#{<<"asn">> => 0}, <<"hostname">> => <<>>},
    {ok, #{status => 200, headers => [], body => iolist_to_binary(json:encode(Body))}}.

get(Url, Headers) ->
    {ok, {{_, Status, _}, _, Body}} = httpc:request(get, {Url, Headers}, [], [{body_format, binary}]),
    {Status, Body}.
