# Changelog

What each release changed for you, newest first. Each line is a commit's summary, linked to its full description and diff.

## 2.0.18 - 2027-01-02

### Fixes

- Require internetdata 2.12.0: a download is checked against its SHA-256, an empty API key is said once, and a blocking rule ignores what names nothing ([`186786d`](https://github.com/internetdata/sdk-erlang-cowboy/commit/186786d545e02ffb84d2d19bade470440cd10560))

## 2.0.17 - 2026-12-30

### Fixes

- Require internetdata 2.11.2: a base URL with an @ past its host is refused ([`e3d32f8`](https://github.com/internetdata/sdk-erlang-cowboy/commit/e3d32f87535cb1c15a55c1b451c216d8473a0468))

## 2.0.16 - 2026-12-29

### Fixes

- Require internetdata 2.11.1: an address with its port is read, and fixes ([`04d9131`](https://github.com/internetdata/sdk-erlang-cowboy/commit/04d9131a981d5d5aa84ba309518b7be31562367f))

## 2.0.15 - 2026-12-28

### Features

- Require internetdata 2.11.0: the proxy match, five more crawlers, and fixes ([`7f46306`](https://github.com/internetdata/sdk-erlang-cowboy/commit/7f46306547e6bf463ffd8068a8cfbdccbab3bf19))

## 2.0.14 - 2026-12-27

### Fixes

- Require internetdata 2.10.1: four more crawlers, and a port past 65535 is refused ([`77e362f`](https://github.com/internetdata/sdk-erlang-cowboy/commit/77e362f16ba6133c698f87929cb4e4890b2290fc))

## 2.0.13 - 2026-12-26

### Features

- Require internetdata 2.10.0: a wrong base URL is logged, logins stay private ([`a780307`](https://github.com/internetdata/sdk-erlang-cowboy/commit/a780307f899db61f992351dc5d3a6f4ed87f4bfe))

### Fixes

- Refuse options that are no map without printing them ([`bda0c7c`](https://github.com/internetdata/sdk-erlang-cowboy/commit/bda0c7ce582178dc1408036e3b904b65887f1574))
- Keep a listener working across hot code upgrades ([`7bb9d6c`](https://github.com/internetdata/sdk-erlang-cowboy/commit/7bb9d6c965552404518686180af606836f016d75))

## 2.0.12 - 2026-12-25

### Features

- Require internetdata 2.9.0: the lookup says when a crawler's agent was withheld, and the API key stays out of errors ([`debe8d3`](https://github.com/internetdata/sdk-erlang-cowboy/commit/debe8d3ef9060398c043a5c5c40363a745600f11))

## 2.0.11 - 2026-12-24

### Features

- Require internetdata 2.8.0: a refused key and a failed lookup are logged, and a long User-Agent no longer gets past a block ([`74bb147`](https://github.com/internetdata/sdk-erlang-cowboy/commit/74bb147e8fbda0423a80e4e637fb46d9abe04007))

### Fixes

- Answer a condition your plan cannot answer with a 500 that names nothing ([`ab141e8`](https://github.com/internetdata/sdk-erlang-cowboy/commit/ab141e84bbe246a526eddd9b92422bbb0bce02b4))
- A core kept across a release upgrade answers the 500 without failing ([`8b7fea3`](https://github.com/internetdata/sdk-erlang-cowboy/commit/8b7fea36caf6d282a4b70c67c1b7a06a53f71e1c))

## 2.0.10 - 2026-12-23

### Fixes

- A chain with no core in the protocol env says so once ([`30c4203`](https://github.com/internetdata/sdk-erlang-cowboy/commit/30c4203a7c538addd8f057ba8f7fe9855f0576ad))
- README: an address using no key has a quota of its own ([`89fcabd`](https://github.com/internetdata/sdk-erlang-cowboy/commit/89fcabddcc18382841e756005a3f79c5d597db1a))
- A chain with no core says so once for each listener ([`8b226e4`](https://github.com/internetdata/sdk-erlang-cowboy/commit/8b226e4e10c40e54e794512de2f0a501d720d8b9))
- Require internetdata 2.7.1: the middleware warns once of a non-public client address, whatever the address ([`04d7fc2`](https://github.com/internetdata/sdk-erlang-cowboy/commit/04d7fc218db04ea5c1326911837034e9f5aaa838))

## 2.0.9 - 2026-12-22

### Fixes

- Refuse a skip or an on_blocked that cannot be called when the core is built ([`e810047`](https://github.com/internetdata/sdk-erlang-cowboy/commit/e81004719d3df02e9a11910542a0954c2f837ae7))

## 2.0.8 - 2026-12-21

### Fixes

- Require internetdata 2.6.1: a bound whose limit is no number is refused when built, and 25 more crawlers are named ([`f4c43db`](https://github.com/internetdata/sdk-erlang-cowboy/commit/f4c43dbc60c8ebb66c3ea659a22bd79e082304c1))

## 2.0.7 - 2026-12-16

### Features

- Require internetdata 2.6.0: IP Place's is_place and place, and the capped message ([`7700dc1`](https://github.com/internetdata/sdk-erlang-cowboy/commit/7700dc1c26aa731004c989b893f51d014a84b1d9))

## 2.0.6 - 2026-12-11

### Features

- Require internetdata 2.5.0: an IP ranges answer reads the domains it is listed under, and 9 more crawlers are named ([`637b210`](https://github.com/internetdata/sdk-erlang-cowboy/commit/637b21078c0aff10ac268e342a80a880ee407a70))

## 2.0.5 - 2026-12-10

### Features

- Require internetdata 2.4.0: warn of an option it does not read, naming the nearest one ([`fd39655`](https://github.com/internetdata/sdk-erlang-cowboy/commit/fd396555a670663fae9096c2ed95320a0ba18fdb))

## 2.0.4 - 2026-12-08

### Fixes

- Require internetdata 2.3.1: allow_bots sends the User-Agent of 36 more named crawlers ([`e4e75a2`](https://github.com/internetdata/sdk-erlang-cowboy/commit/e4e75a2df40d581f3b49cdcaa46f5f38c2b16fbb))

## 2.0.3 - 2026-12-07

### Features

- Require internetdata 2.3.0: a spent quota's 429 is logged once a minute ([`f8ce8c4`](https://github.com/internetdata/sdk-erlang-cowboy/commit/f8ce8c40a340aa9f02864868af7d1e0fca4a4f46))

## 2.0.2 - 2026-12-05

### Features

- Require internetdata 2.2.0: is_ispproxy and ispproxy, an ISP proxy ([`59795bc`](https://github.com/internetdata/sdk-erlang-cowboy/commit/59795bcf45c360d4a8b9f3674461ac595f2c5e12))

### Fixes

- Docs: a free key answers the basics on its quota ([`02ae5e2`](https://github.com/internetdata/sdk-erlang-cowboy/commit/02ae5e2b6fd471c2ce8865f72ba5f820a716fda1))

## 2.0.1 - 2026-12-03

### Features

- Require internetdata 2.1.0: reverse_ip, reverse_asn, reverse_ns, reverse_mx and a domain's company ([`6a2711e`](https://github.com/internetdata/sdk-erlang-cowboy/commit/6a2711e49baa7dcf19d8d7364cac1803c7323194))

## 2.0.0 - 2026-11-29

### Breaking changes

- Require internetdata 2.0.0: a capped lookup fails open and is logged ([`84b0e6b`](https://github.com/internetdata/sdk-erlang-cowboy/commit/84b0e6b0af40d7ea9ebb4f5f316158b04904556d))

## 1.1.4 - 2026-11-29

### Features

- Require internetdata 1.25.0: a lookup answer without company or abuse is read ([`536f699`](https://github.com/internetdata/sdk-erlang-cowboy/commit/536f69992595affe024417f588a4b0872d8ef16f))

## 1.1.3 - 2026-11-28

### Features

- Require internetdata 1.24.0: allow_bots sends only a crawler's User-Agent, at most four an address ([`d2d9f68`](https://github.com/internetdata/sdk-erlang-cowboy/commit/d2d9f68d6f17026dd8261a5801e332193a2ddf5d))

## 1.1.2 - 2026-11-27

### Features

- Require internetdata 1.23.0: a keyless answer without the AS's type is read ([`371177a`](https://github.com/internetdata/sdk-erlang-cowboy/commit/371177a9957fe7a636a01133e88d9123dab05a55))

## 1.1.1 - 2026-11-26

### Features

- Require internetdata 1.22.0: a keyless answer without the bot, carrier, satellite and service flags is read ([`5d80bd7`](https://github.com/internetdata/sdk-erlang-cowboy/commit/5d80bd7116e36ebc7c2fbcf5d5aa98fb25075177))

## 1.1.0 - 2026-11-25

### Features

- Require internetdata 1.21.0: allow_bots lets a verified crawler through ([`872bcf8`](https://github.com/internetdata/sdk-erlang-cowboy/commit/872bcf87fdf5477a2d7d8438bd242825ab8da251))
- README: let verified crawlers through with allow_bots ([`7b9a01f`](https://github.com/internetdata/sdk-erlang-cowboy/commit/7b9a01f776c45cf0710eb4f2f37de23566beece8))

### Fixes

- Test that each corpus case the condition lets through reaches the handler with its answer ([`c1befa1`](https://github.com/internetdata/sdk-erlang-cowboy/commit/c1befa162452079aaf04bed7878ccc44ddf0df39))

## 1.0.9 - 2026-11-24

### Features

- Require internetdata 1.20.0: a condition matches any element of a list member ([`dffcd03`](https://github.com/internetdata/sdk-erlang-cowboy/commit/dffcd03eb570a3e7e9841507bbd652fe112c5027))

## 1.0.8 - 2026-11-23

### Fixes

- Require internetdata 1.19.1: it refuses a lookup answer without is_bot ([`8227518`](https://github.com/internetdata/sdk-erlang-cowboy/commit/8227518e0f138c65a3e07a1503277af1b2dde07a))

## 1.0.7 - 2026-11-22

### Features

- Show a condition on is_bot, which every plan answers ([`38a7785`](https://github.com/internetdata/sdk-erlang-cowboy/commit/38a778556c7776e52f4181870b1b9f6d6b9e3165))

### Fixes

- Require internetdata 1.19.0: it reads is_bot and a bot's detail ([`d5cbf46`](https://github.com/internetdata/sdk-erlang-cowboy/commit/d5cbf46557286efc35c0d2844b97d8247936171b))
- Lock internetdata 1.19.0 ([`6a066ac`](https://github.com/internetdata/sdk-erlang-cowboy/commit/6a066ac17bbe6ef84d686996cf0057ab9ab1a7e2))

## 1.0.6 - 2026-11-21

### Fixes

- Require internetdata 1.18.1: its spec pin as republished ([`efb8683`](https://github.com/internetdata/sdk-erlang-cowboy/commit/efb868386879cc0c65da02fe87ae91477e456d3a))
- Lock internetdata 1.18.1 ([`c373064`](https://github.com/internetdata/sdk-erlang-cowboy/commit/c373064404cdfc8e17e7c8d75ac1f11ff91bec7c))

## 1.0.5 - 2026-11-20

### Fixes

- Require internetdata 1.18.0: it reads a paid domain answer's new members ([`2baa0b8`](https://github.com/internetdata/sdk-erlang-cowboy/commit/2baa0b89c8b4e2173d56be265e156abff382b9ff))
- Lock internetdata 1.18.0 ([`f5dc4ca`](https://github.com/internetdata/sdk-erlang-cowboy/commit/f5dc4ca56def52a128da31a741a561fb19f6ab44))

## 1.0.4 - 2026-11-20

### Fixes

- Require internetdata 1.17.3: its docs no longer give the trial a count ([`02935ea`](https://github.com/internetdata/sdk-erlang-cowboy/commit/02935ea4d833471674714a02bce07a18850d67ad))

## 1.0.3 - 2026-11-19

### Fixes

- Require internetdata 1.17.2: a reduced answer is cached a minute at most ([`aceffd7`](https://github.com/internetdata/sdk-erlang-cowboy/commit/aceffd7dd09dd825bbccbf06b640a780d0a55466))

## 1.0.2 - 2026-11-19

### Fixes

- Require Cowboy 2.18: older releases carry three security advisories ([`67f72ae`](https://github.com/internetdata/sdk-erlang-cowboy/commit/67f72aec6119c400a881c14cb0c8bef3b3c622e2))
- Require internetdata 1.17.1 and Cowboy 2.21 ([`2356aa1`](https://github.com/internetdata/sdk-erlang-cowboy/commit/2356aa1160f40543ccda4ac822bc2449a1471eb1))

## 1.0.1 - 2026-11-14

### Fixes

- Require internetdata 1.14.1: a 403 can mean the key lacks the ip.lookup scope ([`ccfa7cc`](https://github.com/internetdata/sdk-erlang-cowboy/commit/ccfa7cc4acc52606306afaee44fefc40a6c45a74))

## 1.0.0 - 2026-11-14

### Features

- Attach the visitor's InternetData record to every request, read with `internetdata_cowboy:lookup/1`: the location, the network and the company behind the address, and the anonymity and hosting flags your plan serves ([`30bcd39`](https://github.com/internetdata/sdk-erlang-cowboy/commit/30bcd398a527d35448c0632446e6dfd40d1a8435))
- Refuse a request with a `block_condition` written in the shape of a result or decoded from JSON, by country, network type, anonymity or any other member, with 403 or an `on_blocked` of your own ([`30bcd39`](https://github.com/internetdata/sdk-erlang-cowboy/commit/30bcd398a527d35448c0632446e6dfd40d1a8435))
- Choose where the client address comes from: the socket peer by default, `internetdata_selectors:xff/1`, `header/1` for a header your edge writes, `proxy_protocol/1` for a trusted balancer's PROXY header, or a fun of your own ([`30bcd39`](https://github.com/internetdata/sdk-erlang-cowboy/commit/30bcd398a527d35448c0632446e6dfd40d1a8435))
- Fail open on any lookup failure unless `fail_closed` is set, with a 2500 ms bound, no retry and a cache per core by default ([`30bcd39`](https://github.com/internetdata/sdk-erlang-cowboy/commit/30bcd398a527d35448c0632446e6dfd40d1a8435))
