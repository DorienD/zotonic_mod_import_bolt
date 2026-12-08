%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Import a Bolt CMS 3, 4 or 5 dump into Zotonic.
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

-module(m_import_bolt).
-moduledoc(#{
    zotonic_keywords => [
        "reference", "integrator", "model", "import_and_migration", "import"
    ]
}).
-moduledoc("
Import a Bolt CMS 3, 4 or 5 dump into Zotonic (see `mod_import_bolt`). The
only template path is `m.import_bolt.import_log`: the last ten admin imports,
newest first, with `started`, `finished`, `status` (`running`, `done`,
`error` or `interrupted`), `filename`, `user_id` and the result `text`. It
is for users who may use `mod_import_bolt`; changes are published on
`model/import_bolt/event/import_log`. Use the Erlang functions from server
code or `bin/zotonic shell`.

## Importing

```erlang
{ok, Report} = m_import_bolt:import(\"/path/to/bolt.sql\",
                                    #{ timezone => <<\"Europe/Amsterdam\">> },
                                    z_acl:sudo(z:c(mysite))).
```

`import/3` checks that the user may use `mod_import_bolt` and returns
`{error, eacces}` otherwise; it then saves as superuser. A dump that cannot
be read gives `{error, {parse_error, Reason, {offset, N}}}`, a file without
Bolt content items `{error, no_content}`. See
`import_bolt_map:options/1` for the options.

The report counts what happened: `created`, `updated` (names),
`unchanged`, `skipped_deleted` (names), `skipped_other_module` (names),
`skipped_error` (names), `edges_added` and `media` (`fetched`,
`unchanged`, `failed`, `skipped_deleted`, `skipped_other_module`, and
`not_fetched`: files not downloaded after too many failures in a row).

`datamodel/3` builds the mapped content as a `#datamodel{}` with a report,
from data read with `mod_import_bolt:read/1`. It changes nothing and checks
no permissions: use it to check a mapping.

## How it saves

- New items are created, named and marked as installed by
  `mod_import_bolt`. Imported resources are not protected.
- Running the import again updates what changed in Bolt and adds new items.
- A property an editor changed in Zotonic is kept. For each imported
  property the import remembers a hash of the value as saved in the database
  (`import_bolt_hashes`); a property is only overwritten while its value
  still has that hash.
- Items that an editor deleted in Zotonic are not imported again, unless the
  option `reimport_deleted` is set.
- Existing resources that another module installed are only updated when the
  site mapping asks for it (`update_existing`). The first import then sets
  all mapped properties.
- Edges are added, never removed.
- Media (images from Bolt's `files` folder, YouTube and Vimeo videos) become
  media resources linked from the item. A file is downloaded when the
  resource has no medium yet or Bolt's source changed (`import_bolt_source`).
  A download that is not an image is removed. The GPS position of photos is
  removed, unless the option `keep_image_location` is set.
- The old Bolt paths of items and taxonomy terms are saved in
  `alternative_uris`; `mod_alternative_uris` redirects them (301) to the new
  page. See `import_bolt_map:paths/2`.

`z_datamodel:manage/3` is not used to save: it stores its own record of the
installed values escaped once more than the database values, so texts with
`&` or an apostrophe would count as changed by an editor and never be updated
again.
").

-behaviour(zotonic_model).

-export([
    m_get/3,
    import/3,
    datamodel/3
]).

-include_lib("zotonic_core/include/zotonic.hrl").
-include("../../include/mod_import_bolt.hrl").

-define(MODULE_NAME, mod_import_bolt).
-define(HASHES, <<"import_bolt_hashes">>).
-define(SOURCE, <<"import_bolt_source">>).

%% @doc The log of the admin imports, for users who may use mod_import_bolt.
-spec m_get(Path, Msg, Context) -> {ok, {Runs, Rest}} | {error, Reason}
    when
        Path :: list(),
        Msg :: zotonic_model:opt_msg(),
        Context :: z:context(),
        Runs :: [ import_bolt_log:run() ],
        Rest :: list(),
        Reason :: eacces | unknown_path.
m_get([ <<"import_log">> | Rest ], _Msg, Context) ->
    case z_acl:is_allowed(use, ?MODULE_NAME, Context) of
        true -> {ok, {import_bolt_log:list(Context), Rest}};
        false -> {error, eacces}
    end;
m_get(_Path, _Msg, _Context) ->
    {error, unknown_path}.

%% @doc Import a Bolt dump file. Only for users who may use mod_import_bolt
%% (administrators). See `import_bolt_map:options/1' for the options.
-spec import(Filename, Options, Context) -> {ok, Report} | {error, Reason}
    when
        Filename :: file:filename_all(),
        Options :: map(),
        Context :: z:context(),
        Report :: map(),
        Reason :: eacces | no_content | term().
import(Filename, Options, Context) ->
    case z_acl:is_allowed(use, ?MODULE_NAME, Context) of
        true ->
            Opts = import_bolt_map:options(Options),
            ReadOpts = (maps:with([ prefix ], Opts))#{ locale => maps:get(default_locale, Opts) },
            case mod_import_bolt:read(Filename, ReadOpts) of
                {ok, #{ content := [] }} -> {error, no_content};
                {ok, Data} -> import_data(Data, Opts, Context);
                {error, _} = Error -> Error
            end;
        false ->
            {error, eacces}
    end.

import_data(Data, Opts, Context) ->
    ContextSudo = z_acl:sudo(Context),
    case z_module_manager:active(mod_alternative_uris, ContextSudo) of
        true ->
            ok;
        false ->
            ?LOG_WARNING(#{
                in => zotonic_mod_import_bolt,
                text => <<"mod_alternative_uris is not enabled: old Bolt paths are saved but not redirected">>,
                result => warning
            })
    end,
    {#datamodel{ resources = Rscs, edges = Edges, media = Media }, Report} = datamodel(Data, Opts, ContextSudo),
    {Keep, Deleted} = case maps:get(reimport_deleted, Opts) of
        true -> {Rscs, []};
        false -> lists:partition(fun({Name, _, _}) -> not is_deleted(Name, ContextSudo) end, Rscs)
    end,
    UpdateNames = maps:get(update_existing, Report),
    Results = [
        {Name, save(Name, Cat, Props, lists:member(Name, UpdateNames), ContextSudo)}
        || {Name, Cat, Props} <- Keep
    ],
    MediaResults = import_media(Media, Opts, ContextSudo),
    EdgesAdded = length([ E || E <- Edges, add_edge(E, ContextSudo) =:= added ]),
    Names = fun(R) -> [ N || {N, R1} <- Results, R1 =:= R ] end,
    Result = Report#{
        resources => length(Keep),
        created => length(Names(created)),
        updated => Names(updated),
        unchanged => length(Names(unchanged)),
        skipped_other_module => Names(other_module),
        skipped_error => Names(error),
        skipped_deleted => [ N || {N, _, _} <- Deleted ],
        edges_added => EdgesAdded,
        media => MediaResults
    },
    ?LOG_INFO(#{
        in => zotonic_mod_import_bolt,
        text => <<"Bolt import done">>,
        result => ok,
        resources => length(Keep),
        created => maps:get(created, Result),
        updated => length(maps:get(updated, Result)),
        skipped_deleted => length(Deleted),
        edges_added => EdgesAdded
    }),
    {ok, Result}.

%% @doc Build the datamodel for the Bolt content, after the site mapping.
%% Returns the datamodel and counts of what was mapped. Does not change
%% anything; useful to check a mapping from the shell.
-spec datamodel(Data, Options, Context) -> {#datamodel{}, map()}
    when
        Data :: import_bolt_content:data(),
        Options :: import_bolt_map:options(),
        Context :: z:context().
datamodel(#{ content := Content, taxonomies := Taxonomies }, Opts, Context) ->
    Items = lists:filtermap(fun(C) -> content_resource(C, Opts, Context) end, Content),
    Terms = lists:filtermap(fun(T) -> taxonomy_resource(T, Opts, Context) end, Taxonomies),
    Names = maps:from_list(
        [ {Key, Name} || {#{ key := Key }, #{ name := Name }} <- Items ]
        ++ [ {{taxonomy, Id}, Name} || {#{ id := Id }, #{ name := Name }} <- Terms ]),
    TermRscs = term_resources(Terms, Opts),
    Mapped = [ content_props(C, R, Names, Opts, Context) || {C, R} <- Items ],
    ContentRscs = [ {Name, Cat, Props} || {Name, Cat, Props, _Edges, _Media} <- Mapped ],
    Media = unique_media([ M || {_, _, _, _, Ms} <- Mapped, M <- Ms ]),
    Edges = [ {Name, Pred, Object} || {Name, _, _, Es, _} <- Mapped, {Pred, Object} <- Es ]
        ++ [ {Name, Pred, MName} || {Name, _, _, _, Ms} <- Mapped, #{ name := MName, predicate := Pred } <- Ms ],
    Datamodel = #datamodel{
        resources = TermRscs ++ ContentRscs,
        media = Media,
        edges = Edges
    },
    Report = #{
        update_existing => lists:usort([ Name || {_, #{ name := Name, update_existing := true }} <- Items ++ Terms ]),
        content => length(Content),
        content_mapped => length(Items),
        content_skipped => length(Content) - length(Items),
        taxonomies_mapped => length(Terms),
        media_mapped => length(Media),
        edges => length(Edges)
    },
    {Datamodel, Report}.


%% Mapping, with the site's observers

content_resource(Content, Opts, Context) ->
    case z_notifier:first(#import_bolt_resource{ content = Content, options = Opts }, Context) of
        {ok, #{ name := Name, category := _ } = R} when is_binary(Name) ->
            {true, {Content, R}};
        skip ->
            false;
        undefined ->
            {true, {Content, import_bolt_map:resource(Content, Opts)}}
    end.

%% A term mapped to a name without category links to an existing resource
%% and is not managed by the import.
taxonomy_resource(Taxonomy, Opts, Context) ->
    case z_notifier:first(#import_bolt_taxonomy{ taxonomy = Taxonomy, options = Opts }, Context) of
        {ok, #{ name := Name } = R} when is_binary(Name) ->
            {true, {Taxonomy, R}};
        skip ->
            false;
        undefined ->
            {true, {Taxonomy, import_bolt_map:taxonomy_resource(Taxonomy, Opts)}}
    end.

%% Several Bolt terms can map to one resource, for example a misspelt and a
%% corrected slug; their old paths are combined. A term with a category is a
%% resource of the import. A term linked to an existing resource only sets
%% the old paths of that resource, and only with `update_existing'.
term_resources(Terms, Opts) ->
    Grouped = lists:foldl(
        fun({T, #{ name := Name } = R}, Acc) ->
            maps:update_with(Name, fun({R0, Ts}) -> {R0, [ T | Ts ]} end, {R, [ T ]}, Acc)
        end,
        #{},
        Terms),
    lists:filtermap(
        fun({Name, {R, Ts0}}) ->
            [ T | _ ] = Ts = lists:reverse(Ts0),
            Paths = lists:flatmap(fun(T1) -> import_bolt_map:taxonomy_paths(T1, Opts) end, Ts),
            Uris = import_bolt_map:alternative_uris(Paths),
            case R of
                #{ category := Cat } ->
                    Props = import_bolt_map:taxonomy_props(T, Opts),
                    {true, {Name, Cat, with_uris(Uris, Props)}};
                #{ update_existing := true } when Uris =/= undefined ->
                    {true, {Name, undefined, #{ <<"alternative_uris">> => Uris }}};
                _ ->
                    false
            end
        end,
        lists:sort(maps:to_list(Grouped))).

with_uris(undefined, Props) -> Props;
with_uris(Uris, Props) -> Props#{ <<"alternative_uris">> => Uris }.

content_props(Content, #{ name := Name, category := Cat }, Names, Opts, Context) ->
    Props0 = import_bolt_map:props(Content, Opts),
    Acc0 = #{
        props => Props0,
        edges => import_bolt_map:edges(Content, Names, Opts),
        media => import_bolt_map:media(Content, maps:get(<<"title">>, Props0, Name), Opts)
    },
    Notification = #import_bolt_props{
        content = Content,
        name = Name,
        category = Cat,
        names = Names,
        options = Opts
    },
    #{ props := Props, edges := Edges } = Acc = z_notifier:foldl(Notification, Acc0, Context),
    {Props1, Linked} = import_bolt_files:links(Props, Opts),
    {Name, Cat, Props1, Edges, maps:get(media, Acc, []) ++ Linked}.

%% Media shared by several items are imported once.
unique_media(Media) ->
    {_, Unique} = lists:foldl(
        fun(#{ name := N } = M, {Seen, Acc}) ->
            case maps:is_key(N, Seen) of
                true -> {Seen, Acc};
                false -> {Seen#{ N => true }, [ M | Acc ]}
            end
        end,
        {#{}, []},
        Media),
    lists:reverse(Unique).


%% Saving
%%
%% Everything below runs after the ACL check in import/3, with a sudo
%% context; the *_no_acl reads are safe there.

%% Create or update one resource. Returns created, updated, unchanged,
%% other_module (installed by another module, not asked to update) or error.
save(Name, Cat, Props, IsUpdateExisting, Context) ->
    case m_rsc:rid(Name, Context) of
        undefined when Cat =:= undefined ->
            % A taxonomy term linked to an existing resource that is missing.
            ?LOG_WARNING(#{
                in => zotonic_mod_import_bolt,
                text => <<"Bolt import skipped resource, linked resource does not exist">>,
                result => error,
                reason => enoent,
                name => Name
            }),
            error;
        undefined ->
            create(Name, Cat, Props, Context);
        Id ->
            IsOurs = m_rsc:p_no_acl(Id, <<"installed_by">>, Context) =:= atom_to_binary(?MODULE_NAME),
            case IsOurs orelse IsUpdateExisting of
                true -> update(Id, Props, Context);
                false -> other_module
            end
    end.

create(Name, Cat, Props, Context) ->
    case m_category:name_to_id(Cat, Context) of
        {ok, CatId} ->
            Insert = maps:merge(
                #{
                    <<"is_published">> => true,
                    <<"is_protected">> => false,
                    <<"is_dependent">> => false
                },
                Props#{
                    <<"name">> => Name,
                    <<"category_id">> => CatId,
                    <<"installed_by">> => atom_to_binary(?MODULE_NAME)
                }),
            case m_rsc_update:update(insert_rsc, Insert, [ {is_import, true} ], Context) of
                {ok, Id} ->
                    ok = store_hashes(Id, undefined, maps:keys(Props), Context),
                    created;
                {error, Reason} ->
                    ?LOG_ERROR(#{
                        in => zotonic_mod_import_bolt,
                        text => <<"Bolt import could not create resource">>,
                        result => error,
                        reason => Reason,
                        name => Name
                    }),
                    error
            end;
        {error, _} ->
            ?LOG_WARNING(#{
                in => zotonic_mod_import_bolt,
                text => <<"Bolt import skipped resource, category does not exist">>,
                result => error,
                reason => unknown_category,
                name => Name,
                category => Cat
            }),
            error
    end.

%% Update an existing resource. A property is set when the resource has no
%% hashes yet (first import), or when its value still has the hash of the
%% previous import (the editor did not change it).
update(Id, Props, Context) ->
    Hashes = case m_rsc:p_no_acl(Id, ?HASHES, Context) of
        #{} = H -> H;
        _ -> undefined
    end,
    Update = maps:filter(
        fun(K, _V) -> is_import_value(Hashes, K, m_rsc:p_no_acl(Id, K, Context)) end,
        Props),
    Before = m_rsc:p_no_acl(Id, <<"version">>, Context),
    case m_rsc_update:update(Id, Update, [ {is_import, true} ], Context) of
        {ok, Id} ->
            ok = store_hashes(Id, Hashes, maps:keys(Update), Context),
            case m_rsc:p_no_acl(Id, <<"version">>, Context) of
                Before -> unchanged;
                _ -> updated
            end;
        {error, Reason} ->
            ?LOG_ERROR(#{
                in => zotonic_mod_import_bolt,
                text => <<"Bolt import could not update resource">>,
                result => error,
                reason => Reason,
                rsc_id => Id
            }),
            error
    end.

%% Remember the hashes of the saved values, as read back from the database.
store_hashes(Id, Hashes, Keys, Context) ->
    Old = case Hashes of undefined -> #{}; _ -> Hashes end,
    New = maps:merge(Old, maps:from_list([ {K, hash(m_rsc:p_no_acl(Id, K, Context))} || K <- Keys ])),
    case New =:= Hashes of
        true ->
            ok;
        false ->
            {ok, Id} = m_rsc_update:update(Id, #{ ?HASHES => New }, [ {is_import, true} ], Context),
            ok
    end.

%% Media

%% Files are downloaded with a pause, and no longer after too many failures
%% in a row (see `import_bolt_download'); the files not downloaded are
%% reported as `not_fetched' and fetched by the next import.
import_media(Media, Opts, Context) ->
    {Results, Download} = lists:mapfoldl(
        fun(#{ name := Name } = M, Download) ->
            {Result, Download1} = import_medium(M, Opts, Download, Context),
            {{Name, Result}, Download1}
        end,
        import_bolt_download:new(Opts),
        Media),
    case import_bolt_download:is_stopped(Download) of
        true ->
            ?LOG_ERROR(#{
                in => zotonic_mod_import_bolt,
                text => <<"Bolt import stopped downloading media after failures in a row: is the server blocking us?">>,
                result => error,
                reason => download_stopped,
                failures => maps:get(failures, Download)
            });
        false ->
            ok
    end,
    Names = fun(R) -> [ N || {N, R1} <- Results, R1 =:= R ] end,
    #{
        fetched => length(Names(fetched)),
        unchanged => length(Names(unchanged)),
        skipped_deleted => Names(deleted),
        skipped_other_module => Names(other_module),
        failed => Names(error),
        not_fetched => Names(stopped)
    }.

import_medium(#{ name := Name, category := Cat, source := Source, props := Props } = M, Opts, Download, Context) ->
    IsDeleted = not maps:get(reimport_deleted, Opts) andalso is_deleted(Name, Context),
    case IsDeleted of
        true ->
            {deleted, Download};
        false ->
            case save(Name, Cat, Props, maps:get(update_existing, M, false), Context) of
                Saved when Saved =:= created; Saved =:= updated; Saved =:= unchanged ->
                    Id = m_rsc:rid(Name, Context),
                    {Result, Download1} = maybe_fetch(Id, Source, Download, Context),
                    ok = maybe_clear_location(Id, Source, Opts, Context),
                    {Result, Download1};
                Other ->
                    {Other, Download}
            end
    end.

%% Download when the resource has no medium yet, or when Bolt's source is
%% another file or video than the one imported before.
%% The stored source is HTML-escaped when it is saved (`&' as `&amp;').
maybe_fetch(Id, {_Type, Url} = Source, Download, Context) ->
    HasMedium = m_media:get(Id, Context) =/= undefined,
    Stored = case m_rsc:p_no_acl(Id, ?SOURCE, Context) of
        S when is_binary(S) -> z_html:unescape(S);
        _ -> undefined
    end,
    case HasMedium andalso Stored =:= Url of
        true -> {unchanged, Download};
        false -> fetch(Id, Source, Download, Context)
    end.

fetch(Id, {image, Url}, Download, Context) ->
    fetch_file(Id, Url, fun is_image_mime/1, not_an_image, Download, Context);
fetch(Id, {document, Url}, Download, Context) ->
    fetch_file(Id, Url, fun is_document_mime/1, not_a_document, Download, Context);
fetch(Id, {file, Url}, Download, Context) ->
    fetch_file(Id, Url, fun import_bolt_files:is_allowed_mime/1, not_allowed, Download, Context);
fetch(Id, {video, Url}, Download, Context) ->
    {fetch_video(Id, Url, Context), Download}.

fetch_video(Id, Url, Context) ->
    try z_media_import:update(Id, video_import(Url, Context), Context) of
        {ok, _} -> set_source(Id, Url, Context);
        {error, Reason} -> fetch_error(Id, Url, Reason)
    catch
        Class:Reason ->
            fetch_error(Id, Url, {Class, Reason})
    end.

%% The media import of a video. YouTube and Vimeo block fetches of their
%% video pages, so their metadata comes from the oEmbed API (see
%% `import_bolt_oembed'); otherwise, or without an oEmbed answer, Zotonic
%% fetches the page.
video_import(Url, Context) ->
    case import_bolt_oembed:metadata(Url, Context) of
        {ok, MD} ->
            case z_media_import:url_import_props(MD, Context) of
                {ok, [ #media_import_props{ category = video } = MI | _ ]} -> MI;
                _ -> Url
            end;
        {error, _} ->
            Url
    end.

%% mod_media_exif copies the GPS position of a photo to `location_lat' and
%% `location_lng', which can be read through the resource API. Bolt never
%% showed it, so remove it unless the option `keep_image_location' is set.
maybe_clear_location(Id, {image, _}, #{ keep_image_location := false }, Context) ->
    case {m_rsc:p_no_acl(Id, <<"location_lat">>, Context), m_rsc:p_no_acl(Id, <<"location_lng">>, Context)} of
        {undefined, undefined} ->
            ok;
        _ ->
            Clear = #{ <<"location_lat">> => undefined, <<"location_lng">> => undefined },
            {ok, Id} = m_rsc_update:update(Id, Clear, [ {is_import, true} ], Context),
            ok
    end;
maybe_clear_location(_Id, _Source, _Opts, _Context) ->
    ok.

%% Download a file and keep it only when Zotonic identifies it as the
%% expected kind of file.
fetch_file(Id, Url, IsAllowedMime, Refused, Download, Context) ->
    {Result, Download1} = import_bolt_download:replace_url(Url, Id, Download, Context),
    {check_file(Id, Url, Result, IsAllowedMime, Refused, Context), Download1}.

check_file(Id, Url, {ok, Id}, IsAllowedMime, Refused, Context) ->
    Mime = case m_media:get(Id, Context) of
        #{ <<"mime">> := M } -> M;
        _ -> undefined
    end,
    case IsAllowedMime(Mime) of
        true ->
            set_source(Id, Url, Context);
        false ->
            ?LOG_ERROR(#{
                in => zotonic_mod_import_bolt,
                text => <<"Bolt import: download has the wrong type, removed">>,
                result => error,
                reason => Refused,
                rsc_id => Id,
                url => Url,
                mime => Mime
            }),
            _ = m_media:delete(Id, Context),
            error
    end;
check_file(_Id, _Url, stopped, _IsAllowedMime, _Refused, _Context) ->
    stopped;
check_file(Id, Url, {error, Reason}, _IsAllowedMime, _Refused, _Context) ->
    fetch_error(Id, Url, Reason).

is_image_mime(<<"image/", _/binary>>) -> true;
is_image_mime(_) -> false.

is_document_mime(<<"application/pdf">>) -> true;
is_document_mime(_) -> false.

set_source(Id, Url, Context) ->
    {ok, Id} = m_rsc_update:update(Id, #{ ?SOURCE => Url }, [ {is_import, true} ], Context),
    fetched.

fetch_error(Id, Url, Reason) ->
    ?LOG_ERROR(#{
        in => zotonic_mod_import_bolt,
        text => <<"Bolt import could not fetch medium">>,
        result => error,
        reason => Reason,
        rsc_id => Id,
        url => Url
    }),
    error.

add_edge({Subject, Predicate, Object}, Context) ->
    case {m_rsc:rid(Subject, Context), m_predicate:name_to_id(Predicate, Context), m_rsc:rid(Object, Context)} of
        {SId, {ok, PId}, OId} when is_integer(SId), is_integer(OId) ->
            case m_edge:get_id(SId, PId, OId, Context) of
                undefined ->
                    {ok, _} = m_edge:insert(SId, PId, OId, Context),
                    added;
                _EdgeId ->
                    exists
            end;
        _ ->
            missing
    end.

is_import_value(undefined, _K, _DbValue) ->
    true;
is_import_value(Hashes, K, DbValue) ->
    case maps:find(K, Hashes) of
        {ok, Hash} -> hash(DbValue) =:= Hash;
        error -> DbValue =:= undefined
    end.

hash(Value) ->
    binary:encode_hex(crypto:hash(sha256, term_to_binary(Value, [ deterministic ])), lowercase).


%% Deleted resources

%% A name is deleted when no resource has it, and the latest resource with
%% that name was deleted by hand. Resources removed automatically as
%% dependents of another resource may be imported again. Same rules as
%% `m_rsc_gone:is_import_blocked/2', which works on uris instead of names.
is_deleted(Name, Context) ->
    case m_rsc:rid(Name, Context) of
        undefined ->
            case z_db:q_row("
                    select props_json->>'deletion_reason'
                    from rsc_gone
                    where name = $1
                    order by modified desc, id desc
                    limit 1",
                    [ Name ], Context)
            of
                undefined -> false;
                {<<"dependent">>} -> false;
                {_Reason} -> true
            end;
        _Id ->
            false
    end.
