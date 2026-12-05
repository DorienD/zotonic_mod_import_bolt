%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Build one record per Bolt content item from the rows of the Bolt
%% content tables (see `import_bolt_dump'). Bolt 3 dumps are handed to
%% `import_bolt3_content', which builds records of the same shape.
%%
%% A content record is a map with:
%%
%% <ul>
%%   <li>`key': the item's reference in relations and in the `names' of the
%%       mapping: the id for Bolt 4 and 5, `{ContentType, Id}' for Bolt 3
%%       (where ids are numbered per content type)</li>
%%   <li>`id', `content_type', `status', `author_id'</li>
%%   <li>`created_at', `modified_at', `published_at', `depublished_at':
%%       datetimes as stored by Bolt (in the Bolt site's timezone, not
%%       converted) or `undefined'</li>
%%   <li>`fields': the top-level fields by name</li>
%%   <li>`taxonomies': the taxonomy terms of the item</li>
%%   <li>`relations': the related content ids, in Bolt's order</li>
%% </ul>
%%
%% A field is a map with `id', `name', `type', `sortorder', `values' and
%% `children'. The `values' map has the JSON-decoded value per locale, exactly
%% as Bolt stored it (Bolt 4 wraps most values in a list). The `children' of
%% a collection or set are fields again, in Bolt's order. Bolt 3 fields also
%% have `escaped => false': their plain text is not HTML-escaped.
%%
%% The data has a `version': 3 for Bolt 3, 4 for Bolt 4 and 5.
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

-module(import_bolt_content).

-export([
    from_tables/1,
    from_tables/2,
    summary/1
]).

-export_type([
    data/0,
    content/0,
    key/0,
    field/0,
    taxonomy/0,
    media/0
]).

-type data() :: #{
    version := 3 | 4,
    content := [ content() ],
    taxonomies := [ taxonomy() ],
    media := [ media() ]
}.
-type content() :: #{ atom() => term() }.
-type key() :: integer() | {binary(), integer()}.
-type field() :: #{
    id := integer(),
    name := binary(),
    type := binary(),
    sortorder := integer(),
    values := #{ binary() => term() },
    children := [ field() ],
    escaped => boolean()
}.
-type taxonomy() :: #{ id := integer(), type := binary(), slug := binary(), name := binary(), sortorder := integer() }.
-type media() :: #{ atom() => term() }.

%% Media columns that are kept, the dates are converted to datetimes.
-define(MEDIA_COLUMNS, [
    {id, <<"id">>},
    {location, <<"location">>},
    {path, <<"path">>},
    {filename, <<"filename">>},
    {type, <<"type">>},
    {width, <<"width">>},
    {height, <<"height">>},
    {filesize, <<"filesize">>},
    {title, <<"title">>},
    {description, <<"description">>},
    {original_filename, <<"original_filename">>},
    {copyright, <<"copyright">>}
]).


%% @doc Combine the rows of the content tables into content records, taxonomy
%% terms and media.
-spec from_tables(Tables) -> Data
    when
        Tables :: import_bolt_dump:tables(),
        Data :: data().
from_tables(Tables) ->
    from_tables(Tables, #{}).

%% @doc Like `from_tables/1'. Option `locale': the locale of Bolt 3 values,
%% which are not translated (default `<<"en">>').
-spec from_tables(Tables, Options) -> Data
    when
        Tables :: import_bolt_dump:tables(),
        Options :: #{ locale => binary() },
        Data :: data().
from_tables(Tables, Options) ->
    case import_bolt3_content:is_bolt3(Tables) of
        true -> import_bolt3_content:from_tables(Tables, Options);
        false -> from_bolt4_tables(Tables)
    end.

from_bolt4_tables(Tables) ->
    Rows = fun(T) -> maps:get(T, Tables, []) end,
    Taxonomies = [ taxonomy(R) || R <- Rows(<<"taxonomy">>) ],
    TaxonomyById = maps:from_list([ {Id, T} || #{ id := Id } = T <- Taxonomies ]),
    FieldsByContent = fields_by_content(Rows(<<"field">>), Rows(<<"field_translation">>)),
    TaxonomiesByContent = group(
        <<"content_id">>,
        fun(#{ <<"taxonomy_id">> := TId }) -> maps:get(TId, TaxonomyById, undefined) end,
        Rows(<<"taxonomy_content">>)),
    RelationsByContent = group(
        <<"from_content_id">>,
        fun(#{ <<"to_content_id">> := To, <<"position">> := Pos }) -> {Pos, To} end,
        Rows(<<"relation">>)),
    Content = [
        content(R, FieldsByContent, TaxonomiesByContent, RelationsByContent)
        || R <- Rows(<<"content">>)
    ],
    #{
        version => 4,
        content => lists:sort(fun(#{ id := A }, #{ id := B }) -> A =< B end, Content),
        taxonomies => Taxonomies,
        media => [ media(R) || R <- Rows(<<"media">>) ]
    }.

%% @doc Counts per content type, status and locale, to check a dump before
%% importing it.
-spec summary(Data) -> Summary
    when
        Data :: data(),
        Summary :: #{ atom() => non_neg_integer() | #{ binary() => non_neg_integer() } }.
summary(#{ content := Content, taxonomies := Taxonomies, media := Media } = Data) ->
    Fields = lists:flatmap(fun(#{ fields := F }) -> all_fields(maps:values(F)) end, Content),
    #{
        version => maps:get(version, Data, 4),
        content => length(Content),
        content_types => count([ T || #{ content_type := T } <- Content ]),
        statuses => count([ S || #{ status := S } <- Content ]),
        fields => length(Fields),
        locales => count(lists:flatmap(fun(#{ values := V }) -> maps:keys(V) end, Fields)),
        taxonomy_types => count([ T || #{ type := T } <- Taxonomies ]),
        relations => lists:sum([ length(R) || #{ relations := R } <- Content ]),
        media => length(Media)
    }.


%% Content

content(Row, FieldsByContent, TaxonomiesByContent, RelationsByContent) ->
    Id = maps:get(<<"id">>, Row),
    Taxonomies = [ T || T <- maps:get(Id, TaxonomiesByContent, []), T =/= undefined ],
    Relations = [ To || {_Pos, To} <- lists:sort(maps:get(Id, RelationsByContent, [])) ],
    #{
        key => Id,
        id => Id,
        content_type => maps:get(<<"content_type">>, Row),
        status => maps:get(<<"status">>, Row),
        author_id => maps:get(<<"author_id">>, Row, undefined),
        created_at => datetime(maps:get(<<"created_at">>, Row, undefined)),
        modified_at => datetime(maps:get(<<"modified_at">>, Row, undefined)),
        published_at => datetime(maps:get(<<"published_at">>, Row, undefined)),
        depublished_at => datetime(maps:get(<<"depublished_at">>, Row, undefined)),
        fields => maps:get(Id, FieldsByContent, #{}),
        taxonomies => lists:sort(fun taxonomy_order/2, Taxonomies),
        relations => Relations
    }.

taxonomy_order(#{ type := TA, sortorder := SA, slug := A }, #{ type := TB, sortorder := SB, slug := B }) ->
    {TA, SA, A} =< {TB, SB, B}.

taxonomy(Row) ->
    #{
        id => maps:get(<<"id">>, Row),
        type => maps:get(<<"type">>, Row),
        slug => maps:get(<<"slug">>, Row),
        name => maps:get(<<"name">>, Row),
        sortorder => maps:get(<<"sortorder">>, Row, 0)
    }.

media(Row) ->
    M = maps:from_list([ {K, maps:get(C, Row, undefined)} || {K, C} <- ?MEDIA_COLUMNS ]),
    M#{
        created_at => datetime(maps:get(<<"created_at">>, Row, undefined)),
        modified_at => datetime(maps:get(<<"modified_at">>, Row, undefined))
    }.


%% Fields

%% Returns a map from content id to its top-level fields by name. Collections
%% and sets get their child fields in `children'.
fields_by_content(FieldRows, TranslationRows) ->
    Values = lists:foldl(
        fun(#{ <<"translatable_id">> := FId, <<"locale">> := Locale, <<"value">> := V }, Acc) ->
            FieldValues = maps:get(FId, Acc, #{}),
            Acc#{ FId => FieldValues#{ Locale => decode(V) } }
        end,
        #{},
        TranslationRows),
    Fields = [ field(R, Values) || R <- FieldRows ],
    ByParent = group(parent_id, fun(F) -> F end, Fields),
    TopLevel = [ F || #{ parent_id := undefined } = F <- Fields ],
    ByContent = group(content_id, fun(F) -> F end, TopLevel),
    maps:map(
        fun(_ContentId, Fs) ->
            lists:foldl(
                fun(#{ name := Name } = F, Acc) ->
                    case maps:is_key(Name, Acc) of
                        true -> Acc;
                        false -> Acc#{ Name => tree(F, ByParent) }
                    end
                end,
                #{},
                sort_fields(Fs))
        end,
        ByContent).

field(Row, Values) ->
    Id = maps:get(<<"id">>, Row),
    #{
        id => Id,
        content_id => maps:get(<<"content_id">>, Row),
        parent_id => maps:get(<<"parent_id">>, Row, undefined),
        name => maps:get(<<"name">>, Row),
        type => maps:get(<<"type">>, Row),
        sortorder => maps:get(<<"sortorder">>, Row, 0),
        values => maps:get(Id, Values, #{})
    }.

%% Attach the child fields, recursively, and drop the internal ids. A field
%% id is unique, so the recursion ends.
tree(#{ id := Id } = F, ByParent) ->
    Children = [ tree(C, ByParent) || C <- sort_fields(maps:get(Id, ByParent, [])) ],
    maps:without([ content_id, parent_id ], F#{ children => Children }).

sort_fields(Fs) ->
    lists:sort(fun(#{ sortorder := SA, id := A }, #{ sortorder := SB, id := B }) -> {SA, A} =< {SB, B} end, Fs).

all_fields(Fields) ->
    lists:flatmap(fun(#{ children := C } = F) -> [ F | all_fields(C) ] end, Fields).

%% Bolt stores field values as JSON. Keep the text if it is not valid JSON.
decode(Value) when is_binary(Value) ->
    try
        jsx:decode(Value, [ return_maps ])
    catch
        error:_ -> Value
    end;
decode(Value) ->
    Value.


%% Helpers

%% Group rows (or maps) by a key, keeping the original order within a group.
group(Key, Fun, Items) ->
    Groups = lists:foldl(
        fun(Item, Acc) ->
            K = maps:get(Key, Item, undefined),
            Acc#{ K => [ Fun(Item) | maps:get(K, Acc, []) ] }
        end,
        #{},
        Items),
    maps:map(fun(_K, L) -> lists:reverse(L) end, Groups).

count(Items) ->
    lists:foldl(fun(I, Acc) -> Acc#{ I => maps:get(I, Acc, 0) + 1 } end, #{}, Items).

%% MySQL DATETIME text to an Erlang datetime. DATETIME columns are not
%% converted by MySQL's session time zone, so this is the Bolt site's local
%% time; the import converts it.
datetime(<<Y:4/binary, "-", M:2/binary, "-", D:2/binary, " ", H:2/binary, ":", I:2/binary, ":", S:2/binary, _/binary>>) ->
    Date = {binary_to_integer(Y), binary_to_integer(M), binary_to_integer(D)},
    case calendar:valid_date(Date) of
        true -> {Date, {binary_to_integer(H), binary_to_integer(I), binary_to_integer(S)}};
        false -> undefined
    end;
datetime(_) ->
    undefined.
