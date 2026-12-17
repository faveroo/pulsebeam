-module(pulsebeam_bearer_ffi).
-export([decode_key/1, valid_token/1, seal/4, open/4]).

decode_key(Hex) when is_binary(Hex), byte_size(Hex) =:= 64 ->
    try binary:decode_hex(Hex) of
        Key when byte_size(Key) =:= 32 -> {ok, Key}
    catch _:_ -> {error, nil} end;
decode_key(_) -> {error, nil}.

valid_token(Token) when is_binary(Token), byte_size(Token) >= 1, byte_size(Token) =< 4096 ->
    case re:run(Token, <<"\\A[A-Za-z0-9_~.\\-+/]+=*\\z">>, [{capture, none}]) of
        match -> true;
        nomatch -> false
    end;
valid_token(_) -> false.

aad(Target, Id) -> <<"pulsebeam-bearer-v1", 0, Id/binary, 0, Target/binary>>.

seal(Key, Target, Id, Token) ->
    case valid_token(Token) of
        false -> {error, nil};
        true ->
            try
                Nonce = crypto:strong_rand_bytes(12),
                {Ciphertext, Tag} = crypto:crypto_one_time_aead(
                    aes_256_gcm, Key, Nonce, Token, aad(Target, Id), 16, true),
                Encoded = base64:encode(<<Nonce/binary, Tag/binary, Ciphertext/binary>>),
                {ok, <<"v1:", Encoded/binary>>}
            catch _:_ -> {error, nil} end
    end.

open(Key, Target, Id, <<"v1:", Encoded/binary>>) when byte_size(Encoded) =< 5500 ->
    try
        <<Nonce:12/binary, Tag:16/binary, Ciphertext/binary>> = base64:decode(Encoded),
        case crypto:crypto_one_time_aead(aes_256_gcm, Key, Nonce, Ciphertext, aad(Target, Id), Tag, false) of
            Plaintext when is_binary(Plaintext) ->
                case valid_token(Plaintext) of
                    true -> {ok, Plaintext};
                    false -> {error, nil}
                end;
            _ -> {error, nil}
        end
    catch _:_ -> {error, nil} end;
open(_, _, _, _) -> {error, nil}.
