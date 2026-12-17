-module(pulsebeam_egress_ffi).
-export([resolve_host/2, validate_addresses/2]).

%% Do not leak DNS results or resolver errors into diagnostics.
resolve_host(Host, CIDRs) ->
    case parse_cidrs(CIDRs) of
        {ok, Ranges} ->
            Parent = self(),
            Ref = make_ref(),
            %% Link cancellation to the check process: a killed/replaced monitor
            %% must not leave a detached DNS resolution worker.
            {Pid, Monitor} = spawn_opt(fun() ->
                Result = try
                    %% Absolute name: never try resolver search suffixes.
                    Name = binary_to_list(Host) ++ ".",
                    case {addresses(Name, inet), addresses(Name, inet6)} of
                        {{ok, A}, {ok, AAAA}} -> validate(A ++ AAAA, Ranges);
                        _ -> {error, nil}
                    end
                catch _:_ -> {error, nil}
                end,
                %% DNS has finished; remove link before normal exit so even
                %% callers trapping exits do not accumulate EXIT messages.
                unlink(Parent),
                Parent ! {Ref, Result}
            end, [link, monitor]),
            receive
                {Ref, Result} ->
                    erlang:demonitor(Monitor, [flush]),
                    Result;
                {'DOWN', Monitor, process, Pid, _} -> {error, nil}
            after 3000 ->
                %% Unlink first so killing the timed-out worker cannot kill
                %% the check process. Wait for DOWN before flushing its reply.
                unlink(Pid),
                exit(Pid, kill),
                receive {'DOWN', Monitor, process, Pid, _} -> ok end,
                receive {Ref, _} -> ok after 0 -> ok end,
                {error, nil}
            end;
        error -> {error, nil}
    end.

addresses(Name, Family) ->
    case inet:getaddrs(Name, Family) of
        {ok, Addrs} -> {ok, Addrs};
        %% No answer of this address family is normal.
        {error, nxdomain} -> {ok, []};
        _ -> error
    end.

validate_addresses(Texts, CIDRs) ->
    try
        {ok, Ranges} = parse_cidrs(CIDRs),
        Addrs = [begin {ok, A} = inet:parse_strict_address(binary_to_list(T)), A end
                 || T <- Texts],
        validate(Addrs, Ranges)
    catch _:_ -> {error, nil}
    end.

validate([], _) -> {error, nil};
validate([First | _] = Addrs, Ranges) ->
    case lists:all(fun(A) -> allowed(A, Ranges) end, Addrs) of
        true -> {ok, list_to_binary(inet:ntoa(First))};
        false -> {error, nil}
    end.

%% Explicit private-network opt-ins are restricted to RFC1918 and ULA.
%% A broad CIDR that crosses into another range is rejected entirely.
parse_cidrs(Text) ->
    try
        Parts = [string:trim(binary_to_list(P)) ||
                    P <- binary:split(Text, <<",">>, [global])],
        Ranges = case Parts of [""] -> []; _ -> [parse_cidr(P) || P <- Parts] end,
        {ok, Ranges}
    catch _:_ -> error
    end.

parse_cidr(Text) ->
    [Host, PrefixText] = string:split(Text, "/", all),
    {ok, Addr} = inet:parse_strict_address(Host),
    Prefix = list_to_integer(PrefixText),
    {Bits, Value} = ip_integer(Addr),
    true = Prefix >= 0 andalso Prefix =< Bits,
    Masked = (Value bsr (Bits - Prefix)) bsl (Bits - Prefix),
    true = Masked =:= Value,
    true = lists:any(fun({Base, BasePrefix}) ->
        Prefix >= BasePrefix andalso in_range(Addr, Base, BasePrefix)
    end, private_ranges()),
    {Addr, Prefix}.

private_ranges() ->
    [{{10,0,0,0},8}, {{172,16,0,0},12}, {{192,168,0,0},16},
     {{16#fc00,0,0,0,0,0,0,0},7}].

%% Cloud platform infrastructure and known IPv6 metadata addresses must
%% remain blocked even when an operator opts in a broad private subnet.
allowed({168,63,129,16}, _) -> false;
allowed({16#fd00,16#ec2,0,0,0,0,0,16#254}, _) -> false;
allowed({16#fd20,16#ce,0,0,0,0,0,16#254}, _) -> false;
allowed(Addr, Ranges) ->
    case lists:any(fun({Base, Prefix}) -> in_range(Addr, Base, Prefix) end,
                   private_ranges()) of
        true -> lists:any(fun({Base, Prefix}) -> in_range(Addr, Base, Prefix) end, Ranges);
        false -> public_address(Addr)
    end.

%% Deny IPv4 special-purpose, CGNAT, loopback, link-local/metadata,
%% documentation/benchmark and multicast/reserved space. IPv6 is limited
%% to global-unicast space, excluding special-purpose/tunnel/doc ranges.
%% IPv4 mapped, IPv4-compatible, NAT64, link-local, multicast, unspecified,
%% and loopback IPv6 are therefore denied regardless of configured CIDRs.
public_address({A,_,_,_} = Addr) when A >= 1, A < 224 ->
    not lists:any(fun({Base, Prefix}) -> in_range(Addr, Base, Prefix) end,
       [{{100,64,0,0},10}, {{127,0,0,0},8}, {{169,254,0,0},16},
        {{192,0,0,0},24}, {{192,0,2,0},24}, {{192,31,196,0},24},
        {{192,52,193,0},24}, {{192,88,99,0},24}, {{192,175,48,0},24},
        {{198,18,0,0},15}, {{198,51,100,0},24}, {{203,0,113,0},24}]);
public_address({_,_,_,_,_,_,_,_} = Addr) ->
    in_range(Addr, {16#2000,0,0,0,0,0,0,0}, 3)
    andalso not lists:any(fun({Base, Prefix}) -> in_range(Addr, Base, Prefix) end,
       [{{16#2001,0,0,0,0,0,0,0},23}, {{16#2001,16#db8,0,0,0,0,0,0},32},
        {{16#2002,0,0,0,0,0,0,0},16}, {{16#3fff,0,0,0,0,0,0,0},20}]);
public_address(_) -> false.

in_range(Addr, Base, Prefix) ->
    case {ip_integer(Addr), ip_integer(Base)} of
        {{Bits, A}, {Bits, B}} -> A bsr (Bits - Prefix) =:= B bsr (Bits - Prefix);
        _ -> false
    end.

ip_integer(Addr) when tuple_size(Addr) =:= 4 ->
    {32, lists:foldl(fun(N, Acc) -> (Acc bsl 8) bor N end, 0, tuple_to_list(Addr))};
ip_integer(Addr) when tuple_size(Addr) =:= 8 ->
    {128, lists:foldl(fun(N, Acc) -> (Acc bsl 16) bor N end, 0, tuple_to_list(Addr))}.
