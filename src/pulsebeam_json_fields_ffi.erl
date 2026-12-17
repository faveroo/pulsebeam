-module(pulsebeam_json_fields_ffi).
-export([valid_expectation/1, match_fields/2]).

valid_expectation(Expected) when byte_size(Expected) =< 1024 ->
    case parse(Expected) of
        {ok, Value} when is_map(Value) -> true;
        _ -> false
    end;
valid_expectation(_) -> false.

match_fields(Expected, Actual) when byte_size(Expected) =< 1024, byte_size(Actual) =< 65536 ->
    case {parse(Expected), parse(Actual)} of
        {{ok, Required}, {ok, Value}} when is_map(Required) ->
            case matches(Required, Value) of
                true -> matched;
                false -> mismatch
            end;
        {{ok, Required}, error} when is_map(Required) ->
            invalid_json;
        {{ok, Required}, unavailable} when is_map(Required) ->
            unavailable;
        _ -> unavailable
    end;
match_fields(_, _) -> unavailable.

%% The OTP JSON decoder is the only parser. Exact numeric canonicalization
%% avoids silently equating different decimal values due to float rounding.
%% No exponent expansion is performed (even very large exponents stay compact).
parse(Input) ->
    case bounded_depth(Input, 0, outside) of
        false -> unavailable;
        true -> parse_bounded(Input)
    end.

%% Depth preflight is linear in input length and understands JSON quoting and
%% escaped characters. Syntax validation remains solely in the OTP decoder.
bounded_depth(<<>>, _, _) -> true;
bounded_depth(<<_, Rest/binary>>, D, escaped) -> bounded_depth(Rest, D, inside);
bounded_depth(<<$\\, Rest/binary>>, D, inside) -> bounded_depth(Rest, D, escaped);
bounded_depth(<<$", Rest/binary>>, D, inside) -> bounded_depth(Rest, D, outside);
bounded_depth(<<_, Rest/binary>>, D, inside) -> bounded_depth(Rest, D, inside);
bounded_depth(<<$", Rest/binary>>, D, outside) -> bounded_depth(Rest, D, inside);
bounded_depth(<<Byte, Rest/binary>>, D, outside) when Byte =:= ${; Byte =:= $[ ->
    D < 64 andalso bounded_depth(Rest, D + 1, outside);
bounded_depth(<<Byte, Rest/binary>>, D, outside) when Byte =:= $}; Byte =:= $] ->
    bounded_depth(Rest, max(0, D - 1), outside);
bounded_depth(<<_, Rest/binary>>, D, outside) -> bounded_depth(Rest, D, outside).

parse_bounded(Input) ->
    try json:decode(Input, ok, #{
        object_start => fun(_) -> #{} end,
        object_push => fun put_unique/3,
        object_finish => fun(Map, Acc) -> {Map, Acc} end,
        integer => fun number/1,
        float => fun number/1
    }) of
        {Value, ok, Rest} ->
            case whitespace_only(Rest) of
                true -> {ok, Value};
                false -> error
            end
    catch
        _:_ -> error
    end.

put_unique(Key, Value, Fields) ->
    case maps:is_key(Key, Fields) of
        true -> throw(duplicate_key);
        false -> Fields#{Key => Value}
    end.

whitespace_only(<<>>) -> true;
whitespace_only(<<Byte, Rest/binary>>) when Byte =:= 32; Byte =:= 9; Byte =:= 10; Byte =:= 13 ->
    whitespace_only(Rest);
whitespace_only(_) -> false.

number(Token) ->
    {Sign, Unsigned} = case Token of
        <<$-, Rest/binary>> -> {negative, Rest};
        _ -> {positive, Token}
    end,
    {Mantissa, Exponent} = case binary:split(Unsigned, [<<"e">>, <<"E">>]) of
        [M] -> {M, 0};
        [M, E] -> {M, binary_to_integer(E)}
    end,
    {Digits, FractionLength} = case binary:split(Mantissa, <<".">>) of
        [Whole] -> {Whole, 0};
        [Whole, Fraction] -> {<<Whole/binary, Fraction/binary>>, byte_size(Fraction)}
    end,
    Significant = string:trim(Digits, leading, "0"),
    case Significant of
        <<>> -> {number, positive, <<"0">>, 0};
        _ ->
            Trimmed = string:trim(Significant, trailing, "0"),
            Removed = byte_size(Significant) - byte_size(Trimmed),
            {number, Sign, Trimmed, Exponent - FractionLength + Removed}
    end.

matches(Expected, Actual) when is_map(Expected), is_map(Actual) ->
    maps:fold(fun(Key, Value, Acc) ->
        Acc andalso case maps:find(Key, Actual) of
            {ok, Other} -> matches(Value, Other);
            error -> false
        end
    end, true, Expected);
%% Includes arrays: recursively exact structural values, including map keys,
%% array lengths and order, with JSON numbers canonicalized before comparison.
matches(Expected, Actual) -> Expected =:= Actual.
