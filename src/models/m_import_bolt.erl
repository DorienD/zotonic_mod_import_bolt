%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Import a Bolt CMS 4 dump into Zotonic.
%%
%% The import builds a `#datamodel{}' and installs it with
%% `z_datamodel:manage/3' as `mod_import_bolt', like the WordPress import:
%%
%% <ul>
%%   <li>Running the import again updates changed items and adds new ones.</li>
%%   <li>Properties changed by an editor in Zotonic are kept (`managed_props').</li>
%%   <li>Items that an editor deleted in Zotonic are not imported again,
%%       unless the option `reimport_deleted' is set.</li>
%% </ul>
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
    {#datamodel{ resources = Rscs } = Datamodel, Report} = datamodel(Data, Opts, Context),
    {Keep, Deleted} = case maps:get(reimport_deleted, Opts) of
        true -> {Rscs, []};
        false -> lists:partition(fun({Name, _, _}) -> not is_deleted(Name, Context) end, Rscs)
    end,
    Existing = [ N || {N, _, _} <- Keep, m_rsc:rid(N, Context) =/= undefined ],
    ok = z_datamodel:manage(?MODULE_NAME, Datamodel#datamodel{ resources = Keep }, Context),
    Result = Report#{
        resources => length(Keep),
        created => length(Keep) - length(Existing),
        existing => length(Existing),
        skipped_deleted => [ N || {N, _, _} <- Deleted ]
    },
    ?LOG_INFO(#{
        in => zotonic_mod_import_bolt,
        text => <<"Bolt import done">>,
        result => ok,
        resources => length(Keep),
        created => maps:get(created, Result),
        skipped_deleted => length(Deleted)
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
