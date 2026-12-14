-module(pulsebeam_triage_ffi).
-export([arguments/0]).

arguments() ->
    [unicode:characters_to_binary(Arg) || Arg <- init:get_plain_arguments()].
