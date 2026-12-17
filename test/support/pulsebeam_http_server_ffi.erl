
-module(pulsebeam_http_server_ffi).

-export([start/1, start/2, start_expected/4]).

start(Status) -> start(Status, 1).

start(Status, Count) when Count > 0 ->
    case gen_tcp:listen(
        0,
        [binary, {active, false}, {ip, {127, 0, 0, 1}}]
    ) of
        {ok, Listen} ->
            {ok, Port} = inet:port(Listen),

            spawn(fun() ->
                serve(Listen, Status, Count)
            end),

            {ok, Port};

        {error, Reason} ->
            {error, atom_to_binary(Reason, utf8)}
    end.

serve(Listen, _, 0) -> gen_tcp:close(Listen);
serve(Listen, Status, Count) ->
    case gen_tcp:accept(Listen, 2000) of
        {ok, Socket} ->
            case gen_tcp:recv(Socket, 0, 2000) of
                {ok, _Request} ->
                    Reason = case Status of
                        200 -> "OK";
                        503 -> "Service Unavailable";
                        _ -> "Test Response"
                    end,

                    Response = iolist_to_binary([
                        "HTTP/1.1 ",
                        integer_to_list(Status),
                        " ",
                        Reason,
                        "\r\n",
                        "Content-Type: text/plain\r\n",
                        "Content-Length: 2\r\n",
                        "Connection: close\r\n",
                        "\r\n",
                        "OK"
                    ]),

                    _ = gen_tcp:send(Socket, Response);

                _ ->
                    ok
            end,

            gen_tcp:close(Socket),
            serve(Listen, Status, Count - 1);

        _ ->
            gen_tcp:close(Listen)
    end.

start_expected(Method, Payload, Type, Response) ->
    {ok, Listen} = gen_tcp:listen(0, [binary, {active, false}, {ip, {127, 0, 0, 1}}]),
    {ok, Port} = inet:port(Listen),
    spawn(fun() ->
        case gen_tcp:accept(Listen, 2000) of
            {ok, Socket} ->
                Result = receive_request(Socket, <<>>, byte_size(Payload)),
                Valid = case Result of
                    {Headers, Body} ->
                        binary:match(Headers, <<Method/binary, " / HTTP/">>) =:= {0, byte_size(Method) + 8}
                        andalso Body =:= Payload
                        andalso (Type =:= <<>> orelse binary:match(string:lowercase(Headers), <<"content-type: ", Type/binary>>) =/= nomatch);
                    _ -> false
                end,
                {Status, BodyOut} = case Valid of
                    true -> {"200 OK", Response};
                    false -> {"400 Bad Request", <<"fixture mismatch">>}
                end,
                gen_tcp:send(Socket, ["HTTP/1.1 ", Status, "\r\nContent-Length: ",
                    integer_to_list(byte_size(BodyOut)), "\r\nConnection: close\r\n\r\n",
                    case Method of <<"HEAD">> -> <<>>; _ -> BodyOut end]),
                gen_tcp:close(Socket);
            _ -> ok
        end,
        gen_tcp:close(Listen)
    end),
    {ok, Port}.

receive_request(Socket, Buffer, PayloadSize) ->
    case binary:split(Buffer, <<"\r\n\r\n">>) of
        [Headers, Body] when byte_size(Body) >= PayloadSize -> {Headers, Body};
        _ ->
            case gen_tcp:recv(Socket, 0, 2000) of
                {ok, More} -> receive_request(Socket, <<Buffer/binary, More/binary>>, PayloadSize);
                Error -> Error
            end
    end.
