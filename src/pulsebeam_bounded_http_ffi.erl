%% One HTTP/1.1 connection per check with explicit receive credit. Gun and
%% Cowlib handle HTTP framing; this adapter owns only budgets and lifecycle.
-module(pulsebeam_bounded_http_ffi).
-export([send/7]).

-define(BODY_LIMIT, 65536).
-define(HEADER_LIMIT, 16384).
-define(TRAILER_LIMIT, 8192).
-define(CONNECT_TIMEOUT, 4000).
-define(IDLE_TIMEOUT, 3000).
-define(TOTAL_TIMEOUT, 12000).
-define(RECV_BUFFER, 8192).

%% Target = validated original authority; Pinned = pre-resolved/approved IP
%% or none for trusted operator / test destinations. No DNS lookup is performed
%% by this adapter for a pinned address (Gun receives an inet tuple).
send(Pinned, Host0, Port, Tls, Method, Path, {Headers, Payload}) ->
    Parent = self(),
    Ref = make_ref(),
    {Worker, Mon} = spawn_opt(fun() ->
        Result = try
            execute(Parent, Pinned, Host0, Port, Tls, Method, Path, Headers, Payload)
        catch
            _:_ -> {error, invalid_response}
        end,
        %% The connection is already closed before severing the lifecycle link.
        unlink(Parent),
        Parent ! {Ref, Result}
    end, [link, monitor]),
    %% Emergency supervisor deadline. The isolated owner is killed on expiry;
    %% Gun closes its connection on owner death. No late messages reach the
    %% monitor's mailbox (Gun replies go to Worker only).
    receive
        {Ref, Result} ->
            erlang:demonitor(Mon, [flush]),
            Result;
        {'DOWN', Mon, process, Worker, _} ->
            {error, invalid_response}
    after ?TOTAL_TIMEOUT + 500 ->
        %% The worker is normally linked for parent-death cancellation. Never
        %% let our own emergency timeout kill the calling monitor process.
        unlink(Worker),
        exit(Worker, kill),
        receive {'DOWN', Mon, process, Worker, _} -> ok after 250 -> erlang:demonitor(Mon, [flush]) end,
        receive {Ref, _} -> ok after 0 -> ok end,
        {error, timeout}
    end.

execute(Parent, Pinned, Host0, Port, Tls, Method, Path, Headers, Payload) ->
    Host = unbracket(Host0),
    case valid_request(Host, Port, Method, Path) of
        false -> {error, invalid_request};
        true -> case connect_address(Pinned, Host) of
            error -> {error, invalid_request};
            {ok, Address} ->
                Deadline = erlang:monotonic_time(millisecond) + ?TOTAL_TIMEOUT,
                Options = options(Tls, Host),
                Authority = authority(Host, Port, Tls),
                RequestHeaders = [{<<"host">>, Authority}, {<<"connection">>, <<"close">>},
                    {<<"accept-encoding">>, <<"identity">>} | Headers],
                case gun:open(Address, Port, Options) of
                    {ok, Conn} ->
                        Mon = erlang:monitor(process, Conn),
                        try
                            guard_connection(Parent, self(), Conn),
                            case gun:await_up(Conn, remaining(Deadline, ?CONNECT_TIMEOUT * 2), Mon) of
                                {ok, http} ->
                                    Stream = gun:request(Conn, Method, Path, RequestHeaders, Payload, #{flow => 1}),
                                    await_response(Conn, Stream, Mon, Deadline, 0);
                                {error, Reason} -> {error, connection_error(Reason)};
                                _ -> {error, connection_failed}
                            end
                        after
                            %% No connection reuse, redirect, retry or fallback.
                            catch gun:close(Conn),
                            erlang:demonitor(Mon, [flush])
                        end;
                    {error, _} -> {error, connection_failed}
                end
        end
    end.

%% Gun monitors its owner, but closes an active stream gracefully by default.
%% A separate lifecycle guard force-terminates the temporary Gun connection
%% when its monitor caller or isolated HTTP worker dies. Installing the guard
%% before the first request makes it impossible to leave an active orphan
%% response even if the caller is killed immediately after sending.
guard_connection(Parent, Worker, Conn) ->
    Guard = spawn(fun() ->
        ParentMon = erlang:monitor(process, Parent),
        WorkerMon = erlang:monitor(process, Worker),
        ConnMon = erlang:monitor(process, Conn),
        Worker ! {guard_ready, self()},
        receive
            {'DOWN', ParentMon, process, Parent, _} ->
                exit(Conn, kill),
                exit(Worker, kill);
            {'DOWN', WorkerMon, process, Worker, _} ->
                exit(Conn, kill);
            {'DOWN', ConnMon, process, Conn, _} ->
                ok
        end
    end),
    receive {guard_ready, Guard} -> ok after 1000 -> error(connection_guard_timeout) end.

valid_request(Host, Port, Method, Path) ->
    byte_size(Host) > 0 andalso byte_size(Host) =< 253
    andalso Port >= 1 andalso Port =< 65535
    andalso lists:member(Method, [<<"GET">>, <<"HEAD">>, <<"POST">>])
    andalso byte_size(Path) > 0
    andalso binary:at(Path, 0) =:= $/
    andalso safe_bytes(Host) andalso safe_bytes(Path).

safe_bytes(<<>>) -> true;
safe_bytes(<<Byte, Rest/binary>>) when Byte > 32, Byte < 127 -> safe_bytes(Rest);
safe_bytes(_) -> false.

unbracket(<<"[", Rest/binary>>) when byte_size(Rest) > 0 ->
    case binary:last(Rest) of
        $] -> binary:part(Rest, 0, byte_size(Rest)-1);
        _ -> Rest
    end;
unbracket(Host) -> Host.

connect_address({some, Pinned}, _) ->
    case inet:parse_address(binary_to_list(Pinned)) of
        {ok, Addr} -> {ok, Addr};
        _ -> error
    end;
connect_address(none, Host) ->
    case inet:parse_address(binary_to_list(Host)) of
        {ok, Addr} -> {ok, Addr};
        _ -> {ok, binary_to_list(Host)}
    end.

authority(Host, Port, Tls) ->
    HostName = case binary:match(Host, <<":">>) of
        nomatch -> Host;
        _ -> <<"[", Host/binary, "]">>
    end,
    case {Tls, Port} of
        {true, 443} -> HostName;
        {false, 80} -> HostName;
        _ -> <<HostName/binary, ":", (integer_to_binary(Port))/binary>>
    end.

options(Tls, Host) ->
    Base = #{
        protocols => [http],
        retry => 0,
        domain_lookup_timeout => ?CONNECT_TIMEOUT,
        connect_timeout => ?CONNECT_TIMEOUT,
        tls_handshake_timeout => ?CONNECT_TIMEOUT,
        tcp_opts => [{buffer, ?RECV_BUFFER}, {recbuf, ?RECV_BUFFER},
            {send_timeout, ?IDLE_TIMEOUT}, {send_timeout_close, true}],
        http_opts => #{flow => 1, keepalive => infinity, max_headers => 64,
            max_header_block_size => ?HEADER_LIMIT,
            max_trailer_block_size => ?TRAILER_LIMIT, max_informational => 4}
    },
    case Tls of
        true ->
            Base#{transport => tls, tls_opts => [
                {verify, verify_peer}, {cacerts, public_key:cacerts_get()},
                {server_name_indication, binary_to_list(Host)},
                {customize_hostname_check, [{match_fun, public_key:pkix_verify_hostname_match_fun(https)}]}
            ]};
        false -> Base#{transport => tcp}
    end.

remaining(Deadline, Limit) ->
    max(0, min(Limit, Deadline - erlang:monotonic_time(millisecond))).

await_response(Conn, Stream, Mon, Deadline, HeaderBytes) ->
    case remaining(Deadline, ?IDLE_TIMEOUT) of
        0 -> cancel(Conn, Stream), {error, timeout};
        Wait -> await_response_wait(Conn, Stream, Mon, Deadline, HeaderBytes, Wait)
    end.

await_response_wait(Conn, Stream, Mon, Deadline, HeaderBytes, Wait) ->
    case gun:await(Conn, Stream, Wait, Mon) of
        {inform, _, Headers} ->
            Size = HeaderBytes + header_size(Headers),
            case Size =< ?HEADER_LIMIT of
                true -> await_response(Conn, Stream, Mon, Deadline, Size);
                false -> cancel(Conn, Stream), {error, invalid_response}
            end;
        {response, Fin, Status, Headers} when Status >= 100, Status =< 599 ->
            case HeaderBytes + header_size(Headers) =< ?HEADER_LIMIT of
                false -> unavailable(Conn, Stream, Status);
                true when Fin =:= fin -> {ok, {Status, {some, <<>>}}};
                true ->
                    case exceeds_length(Headers) of
                        true -> unavailable(Conn, Stream, Status);
                        false -> await_body(Conn, Stream, Mon, Deadline, Status, [], 0)
                    end
            end;
        {error, timeout} -> cancel(Conn, Stream), {error, timeout};
        {error, _} -> cancel(Conn, Stream), {error, invalid_response};
        _ -> cancel(Conn, Stream), {error, invalid_response}
    end.

%% Gun also enforces soft parser caps before a complete header arrives. This
%% post-parse bound covers a complete oversized block arriving in one read.
header_size(Headers) ->
    lists:foldl(fun({Name, Value}, Acc) ->
        Acc + byte_size(Name) + byte_size(Value) + 4
    end, 0, Headers).

exceeds_length(Headers) ->
    case lists:keyfind(<<"content-length">>, 1, Headers) of
        {_, Length} ->
            try binary_to_integer(Length) > ?BODY_LIMIT
            catch _:_ -> true end;
        false -> false
    end.

await_body(Conn, Stream, Mon, Deadline, Status, Acc, Size) ->
    case remaining(Deadline, ?IDLE_TIMEOUT) of
        0 -> unavailable(Conn, Stream, Status);
        Wait -> await_body_wait(Conn, Stream, Mon, Deadline, Status, Acc, Size, Wait)
    end.

await_body_wait(Conn, Stream, Mon, Deadline, Status, Acc, Size, Wait) ->
    case gun:await(Conn, Stream, Wait, Mon) of
        {data, Fin, Data} ->
            NewSize = Size + byte_size(Data),
            case NewSize > ?BODY_LIMIT of
                true -> unavailable(Conn, Stream, Status);
                false when Fin =:= fin ->
                    {ok, {Status, {some, iolist_to_binary(lists:reverse([Data|Acc]))}}};
                false ->
                    %% Grant the next socket-delivery credit only after accounting
                    %% for the preceding chunk; no full-body receive or buffer.
                    gun:update_flow(Conn, Stream, 1),
                    NewAcc = case Data of <<>> -> Acc; _ -> [Data|Acc] end,
                    await_body(Conn, Stream, Mon, Deadline, Status, NewAcc, NewSize)
            end;
        {trailers, Trailers} ->
            case header_size(Trailers) =< ?TRAILER_LIMIT of
                true -> {ok, {Status, {some, iolist_to_binary(lists:reverse(Acc))}}};
                false -> unavailable(Conn, Stream, Status)
            end;
        %% The final HTTP status is already known: an interrupted, timed-out
        %% or unprocessable body is a body-unavailable result, not a lost code.
        _ -> unavailable(Conn, Stream, Status)
    end.

unavailable(Conn, Stream, Status) ->
    cancel(Conn, Stream),
    {ok, {Status, none}}.

cancel(Conn, Stream) -> catch gun:cancel(Conn, Stream), ok.

connection_error(timeout) -> timeout;
connection_error({down, timeout}) -> timeout;
connection_error(_) -> connection_failed.
