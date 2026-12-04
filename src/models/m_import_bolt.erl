%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Import a Bolt CMS 4 dump into Zotonic.
%%
%% The mapped content is collected in a `#datamodel{}' (see `datamodel/3',
%% which changes nothing) and then saved resource by resource:
%%
%% <ul>
%%   <li>New items are created, named and marked as installed by
%%       `mod_import_bolt'.</li>
%%   <li>Running the import again updates what changed in Bolt and adds new
%%       items.</li>
%%   <li>A property an editor changed in Zotonic is kept. For each imported
%%       property the import remembers a hash of the value as saved in the
%%       database (`import_bolt_hashes'); a property is only overwritten
%%       while its value still has that hash.</li>
%%   <li>Items that an editor deleted in Zotonic are not imported again,
%%       unless the option `reimport_deleted' is set.</li>
%%   <li>Existing resources that another module installed are only updated
%%       when the site mapping asks for it (`update_existing'). The first
%%       import then sets all mapped properties.</li>
%%   <li>Edges are added, never removed.</li>
%% </ul>
%%
%% `z_datamodel:manage/3' is not used to save: it stores its own record of
%% the installed values escaped once more than the database values, so texts
%% with `&' or an apostrophe would count as changed by an editor and never
%% be updated again.
%%
%% Sites map their own content types and fields with the notifications in
%% `include/mod_import_bolt.hrl'. Start an import from `bin/zotonic shell':
%%
%% ```
%% m_import_bolt:import("/path/to/bolt.sql", #{ timezone => <<"Europe/Amsterdam">> },
%%                      z_acl:sudo(z:c(mysite))).
%% '''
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

%% @doc Nothing is exposed to templates or the API.
-spec m_get(Path, Msg, Context) -> {error, unknown_path}
    when
        Path :: list(),
        Msg :: zotonic_model:opt_msg(),
        Context :: z:context().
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
        Reason :: eacces | term().
import(Filename, Options, Context) ->
    case z_acl:is_allowed(use, ?MODULE_NAME, Context) of
        true ->
            Opts = import_bolt_map:options(Options),
            case mod_import_bolt:read(Filename, maps:with([ prefix ], Opts)) of
                {ok, Data} -> import_data(Data, Opts, Context);
                {error, _} = Error -> Error
            end;
        false ->
            {error, eacces}
    end.

import_data(Data, Opts, Context) ->
    ContextSudo = z_acl:sudo(Context),
    {#datamodel{ resources = Rscs, edges = Edges }, Report} = datamodel(Data, Opts, ContextSudo),
    {Keep, Deleted} = case maps:get(reimport_deleted, Opts) of
        true -> {Rscs, []};
        false -> lists:partition(fun({Name, _, _}) -> not is_deleted(Name, ContextSudo) end, Rscs)
    end,
    UpdateNames = maps:get(update_existing, Report),
    Results = [
        {Name, save(Name, Cat, Props, lists:member(Name, UpdateNames), ContextSudo)}
        || {Name, Cat, Props} <- Keep
    ],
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
        edges_added => EdgesAdded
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
        [ {Id, Name} || {#{ id := Id }, #{ name := Name }} <- Items ]
        ++ [ {{taxonomy, Id}, Name} || {#{ id := Id }, #{ name := Name }} <- Terms ]),
    TermRscs = [
        {Name, Cat, import_bolt_map:taxonomy_props(T, Opts)}
        || {T, #{ name := Name, category := Cat }} <- Terms
    ],
    Mapped = [ content_props(C, R, Names, Opts, Context) || {C, R} <- Items ],
    ContentRscs = [ {Name, Cat, Props} || {Name, Cat, Props, _Edges} <- Mapped ],
    Edges = [ {Name, Pred, Object} || {Name, _, _, Es} <- Mapped, {Pred, Object} <- Es ],
    Datamodel = #datamodel{
        resources = TermRscs ++ ContentRscs,
        edges = Edges
    },
    Report = #{
        update_existing => [ Name || {_, #{ name := Name, update_existing := true }} <- Items ],
        content => length(Content),
        content_mapped => length(Items),
        content_skipped => length(Content) - length(Items),
        taxonomies_mapped => length(Terms),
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

content_props(Content, #{ name := Name, category := Cat }, Names, Opts, Context) ->
    Acc0 = #{
        props => import_bolt_map:props(Content, Opts),
        edges => import_bolt_map:edges(Content, Names, Opts)
    },
    Notification = #import_bolt_props{
        content = Content,
        name = Name,
        category = Cat,
        names = Names,
        options = Opts
    },
    #{ props := Props, edges := Edges } = z_notifier:foldl(Notification, Acc0, Context),
    {Name, Cat, Props, Edges}.


%% Saving

%% Create or update one resource. Returns created, updated, unchanged,
%% other_module (installed by another module, not asked to update) or error.
save(Name, Cat, Props, IsUpdateExisting, Context) ->
    case m_rsc:rid(Name, Context) of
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
