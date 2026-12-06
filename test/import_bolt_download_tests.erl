%% @doc Tests of the pacing of media downloads.
-module(import_bolt_download_tests).

-include_lib("eunit/include/eunit.hrl").

new_test() ->
    ?assertEqual(#{ pause => 1000, max_failures => 5, failures => 0 },
                 import_bolt_download:new(#{ download_pause => 1000, max_download_failures => 5 })),
    ?assertEqual(#{ pause => 0, max_failures => 0, failures => 0 },
                 import_bolt_download:new(#{})).

is_stopped_test() ->
    ?assert(import_bolt_download:is_stopped(#{ pause => 0, max_failures => 5, failures => 5 })),
    ?assertNot(import_bolt_download:is_stopped(#{ pause => 0, max_failures => 5, failures => 4 })),
    ?assertNot(import_bolt_download:is_stopped(#{ pause => 0, max_failures => 0, failures => 100 })).

is_server_failure_test() ->
    Http = fun(Code) -> {Code, "https://example.com/files/a.jpg", [], 0, <<>>} end,
    ?assert(import_bolt_download:is_server_failure(timeout)),
    ?assert(import_bolt_download:is_server_failure({failed_connect, []})),
    ?assert(import_bolt_download:is_server_failure(Http(503))),
    ?assert(import_bolt_download:is_server_failure(Http(429))),
    ?assertNot(import_bolt_download:is_server_failure(Http(404))),
    ?assertNot(import_bolt_download:is_server_failure(file_too_large)).

retry_after_test() ->
    ?assertEqual(10000, import_bolt_download:retry_after([ {"retry-after", "10"} ])),
    ?assertEqual(120000, import_bolt_download:retry_after([ {<<"Retry-After">>, <<"3600">>} ])),
    ?assertEqual(30000, import_bolt_download:retry_after([ {"retry-after", "Wed, 21 Oct 2026 07:28:00 GMT"} ])),
    ?assertEqual(30000, import_bolt_download:retry_after([])).
