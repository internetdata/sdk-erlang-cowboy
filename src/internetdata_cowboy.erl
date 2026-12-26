%% @doc The official Cowboy middleware for the InternetData API.
%%
%% It looks up the visitor behind each request - where they are, which network
%% they come from, and whether it is a VPN, a proxy, Tor or a hosting server - and
%% puts the answer on the request, where your handlers can read it with
%% {@link lookup/1}. Blocking is opt-in.
%%
%% Build the core once, at startup, and name this module in the middleware
%% chain:
%%
%% ```
%% {ok, Core} = internetdata_cowboy:core(#{api_key => os:getenv("INTERNETDATA_API_KEY")}),
%% Dispatch = cowboy_router:compile([{'_', [{"/", my_handler, []}]}]),
%% cowboy:start_clear(http, [{port, 8080}], #{
%%     env => #{dispatch => Dispatch, internetdata => Core},
%%     middlewares => [cowboy_router, internetdata_cowboy, cowboy_handler]
%% }).
%% '''
%%
%% AFTER `cowboy_router', so a `skip' can look at the matched route, and BEFORE
%% `cowboy_handler', so a blocked request never reaches one.
%%
%% The framework-agnostic half lives in `internetdata_middleware'. Elixir's
%% `Plug.Cowboy' runs the same chain, so this works there through
%% `protocol_options'.
-module(internetdata_cowboy).

-behaviour(cowboy_middleware).

-export([core/1, execute/2, lookup/1]).
%% The default `on_blocked' and `skip', exported so a core holds them by name and keeps
%% working when a newer version of this module is loaded.
-export([refuse/2, skip_none/1]).

-export_type([options/0]).

%% Everything `internetdata_middleware:options()' takes, plus the two settings
%% that need Cowboy's own request type and so cannot live in the shared core.
-type options() :: #{
    %% Answers a request the condition matched, and must reply. Defaults to 403
    %% with a short JSON body. The handler never runs either way.
    on_blocked => fun((cowboy_req:req(), internetdata_middleware:lookup()) -> cowboy_req:req()),
    %% Claims a request, so it is never classified - health checks, static
    %% assets, anything a chain-wide middleware would otherwise pay for.
    skip => fun((cowboy_req:req()) -> boolean()),
    _ => _
}.

%% Where the answer is stored on the request. `cowboy_router' adds `bindings'
%% and `path_info' to the same map, so this is the shape Cowboy already uses to
%% pass a middleware's findings down the chain.
-define(REQ_KEY, internetdata).

%% How often the error behind a 500 is logged: it comes with every request.
-define(LOG_MS, 60000).

%% @doc Build the core, refusing a condition that constrains nothing, and an option
%% that no request could use: `{error, {bad_option, Name, Value, Message}}'.
%%
%% With `on_missing_field' set to `error', a condition the plan cannot answer is a
%% 500 whose body says only `internal error', and the fields it names are logged
%% through `on_error' (default `logger:error/1'), at most once a minute.
%%
%% A key that names none of this adapter's options or the shared core's does
%% nothing, so it is warned of once, naming the nearest option, through `on_warn'
%% (default `logger:warning/1'), and the core still builds.
%%
%% Do this ONCE, at startup, and put the result in the protocol env: it owns the
%% HTTP client and the answer cache, and one per request would mean neither ever
%% helps.
-spec core(options()) -> {ok, map()} | {error, term()}.
core(Options) ->
    case uncallable(Options) of
        none ->
            build(Options);
        {Name, Value, Message} ->
            {error, {bad_option, Name, Value, Message}}
    end.

%% The core is told this adapter's own names, so they are no strays to it and a
%% misspelling of one is named with them as the nearest.
build(Options) ->
    case internetdata_middleware:new(Options, [on_blocked, skip]) of
        {error, _} = Error ->
            Error;
        {ok, Core} ->
            {ok, #{
                core => Core,
                on_blocked => maps:get(on_blocked, Options, fun ?MODULE:refuse/2),
                skip => maps:get(skip, Options, fun ?MODULE:skip_none/1),
                on_error => maps:get(on_error, Options, fun logger:error/1),
                missing_log => never_logged()
            }}
    end.

%% Set a minute back, so the first is logged.
never_logged() ->
    Ref = atomics:new(1, [{signed, true}]),
    ok = atomics:put(Ref, 1, erlang:monotonic_time(millisecond) - ?LOG_MS),
    Ref.

%% A `skip' or an `on_blocked' that cannot be called raised `badfun' or `badarity' in
%% the request that reached it, so a core built with one failed every request.
uncallable(Options) when not is_map(Options) ->
    %% The shared core refuses it, without printing it: a proplist holds the API key.
    none;
uncallable(Options) ->
    Wanted = [{skip, 1, <<"skip must be a fun of one argument, the request">>},
              {on_blocked, 2, <<"on_blocked must be a fun of two arguments, the request and what was found">>}],
    case [{Name, Value, Message} || {Name, Arity, Message} <- Wanted,
                                    {ok, Value} <- [maps:find(Name, Options)],
                                    not is_function(Value, Arity)] of
        [First | _] -> First;
        [] -> none
    end.

%% @doc The Cowboy middleware callback. You do not call this yourself.
-spec execute(cowboy_req:req(), cowboy_middleware:env()) ->
    {ok, cowboy_req:req(), cowboy_middleware:env()} | {stop, cowboy_req:req()}.
execute(Req, Env) ->
    case maps:get(?REQ_KEY, Env, undefined) of
        undefined ->
            %% Named in the chain but never configured. Letting the request
            %% through is the same fail-open the rest of this middleware
            %% promises.
            warn_unconfigured(maps:get(ref, Req, undefined)),
            {ok, Req, Env};
        Configured ->
            classify(Configured, Req, Env)
    end.

%% Said once a listener, not once a request: it is the same mistake on each. The
%% listener's name is the application's, so no visitor adds one.
warn_unconfigured(Listener) ->
    Key = {?MODULE, unconfigured, Listener},
    case persistent_term:get(Key, false) of
        true ->
            ok;
        false ->
            persistent_term:put(Key, true),
            logger:warning(
                <<"internetdata: no `internetdata' key in the protocol env, so nothing was "
                    "looked up; put the result of internetdata_cowboy:core/1 there">>
            )
    end.

%% @doc What the middleware found out about this visitor.
%%
%% `undefined' when the middleware did not run for this route, or when `skip'
%% claimed the request.
-spec lookup(cowboy_req:req()) -> internetdata_middleware:lookup() | undefined.
lookup(Req) ->
    maps:get(?REQ_KEY, Req, undefined).

classify(#{core := Core, on_blocked := OnBlocked, skip := Skip} = Configured, Req, Env) ->
    case Skip(Req) of
        true ->
            {ok, Req, Env};
        false ->
            case internetdata_middleware:evaluate(Core, view(Req)) of
                %% A condition naming a member the plan does not serve, with
                %% on_missing_field set to error. The message names what the site
                %% blocks on, so it goes to the log and not to the visitor. A failed
                %% LOOKUP never reaches here: it rides on the lookup's `error' key.
                {error, {missing_members, _Missing, Message}} ->
                    report_missing(Configured, Message),
                    {stop, cowboy_req:reply(500, #{<<"content-type">> => <<"application/json">>},
                                            <<"{\"error\":\"internal error\"}">>, Req)};
                {ok, #{blocked := true} = Found} ->
                    {stop, OnBlocked(Req#{?REQ_KEY => Found}, Found)};
                {ok, Found} ->
                    {ok, Req#{?REQ_KEY => Found}, Env}
            end
    end.

%% Of everyone failing at once, one process wins the minute and logs.
report_missing(#{on_error := OnError, missing_log := Logged}, Message) ->
    Now = erlang:monotonic_time(millisecond),
    Last = atomics:get(Logged, 1),
    _ = Now - Last >= ?LOG_MS andalso atomics:compare_exchange(Logged, 1, Last, Now) =:= ok
        andalso OnError(<<Message/binary, " Each such request is answered 500 (logged at most once a "
                          "minute).">>),
    ok;
%% A core built before 2.0.11 and kept across a release upgrade has neither: failing here
%% would put the whole core into a crash report.
report_missing(_Configured, _Message) ->
    ok.

%% Cowboy has NO trusted-proxy setting, so `peer' is the socket peer and nothing
%% else. Behind a proxy that is the proxy's own address, which is why the README
%% spends most of its length on the selector. A listener started with
%% `proxy_header => true' puts the decoded PROXY header on the request itself,
%% under `proxy_header' (there is no accessor), and its source address is what
%% `internetdata_selectors:proxy_protocol/1' reads, from a trusted peer only.
view(Req) ->
    #{
        header => fun(Name) -> cowboy_req:header(Name, Req, undefined) end,
        framework_ip => fun() ->
            {Address, _Port} = cowboy_req:peer(Req),
            list_to_binary(inet:ntoa(Address))
        end,
        proxy_address => fun() ->
            case maps:get(proxy_header, Req, undefined) of
                #{src_address := Address} when is_tuple(Address) ->
                    list_to_binary(inet:ntoa(Address));
                _ ->
                    undefined
            end
        end
    }.

%% @private
-spec refuse(cowboy_req:req(), internetdata_middleware:lookup()) -> cowboy_req:req().
refuse(Req, _Found) ->
    cowboy_req:reply(
        403, #{<<"content-type">> => <<"application/json">>},
        <<"{\"error\":\"access denied\"}">>, Req
    ).

%% @private
-spec skip_none(cowboy_req:req()) -> boolean().
skip_none(_Req) ->
    false.
