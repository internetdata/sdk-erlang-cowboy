# [<img src="https://s3.internetdata.io/internetdata-public/brand/mark.svg" alt="InternetData" height="28"/>](https://internetdata.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-erlang-cowboy) InternetData Cowboy Middleware

[![Hex.pm](https://img.shields.io/hexpm/v/internetdata_cowboy.svg)](https://hex.pm/packages/internetdata_cowboy)
[![HexDocs](https://img.shields.io/badge/hex-docs-blue.svg)](https://hexdocs.pm/internetdata_cowboy)
[![license](https://img.shields.io/github/license/internetdata/sdk-erlang-cowboy.svg)](LICENSE)

The official [Cowboy](https://github.com/ninenines/cowboy) middleware for the [InternetData](https://internetdata.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-erlang-cowboy) API.

It looks up the visitor behind each request, where they are, which network they come from and whether it's a VPN, a proxy, Tor or a hosting server, and puts the answer on the request. Blocking is opt-in.

Elixir's `Plug.Cowboy` runs the same middleware chain, so this works there too through `protocol_options`.

## Getting Started

```erlang
{deps, [{internetdata_cowboy, "~> 2.0"}]}.
```

In a release, also name both in your `.app.src`, or the release boots without them and the first request fails with `undef`:

```erlang
{applications, [kernel, stdlib, cowboy, internetdata_cowboy]}
```

Requires OTP 27 or newer, and Cowboy 2.21 or newer.

**Start with a free API key**, no card needed: create one in the [console](https://app.internetdata.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-erlang-cowboy) and pass it in as `api_key`. A free key answers the basics on its organization's quota: the Tor, relay and anycast flags, the hostname, `location` to the country and `asn` without its `type`. Past the quota, each lookup fails with `quota_exceeded` until the quota resets, and the request is let through unless you set `fail_closed` ([below](#a-spent-quota)). A key option that is given but empty or unset warns once when the core is built: no key is sent, and the answers hold the basic fields alone. A paid plan answers more, the company and its abuse contact, the VPN and proxy flags, hosting, CDN, bots, the services and the city among them, at the volume you need ([pricing](https://internetdata.io/pricing?utm_source=readme&utm_medium=referral&utm_campaign=sdk-erlang-cowboy)).

Build the core once, at startup, and name this module in the chain:

```erlang
%% Stop at startup when the key never reached this deploy.
ApiKey = case string:trim(os:getenv("INTERNETDATA_API_KEY", "")) of
    "" -> error("INTERNETDATA_API_KEY is not set: set it to your InternetData API key");
    Value -> Value
end,
{ok, Core} = internetdata_cowboy:core(#{api_key => ApiKey}),
Dispatch = cowboy_router:compile([{'_', [{"/", my_handler, []}]}]),
{ok, _} = cowboy:start_clear(http, [{port, 8080}], #{
    env => #{dispatch => Dispatch, internetdata => Core},
    middlewares => [cowboy_router, internetdata_cowboy, cowboy_handler]
}).
```

**After `cowboy_router`**, so a request no route matches gets its 404 from the router without costing a lookup, and a `skip` can read the `bindings` and `path_info` the router set; **before `cowboy_handler`**, so a blocked request never reaches one.

The core owns the HTTP client and the answer cache, so build it once. One per request would mean neither ever helps.

Your handler reads what it found:

```erlang
init(Req, State) ->
    Body = case internetdata_cowboy:lookup(Req) of
        #{result := #{location := #{country_name := Country}}} ->
            <<"Hello, visitor from ", Country/binary>>;
        _ ->
            <<"Hello">>
    end,
    {ok, cowboy_req:reply(200, #{}, Body, Req), State}.
```

By default nothing is blocked. Every request carries a lookup and your own handlers decide what it means: a currency to show, a sign-up to review, a page to keep from some countries.

## Blocking

Set a `block_condition` and a matching request is answered with `403` and never reaches your handlers.

```erlang
internetdata_cowboy:core(#{
    api_key => ApiKey,  % read and checked as above
    block_condition => #{location => #{country => [<<"CU">>, <<"IR">>, <<"KP">>]}}
}).
```

A condition is written in the shape of a result, keyed by the same names the API uses, and only the members you name are considered, so it can refuse on anything in the answer. The country, the AS number and `is_anycast` work on a free key; `is_satellite` and `is_bot` need a paid plan that includes them:

```erlang
%% one network, by its AS number
#{asn => #{asn => 64500}}

%% anycast and satellite space: a list is OR
[#{is_anycast => true}, #{is_satellite => true}]

%% automated clients: crawlers, uptime monitors, scanners
#{is_bot => true}

%% an ISP proxy, a paid member: a proxy server in a datacenter on address space an internet
%% service provider registers or announces, so you can treat it apart from a datacenter proxy
#{is_ispproxy => true}

%% an address in a known place, such as an airport or a datacenter campus, a paid member
#{place => #{category => <<"airport">>}}

%% anonymity
[#{is_vpn => true}, #{is_tor => true}]

%% one provider
#{is_vpn => true, vpn => #{provider => <<"nordvpn">>}}

%% a numeric threshold
#{dcproxy => #{hits => #{gte => 5}}}
```

Values are matched by equality, strings without regard to case. A list means any-of. Against a member the answer holds as a list (`web`'s rows, `pubproxy.protocols`), a value matches when any one element does, and a map must match one element whole: `#{web => #{port => 443}}`. A map of `gte`/`gt`/`lte`/`lt` bounds a number and combines into a range; every bound you give must hold. Members set to `false`, `null` or `undefined` are ignored, so a condition states the signals you act on, and so is a `false`, a `null` or an empty map in a list of alternatives. One that constrains nothing would match every request, and is refused when the core is built rather than silently blocking all your traffic. An empty list of conditions is refused too. A `block_condition` that is left out or `null` blocks nothing.

Atom and binary keys both work, so a condition can come straight out of `json:decode/1` on your app's config file:

```erlang
{ok, Raw} = file:read_file("policy.json"),
internetdata_cowboy:core(#{api_key => ApiKey, block_condition => json:decode(Raw)}).
```

**Write strings as binaries.** An Erlang string is a list of codepoints, so `"nordvpn"` and an any-of of those numbers are the same term. A bare string is accepted anyway, but binaries have no such ambiguity and are what `json:decode/1` produces.

A rule on residential proxies or hosting also refuses people on iCloud Private Relay, Apple's service for iPhone and Mac users, because their addresses are often seen as both. A condition can't make an exception, since a `false` in it is ignored, so write such a rule in your handler and let `is_relay` through first. `allow_bots` covers only your `block_condition`, so let a verified crawler through there too:

```erlang
decide(#{result := #{is_relay := true}}) -> allow;
decide(#{result := #{user_agent := #{verdict := <<"verified">>}}}) -> allow;
decide(#{agent_withheld := true, result := #{bot := #{verified := true}}}) -> allow;
decide(#{result := #{is_resproxy := true}}) -> ask;
decide(#{result := #{is_hosting := true}}) -> ask;
decide(_) -> allow.

init(Req, State) ->
    case decide(internetdata_cowboy:lookup(Req)) of
        allow -> {ok, cowboy_req:reply(200, #{}, <<"Welcome">>, Req), State};
        ask -> {ok, cowboy_req:reply(403, #{}, <<"Please sign in">>, Req), State}
    end.
```

Replace the refusal with `on_blocked`, which must reply:

```erlang
on_blocked => fun(Req, _Found) ->
    cowboy_req:reply(451, #{}, <<"Not available in your country">>, Req)
end
```

## Letting verified crawlers through

Set `allow_bots => true` and the middleware sends each request's own `User-Agent` with its lookup when it names a crawler, and a request whose answer says its agent is `verified` (the agent's operator, such as Google for Googlebot, vouches for the address) is never refused, whatever your `block_condition` matches. The answer is still attached, with its `user_agent` verdict:

```erlang
internetdata_cowboy:core(#{api_key => Key, allow_bots => true,
                           block_condition => #{is_bot => true}}).
```

```erlang
case internetdata_cowboy:lookup(Req) of
    #{result := #{user_agent := #{agent := Agent, verdict := <<"verified">>}}} -> {crawler, Agent};
    _ -> visitor
end
```

Any other agent, or none, is not sent, since its verdict could only be `not_bot`. One address is looked up with at most four crawler agents an hour: past those its lookup sends none, and a request passes as a crawler only where the answer's `bot.verified` is true. A lookup whose crawler's agent was not sent, past those four or because the cut to the 1,024 bytes the API reads took the crawler's name, carries `agent_withheld => true`: its answer has no `user_agent`, as on a plan that serves none, so check it before you judge a missing verdict yourself. A condition can name the verdict, such as `#{user_agent => #{verdict => <<"spoofed">>}}` to refuse a crawler that is not what it claims; it can match only with `allow_bots` on. The verdict needs a paid plan that includes it: a key on any other plan is never answered one, so when an agent was sent and the answer carries no `user_agent`, nothing is let through and the middleware warns once, as `on_missing_field` says. Off by default, so the cache holds one answer per address rather than one per agent.

A rule on the verdict can't match a request whose agent was withheld, so a forged crawler that sends four made-up crawler agents first, or pads its agent so the name falls past the cut, gets past it. If that matters to you, refuse those in your handler wherever the answer has a `bot` to check them by, keeping the addresses a bot's operator vouches for:

```erlang
unproven(#{agent_withheld := true, result := #{bot := Bot}}) -> not maps:get(verified, Bot, false);
unproven(_) -> false.

init(Req, State) ->
    Status = case unproven(internetdata_cowboy:lookup(Req)) of
        true -> 403;
        false -> 200
    end,
    {ok, cowboy_req:reply(Status, Req), State}.
```

On a plan whose answers carry no `bot`, nothing can check such a request, so the sample lets it through, forged or not: refusing it would refuse the real crawler too. A failed lookup is let through here as well, unless you set `fail_closed`.

## Where the client address comes from

This is the setting that decides whether any of the above works, and it is the one thing only you can get right.

By default the middleware uses `cowboy_req:peer/1`. **Cowboy has no trusted-proxy setting**, so that is the socket peer and nothing else. If your app sits behind nginx, a load balancer, or a CDN, every visitor arrives wearing your proxy's address, and that is the address that gets looked up: every visitor gets your proxy's country and network, and if it is a hosting address, a hosting rule blocks everyone. nginx on the same machine is `127.0.0.1` and a load balancer usually has a private address, which the middleware answers locally without a lookup, as an address with no country, and logs a warning.

For an edge that writes the address into its own header, name the header:

```erlang
ip_selector => internetdata_selectors:header(<<"CF-Connecting-IP">>)   % or True-Client-IP
```

That header is read from every connection, whatever your proxy settings, so name it only when your edge is the one way in: let only its published address ranges reach the app, or have your own proxy drop the header from every other connection. Otherwise a visitor who reaches the app directly picks the address that gets looked up.

`internetdata_selectors:xff(0)` reads the left-most `X-Forwarded-For` entry. Be aware that the left-most entry is whatever the caller sent, because proxies append to that header, so it's only trustworthy when an edge you control overwrites it. If you know how many proxies sit in front, count from the right instead: `xff(1)` is the address your nearest proxy saw.

Behind a balancer that speaks the PROXY protocol (nginx's stream module with `proxy_protocol on`, HAProxy's `send-proxy`), start the listener with `proxy_header => true` and read the source address the header carries. Cowboy reads any connection's header that way, so the selector believes it only from the balancers you list, as addresses or CIDR blocks, and answers the socket peer for anyone else:

```erlang
{ok, _} = cowboy:start_clear(http, [{port, 8080}], #{
    proxy_header => true,
    env => #{dispatch => Dispatch, internetdata => Core},
    middlewares => [cowboy_router, internetdata_cowboy, cowboy_handler]
}),
```

and build the core with the selector:

```erlang
ip_selector => internetdata_selectors:proxy_protocol([<<"10.0.0.0/8">>])
```

A balancer's own health check sends a header with no source, and is checked as the balancer. Cowboy's own guide says to enable `proxy_header` only on a listener that nothing but your balancers can reach.

Anything else, pass your own fun. It receives a view of the request and returns an address:

```erlang
ip_selector => fun(View) -> (maps:get(header, View))(<<"x-real-ip">>) end
```

If the address resolves to a private one, the middleware says so once through `on_warn`, which defaults to `logger:warning/1`. That is expected on localhost and is the signal to fix your configuration anywhere else.

An option the middleware does not read is warned of the same way when the core is built, naming the nearest one (`block_conditon` for `block_condition`, `on_blocekd` for `on_blocked`). It does nothing, and the core still builds.

## When a lookup fails

The request is let through, and the reason is on the lookup's `error` key. Our outage should not become yours, so a network failure, a rate limit or a rejected key all fail open. The middleware logs it, naming the kind and whether the request was let through or refused: a refused key (`unauthorized` or `forbidden`) at error level through `on_error`, and `network`, `server_error` and `rate_limited` as a warning through `on_warn`, each at most once a minute per core. A `bad_request`, which a visitor can cause, is not logged.

Set `fail_closed => true` to block instead. Private addresses are answered locally and never fail, so this will not lock you out in development.

### A spent quota

A key past its organization's quota is refused with a 429, which is a failed lookup here like any other: the request is let through with nothing attached but the lookup's `error`, `kind` `quota_exceeded`. It lasts until the quota resets, so it is never retried, and `fail_closed => true` refuses it. The middleware logs it at error level, naming `quota_exceeded`, through `on_error` (default `logger:error/1`), at most once a minute per core, so a site that fails open still hears of it. An answer whose `cap_reached` is true (none is today) is the same failed lookup, its `result` holding the answer, and is logged the same way.

```erlang
case internetdata_cowboy:lookup(Req) of
    #{error := #{kind := quota_exceeded}} ->
        %% The quota is spent; a capped answer, if any, is the error's result.
        unknown;
    #{result := Result} when is_map(Result) ->
        maps:get(is_anycast, Result);
    _ ->
        unknown
end
```

## Cost and latency

Answers are cached per core for an hour, so a returning visitor costs nothing, and private addresses never leave the process. A cache miss is one request to our API, bounded at 2500 ms by default and not retried: on a request path, failing open quickly beats holding a visitor while we try again. Both are adjustable, and so is the cache, through a client you build yourself and pass as `client`.

Skip what you do not care about:

```erlang
skip => fun(Req) -> cowboy_req:path(Req) =:= <<"/healthz">> end
```

If you already hold an `internetdata` client, pass it as `client` and the middleware will share it rather than building a second cache.

Beyond a few million distinct visitors a day, stop calling the API per request: look addresses up locally in [our databases](https://internetdata.io/databases?utm_source=readme&utm_medium=referral&utm_campaign=sdk-erlang-cowboy) instead.

## Absent is not false

The basics, which a free key gets, leave out `is_vpn`, `is_hosting`, `is_cdn`, the five proxy flags (`is_ispproxy` and `ispproxy` among them), `is_bot`, `is_place`, `is_carrier`, `is_satellite`, `is_ssh`, `is_smtp`, `is_web`, `is_dns_resolver` and `is_bittorrent`, the detail behind them, `company` and `abuse`, and the paid members inside `location` and `asn`, such as `city` and `type`. A member your plan does not include is ABSENT from the result map, which means "not in your plan" rather than "checked, and no", with no exception: no flag reads `false` there, no `type` an empty binary, and no `company` or `abuse` an empty map.

```erlang
maps:get(is_vpn, Result, false)        % when you only want the flag
maps:get(is_vpn, Result, undefined)    % when the difference matters
```

A `block_condition` naming a member your plan does not serve, `location.city` on the basics included, or `company` where the answer has none, can never match, so the middleware warns once instead of failing silently. Set `on_missing_field => error` to make it an error, which this middleware answers with a `500` saying only `internal error`, logging the fields through `on_error` at most once a minute.

## Other Libraries

There are official InternetData client libraries available for many languages including PHP, Python, Go, Java, and Ruby. See our GitHub at https://github.com/internetdata for more.

## About InternetData

Geolocation, anonymity, ownership, network, service and domain data for any IP address, AS or domain, by API or as databases you download.

[<picture><source media="(prefers-color-scheme: dark)" srcset="https://s3.internetdata.io/internetdata-public/brand/logo-dark.svg"><img src="https://s3.internetdata.io/internetdata-public/brand/logo.svg" alt="InternetData" height="40"/></picture>](https://internetdata.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-erlang-cowboy)

## License

This project is licensed under the [MIT License](LICENSE).
