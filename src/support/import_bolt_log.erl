%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Log of the admin imports: when each started and finished, and how.
%% The last runs are kept in the config `mod_import_bolt.import_log'; every
%% change is published on `model/import_bolt/event/import_log' so the admin
%% panel updates.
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

-module(import_bolt_log).

-export([
    started/3,
    finished/3,
    list/1
]).

-define(MAX_RUNS, 10).
-define(TOPIC, <<"model/import_bolt/event/import_log">>).

-type status() :: running | done | error | interrupted.
-type run() :: #{
    started := calendar:datetime(),
    finished := calendar:datetime() | undefined,
    status := status(),
    filename := binary(),
    user_id := m_rsc:resource_id() | undefined,
    text := binary() | undefined
}.

-export_type([ run/0, status/0 ]).

%% @doc Log the start of an import.
-spec started(Filename, UserId, Context) -> ok
    when
        Filename :: binary() | string() | undefined,
        UserId :: m_rsc:resource_id() | undefined,
        Context :: z:context().
started(Filename, UserId, Context) ->
    Run = #{
        started => calendar:universal_time(),
        finished => undefined,
        status => running,
        filename => z_convert:to_binary(Filename),
        user_id => UserId,
        text => undefined
    },
    save([ Run | stored(Context) ], Context).

%% @doc Log the end of the running import, with its result text.
-spec finished(Status, Text, Context) -> ok
    when
        Status :: done | error,
        Text :: binary(),
        Context :: z:context().
finished(Status, Text, Context) ->
    Runs = case stored(Context) of
        [ #{ status := running } = Run | Rest ] ->
            [ Run#{ finished => calendar:universal_time(), status => Status, text => Text } | Rest ];
        Other ->
            Other
    end,
    save(Runs, Context).

%% @doc The last imports, newest first. A run still marked as running while no
%% import is running was stopped by a restart.
-spec list(Context) -> [ run() ]
    when
        Context :: z:context().
list(Context) ->
    IsRunning = mod_import_bolt:is_import_running(Context),
    [ interrupted(Run, IsRunning) || Run <- stored(Context) ].

interrupted(#{ status := running } = Run, false) -> Run#{ status => interrupted };
interrupted(Run, _IsRunning) -> Run.

stored(Context) ->
    case m_config:get_prop(mod_import_bolt, import_log, runs, Context) of
        Runs when is_list(Runs) -> Runs;
        _ -> []
    end.

save(Runs, Context) ->
    _ = m_config:set_prop(mod_import_bolt, import_log, runs, lists:sublist(Runs, ?MAX_RUNS), Context),
    _ = z_mqtt:publish(?TOPIC, #{}, z_acl:sudo(Context)),
    ok.
