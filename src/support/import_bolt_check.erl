%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Checks for a Bolt migration, run from `bin/zotonic shell'. They only
%% read, and do not check access: use them as administrator on a development
%% or test site.
%%
%% <ul>
%%   <li>`snapshot/1' and `changed/2': which resources a (second) import
%%       changed. A second import of the same dump must change nothing.</li>
%%   <li>`page_paths/1' and `write_page_paths/2': the page path of every
%%       imported page in each of its languages, for
%%       `scripts/check-pages.sh'.</li>
%%   <li>`media_report/1': imported items without image per category,
%%       images that still have a GPS position, media resources without
%%       file.</li>
%% </ul>
%%
%% Imported resources are the resources with `import_bolt_hashes': created
%% or updated by the import.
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

-module(import_bolt_check).

-export([
    snapshot/1,
    changed/2,
    imported/1,
    page_paths/1,
    write_page_paths/2,
    media_report/1
]).

-type snapshot() :: #{ m_rsc:resource_id() => integer() }.
-export_type([ snapshot/0 ]).

%% @doc The version of every resource, to compare with `changed/2'.
-spec snapshot(Context) -> snapshot()
    when
        Context :: z:context().
snapshot(Context) ->
    maps:from_list(z_db:q("select id, version from rsc", Context)).

%% @doc The resources that are new or have another version than in the
%% snapshot.
-spec changed(Snapshot, Context) -> [ m_rsc:resource_id() ]
    when
        Snapshot :: snapshot(),
        Context :: z:context().
changed(Snapshot, Context) ->
    lists:sort([ Id || {Id, V} <- maps:to_list(snapshot(Context)), maps:get(Id, Snapshot, new) =/= V ]).

%% @doc The resources the import created or updated.
-spec imported(Context) -> [ m_rsc:resource_id() ]
    when
        Context :: z:context().
imported(Context) ->
    [ Id || {Id} <- z_db:q("select id from rsc order by id", Context),
            m_rsc:p_no_acl(Id, <<"import_bolt_hashes">>, Context) =/= undefined ].

%% @doc The page paths of the imported pages that anonymous visitors can
%% see, in each language of the page. Media are left out.
-spec page_paths(Context) -> [ binary() ]
    when
        Context :: z:context().
page_paths(Context) ->
    Anon = z_acl:anondo(Context),
    Default = z_language:default_language(Context),
    lists:usort(lists:flatmap(
        fun(Id) ->
            case m_rsc:is_visible(Id, Anon) andalso not m_rsc:is_a(Id, media, Context) of
                true ->
                    Langs = case m_rsc:p_no_acl(Id, <<"language">>, Context) of
                        [ _ | _ ] = L -> L;
                        _ -> [ Default ]
                    end,
                    [ P || Lang <- Langs,
                           P <- [ m_rsc:p(Id, <<"page_url">>, z_context:set_language(Lang, Anon)) ],
                           is_binary(P) ];
                false ->
                    []
            end
        end,
        imported(Context))).

%% @doc Write `page_paths/1' to a file, one path per line.
-spec write_page_paths(Filename, Context) -> {ok, Count} | {error, file:posix()}
    when
        Filename :: file:filename_all(),
        Context :: z:context(),
        Count :: non_neg_integer().
write_page_paths(Filename, Context) ->
    Paths = page_paths(Context),
    case file:write_file(Filename, [ [ P, $\n ] || P <- Paths ]) of
        ok -> {ok, length(Paths)};
        {error, _} = Error -> Error
    end.

%% @doc Media checks of the imported content:
%% <ul>
%%   <li>`without_depiction': per category, the imported items (not media)
%%       without `depiction' edge</li>
%%   <li>`with_location': images that have a GPS position</li>
%%   <li>`without_file': imported media resources without medium</li>
%% </ul>
-spec media_report(Context) -> map()
    when
        Context :: z:context().
media_report(Context) ->
    Ids = imported(Context),
    {Media, Items} = lists:partition(fun(Id) -> m_rsc:is_a(Id, media, Context) end, Ids),
    Depiction = m_rsc:rid(depiction, Context),
    Without = [
        {category(Id, Context), Id}
        || Id <- Items, m_edge:objects(Id, Depiction, Context) =:= []
    ],
    #{
        without_depiction => group(Without),
        with_location => [
            Id || Id <- Media,
                  m_rsc:p_no_acl(Id, <<"location_lat">>, Context) =/= undefined
                  orelse m_rsc:p_no_acl(Id, <<"location_lng">>, Context) =/= undefined
        ],
        without_file => [ Id || Id <- Media, m_media:get(Id, Context) =:= undefined ]
    }.

category(Id, Context) ->
    case m_rsc:is_a(Id, Context) of
        [ _ | _ ] = Cats -> lists:last(Cats);
        _ -> undefined
    end.

group(Pairs) ->
    lists:foldl(
        fun({K, V}, Acc) -> maps:update_with(K, fun(L) -> L ++ [ V ] end, [ V ], Acc) end,
        #{},
        Pairs).
