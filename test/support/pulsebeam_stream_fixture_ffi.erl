-module(pulsebeam_stream_fixture_ffi).
-export([start/4, sent/1, owner_death/0]).

%% Send deliberate bounded synthetic response data, then report how many body
%% bytes the fixture could send before Pulsebeam closed the connection.
start(Mode, Status, Total, Delay) ->
    {ok, Listen} = gen_tcp:listen(0, [binary, {active, false}, {ip, {127, 0, 0, 1}},
        {sndbuf, 8192}, {send_timeout, 1000}, {send_timeout_close, true}]),
    {ok, Port} = inet:port(Listen),
    Id = erlang:unique_integer([positive]),
    Caller = self(),
    spawn(fun() ->
        Count = case gen_tcp:accept(Listen, 5000) of
            {ok, Socket} ->
                N = case gen_tcp:recv(Socket, 0, 2000) of
                    {ok, _} -> reply(Socket, Mode, Status, Total, Delay);
                    _ -> 0
                end,
                gen_tcp:close(Socket),
                N;
            _ -> 0
        end,
        gen_tcp:close(Listen),
        Caller ! {pulsebeam_stream_sent, Id, Count}
    end),
    {ok, {Port, Id}}.

sent(Id) ->
    receive {pulsebeam_stream_sent, Id, Count} -> {ok, Count}
    after 6000 -> {error, nil}
    end.

status_line(Status) -> ["HTTP/1.1 ", integer_to_binary(Status), " Fixture\r\n"].

reply(Socket, <<"redirect">>, Status, _, _) ->
    gen_tcp:send(Socket, [status_line(Status), "Content-Length: 0\r\nLocation: /do-not-follow\r\nConnection: close\r\n\r\n"]),
    0;
reply(Socket, <<"slow_header">>, Status, _, Delay) ->
    timer:sleep(Delay),
    gen_tcp:send(Socket, [status_line(Status), "Content-Length: 0\r\nConnection: close\r\n\r\n"]),
    0;
reply(Socket, <<"oversized_header">>, Status, Total, Delay) ->
    gen_tcp:send(Socket, [status_line(Status), "X-Large: "]),
    send_chunks(Socket, <<"raw">>, Total, Delay, 0);
reply(Socket, <<"chunked">>, Status, Total, Delay) ->
    gen_tcp:send(Socket, [status_line(Status), "Transfer-Encoding: chunked\r\nConnection: close\r\n\r\n"]),
    N = send_chunks(Socket, <<"chunked">>, Total, Delay, 0),
    case N =:= Total of
        true -> gen_tcp:send(Socket, "0\r\nX-Fixture: ok\r\n\r\n");
        false -> ok
    end,
    N;
reply(Socket, <<"head">>, Status, Total, _) ->
    gen_tcp:send(Socket, [status_line(Status), "Content-Length: ", integer_to_binary(Total), "\r\nConnection: close\r\n\r\n"]),
    0;
reply(Socket, <<"fixed">>, Status, Total, Delay) ->
    gen_tcp:send(Socket, [status_line(Status), "Content-Length: ", integer_to_binary(Total), "\r\nConnection: close\r\n\r\n"]),
    send_chunks(Socket, <<"raw">>, Total, Delay, 0).

send_chunks(_, _, Total, _, Total) -> Total;
send_chunks(Socket, Mode, Total, Delay, Count) ->
    timer:sleep(Delay),
    N = min(4096, Total - Count),
    Data = binary:copy(<<"x">>, N),
    Packet = case Mode of
        <<"chunked">> -> [integer_to_binary(N, 16), "\r\n", Data, "\r\n"];
        _ -> Data
    end,
    case gen_tcp:send(Socket, Packet) of
        ok -> send_chunks(Socket, Mode, Total, Delay, Count+N);
        _ -> Count
    end.

%% The fixture controls the client caller, not Gun's internal worker. Once a
%% request has reached the socket and a partial body is sent, kill only the
%% outer caller (as the monitoring controller may do on retirement).
owner_death() ->
    {ok, Listen} = gen_tcp:listen(0, [binary, {active, false}, {ip, {127, 0, 0, 1}}]),
    {ok, Port} = inet:port(Listen),
    {Caller, Mon} = spawn_monitor(fun() ->
        pulsebeam_bounded_http_ffi:send(none, <<"127.0.0.1">>, Port, false,
            <<"GET">>, <<"/">>, {[], <<>>})
    end),
    Result = case gen_tcp:accept(Listen, 2000) of
        {ok, Socket} ->
            Outcome = case gen_tcp:recv(Socket, 0, 2000) of
                {ok, _} ->
                    gen_tcp:send(Socket, <<"HTTP/1.1 200 OK\r\nContent-Length: 65536\r\nConnection: close\r\n\r\nx">>),
                    timer:sleep(40),
                    Start = erlang:monotonic_time(millisecond),
                    exit(Caller, kill),
                    case gen_tcp:recv(Socket, 0, 1500) of
                        {error, closed} -> {ok, erlang:monotonic_time(millisecond) - Start};
                        {error, econnreset} -> {ok, erlang:monotonic_time(millisecond) - Start};
                        _ -> {error, nil}
                    end;
                _ -> {error, nil}
            end,
            gen_tcp:close(Socket),
            Outcome;
        _ -> {error, nil}
    end,
    gen_tcp:close(Listen),
    exit(Caller, kill),
    receive {'DOWN', Mon, process, Caller, _} -> ok after 1000 -> erlang:demonitor(Mon, [flush]) end,
    Result.
