%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Downloads of the media files of an import, paced so the old site's
%% server does not block the importing machine.
%%
%% A server can block an IP address that downloads many files in a row (an
%% old site did on 2026-12-05: every download timed out from then on). The
%% import therefore:
%%
%% <ul>
%%   <li>waits `download_pause' milliseconds before each download;</li>
%%   <li>on a 429 or 503 waits the server's `Retry-After' (at most two
%%       minutes, 30 seconds without one) and tries once more;</li>
%%   <li>stops downloading after `max_download_failures' failures in a row
%%       (timeouts, refused connections, 5xx, 429); the next import fetches
%%       the files it skipped. 0 never stops.</li>
%% </ul>
%%
%% An answer such as a 404 is not a failure of the server: it counts as an
%% error of that file only.
%% @end

%% Copyright 2026 Dorien
%%
%% Licensed under the Apache License, Version 2.0 (the "License");
%% you may not use this file except in compliance with the License.
%% You may obtain a copy of the License at
%%
%%     http://www.apache.org/licenses/LICENSE-2.0
%%
%% Unless required by applicable law or agreed to in writing, software
%% distributed under the License is distributed on an "AS IS" BASIS,
%% WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
%% See the License for the specific language governing permissions and
%% limitations under the License.

-module(import_bolt_download).

-export([
    new/1,
    replace_url/4,
    is_stopped/1,
    is_server_failure/1,
    retry_after/1
]).

-type state() :: #{
    pause := non_neg_integer(),
    max_failures := non_neg_integer(),
    failures := non_neg_integer()
}.

-export_type([ state/0 ]).

%% Wait for a 429 or 503 without `Retry-After', and the longest wait (ms).
-define(RETRY_DEFAULT, 30000).
-define(RETRY_MAX, 120000).

%% @doc The download state of an import, from its options `download_pause'
%% and `max_download_failures'.
-spec new(Options) -> state()
    when
        Options :: map().
new(Options) ->
    #{
        pause => maps:get(download_pause, Options, 0),
        max_failures => maps:get(max_download_failures, Options, 0),
        failures => 0
    }.

%% @doc True when the import stopped downloading after too many failures in
%% a row.
-spec is_stopped(state()) -> boolean().
is_stopped(#{ max_failures := Max, failures := Failures }) ->
    Max > 0 andalso Failures >= Max.

%% @doc Download the file at the URL as the medium of the resource, after the
%% pause; `stopped' without downloading once the import stopped.
-spec replace_url(Url, Id, State, Context) -> {Result, State}
    when
        Url :: binary(),
        Id :: m_rsc:resource_id(),
        State :: state(),
        Context :: z:context(),
        Result :: {ok, m_rsc:resource_id()} | {error, term()} | stopped.
replace_url(Url, Id, State, Context) ->
    case is_stopped(State) of
        true ->
            {stopped, State};
        false ->
            Result = download(Url, Id, State, true, Context),
            {Result, count(Result, State)}
    end.

download(Url, Id, #{ pause := Pause } = State, MayRetry, Context) ->
    pause(Pause),
    Result = try
        m_media:replace_url(Url, Id, #{}, Context)
    catch
        Class:Reason -> {error, {Class, Reason}}
    end,
    case Result of
        {error, {Code, _, Hs, _, _}} when MayRetry, (Code =:= 429 orelse Code =:= 503) ->
            timer:sleep(retry_after(Hs)),
            download(Url, Id, State, false, Context);
        _ ->
            Result
    end.

pause(0) -> ok;
pause(Ms) -> timer:sleep(Ms).

count({error, Reason}, #{ failures := N } = State) ->
    case is_server_failure(Reason) of
        true -> State#{ failures => N + 1 };
        false -> State#{ failures => 0 }
    end;
count(_Result, State) ->
    State#{ failures => 0 }.

%% @doc True when a download error means the server did not answer or is
%% overloaded, false when it answered for this file (such as a 404).
-spec is_server_failure(Reason) -> boolean()
    when
        Reason :: term().
is_server_failure({Code, _FinalUrl, _Hs, _Size, _Body}) when is_integer(Code) ->
    Code >= 500 orelse Code =:= 429;
is_server_failure(Reason) ->
    not lists:member(Reason, [ download_incomplete, file_too_large, download_failed ]).

%% @doc The wait (ms) a server asks for in its `Retry-After' header, in
%% seconds; a date or no header waits 30 seconds, never more than two
%% minutes.
-spec retry_after(Headers) -> non_neg_integer()
    when
        Headers :: [ {string() | binary(), string() | binary()} ].
retry_after(Headers) ->
    Value = case [ V || {K, V} <- Headers, string:lowercase(z_convert:to_list(K)) =:= "retry-after" ] of
        [ V | _ ] -> string:trim(z_convert:to_list(V));
        [] -> ""
    end,
    case string:to_integer(Value) of
        {Seconds, ""} when Seconds >= 0 -> min(Seconds * 1000, ?RETRY_MAX);
        _ -> ?RETRY_DEFAULT
    end.
