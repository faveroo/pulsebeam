-module(pulsebeam_cli_ffi).
-export([arguments/0]).

arguments() ->
    [unicode:characters_to_binary(Arg) || Arg <- init:get_plain_arguments()].
