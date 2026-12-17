-module(pulsebeam_tls_fixture_ffi).
-include_lib("public_key/include/public_key.hrl").
-export([start/1, restore_trust/0]).

%% Generate a short-lived local test CA and leaf; trust it for this test VM
%% only. No private keys are written to disk and verification remains enabled.
start(Token) ->
    {ok, _} = application:ensure_all_started(ssl),
    Options = #{root => [{digest, sha256}, {key, {rsa, 2048, 65537}}], peer => [
        {digest, sha256}, {key, {rsa, 2048, 65537}},
        {extensions, [
            #'Extension'{extnID = ?'id-ce-keyUsage', extnValue = [digitalSignature]},
            #'Extension'{extnID = ?'id-ce-subjectAltName', extnValue = [{dNSName, "localhost"}]}
        ]}
    ]},
    Server = public_key:pkix_test_data(Options),
    CAs = proplists:get_value(cacerts, Server),
    Path = filename:join("/tmp", "pulsebeam-test-ca-" ++ integer_to_list(erlang:unique_integer([positive])) ++ ".pem"),
    ok = file:write_file(Path, public_key:pem_encode([{'Certificate', Der, not_encrypted} || Der <- CAs])),
    ok = public_key:cacerts_load(Path),
    ok = file:delete(Path),
    {ok, Listen} = ssl:listen(0, [{active, false}, binary, {ip, {127, 0, 0, 1}}, {verify, verify_none} | Server]),
    {ok, {_, Port}} = ssl:sockname(Listen),
    spawn(fun() ->
        case ssl:transport_accept(Listen, 3000) of
            {ok, Connection} ->
                case ssl:handshake(Connection, 3000) of
                    {ok, Socket} ->
                        case receive_headers(Socket, <<>>) of
                            {ok, Headers} ->
                                Expected = <<"authorization: Bearer ", Token/binary>>,
                                HeaderLines = binary:split(Headers, <<"\r\n">>, [global]),
                                Auth = lists:any(fun(Line) ->
                                    case binary:split(Line, <<":">>) of
                                        [Name, Value] ->
                                            <<(string:lowercase(Name))/binary, ": ", (string:trim(Value))/binary>> =:= Expected;
                                        _ -> false
                                    end
                                end, HeaderLines),
                                HostLine = <<"host: localhost:", (integer_to_binary(Port))/binary>>,
                                Authority = lists:any(fun(Line) -> string:lowercase(Line) =:= HostLine end, HeaderLines),
                                Status = case Auth andalso Authority of true -> "200 OK"; false -> "401 Unauthorized" end,
                                ssl:send(Socket, ["HTTP/1.1 ", Status, "\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK"]);
                            _ -> ok
                        end,
                        ssl:close(Socket);
                    _ -> ok
                end;
            _ -> ok
        end,
        ssl:close(Listen)
    end),
    {ok, Port}.

receive_headers(Socket, Buffer) ->
    case binary:match(Buffer, <<"\r\n\r\n">>) of
        nomatch -> case ssl:recv(Socket, 0, 3000) of
            {ok, More} when byte_size(Buffer) + byte_size(More) =< 8192 ->
                receive_headers(Socket, <<Buffer/binary, More/binary>>);
            _ -> error
        end;
        {Position, _} -> {ok, binary:part(Buffer, 0, Position)}
    end.

restore_trust() ->
    public_key:cacerts_clear(),
    nil.
