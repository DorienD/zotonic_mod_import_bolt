%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Build content records from the tables of a Bolt 3 dump, in the same
%% shape as `import_bolt_content' does for Bolt 4 and 5, so the mapping and
%% the import work the same for every version.
%%
%% Bolt 3 differs from Bolt 4:
%%
%% <ul>
%%   <li>Every content type has its own table, with a column per field. Ids
%%       are numbered per table, so an item's `key' is `{ContentType, Id}'.
%%       Relations use these keys.</li>
%%   <li>Values are not translated: every field has one value, under the
%%       `locale' option (default `<<"en">>'). Plain text is stored as typed,
%%       not HTML-escaped; fields have `escaped => false'.</li>
%%   <li>Repeater and block fields are rows in `field_value'. A repeater
%%       becomes a field of type `repeater' with a `set' child per item, in
%%       item order; each set has a child field per sub-field. The set's name
%%       is the block name for block fields, else `item'.</li>
%%   <li>Taxonomy terms are stored per item in `taxonomy'; they are combined
%%       into one term per taxonomy type and slug, numbered from 1.</li>
%%   <li>Images and files are JSON (`{"file": "2020-08/photo.jpg"}'), videos
%%       oEmbed JSON with a `url'. JSON values are decoded.</li>
%%   <li>There is no media table.</li>
%% </ul>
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

-module(import_bolt3_content).

-export([
    from_tables/2,
    is_bolt3/1
]).

%% Columns of a content type table that are not fields.
-define(META_COLUMNS, [
    <<"id">>, <<"datecreated">>, <<"datechanged">>, <<"datepublish">>,
    <<"datedepublish">>, <<"ownerid">>, <<"status">>
]).

%% @doc True when the tables are from a Bolt 3 dump: there are content type
%% tables and no Bolt 4 content.
-spec is_bolt3(Tables) -> boolean()
    when
        Tables :: import_bolt_dump:tables().
is_bolt3(Tables) ->
    maps:get(<<"content">>, Tables, []) =:= []
        andalso lists:any(fun({content_type, _}) -> true; (_) -> false end, maps:keys(Tables)).

%% @doc Combine the rows of a Bolt 3 dump into content records and taxonomy
%% terms. Option `locale': the locale of the values (default `<<"en">>').
-spec from_tables(Tables, Options) -> Data
    when
        Tables :: import_bolt_dump:tables(),
        Options :: map(),
        Data :: import_bolt_content:data().
from_tables(Tables, Options) ->
    Locale = maps:get(locale, Options, <<"en">>),
    TaxRows = maps:get(<<"taxonomy">>, Tables, []),
    Terms = terms(TaxRows),
    TermsByContent = terms_by_content(TaxRows, Terms),
    Repeaters = repeaters(maps:get(<<"field_value">>, Tables, []), Locale),
    Relations = relations(maps:get(<<"relations">>, Tables, [])),
    Content = lists:append([
        [ content(Type, Row, Locale, Repeaters, TermsByContent, Relations) || Row <- Rows ]
        || {{content_type, Type}, Rows} <- lists:sort(maps:to_list(Tables))
    ]),
    #{
        version => 3,
        content => Content,
        taxonomies => [ T || {_, T} <- lists:sort(maps:to_list(Terms)) ],
        media => []
    }.


%% Content

content(Type, Row, Locale, Repeaters, TermsByContent, Relations) ->
    Id = maps:get(<<"id">>, Row),
    Key = {Type, Id},
    Columns = [
        {Name, column_field(Name, V, Locale)}
        || {Name, V} <- lists:sort(maps:to_list(Row)),
           not lists:member(Name, ?META_COLUMNS)
    ],
    Fields = maps:merge(maps:from_list(Columns), maps:get(Key, Repeaters, #{})),
    #{
        key => Key,
        id => Id,
        content_type => Type,
        status => maps:get(<<"status">>, Row, undefined),
        author_id => maps:get(<<"ownerid">>, Row, undefined),
        created_at => datetime(maps:get(<<"datecreated">>, Row, undefined)),
        modified_at => datetime(maps:get(<<"datechanged">>, Row, undefined)),
        published_at => datetime(maps:get(<<"datepublish">>, Row, undefined)),
        depublished_at => datetime(maps:get(<<"datedepublish">>, Row, undefined)),
        fields => Fields,
        taxonomies => maps:get(Key, TermsByContent, []),
        relations => maps:get(Key, Relations, [])
    }.

column_field(Name, Value, Locale) ->
    field(Name, <<"column">>, 0, values(Locale, decode(Value)), []).

field(Name, Type, Sortorder, Values, Children) ->
    #{
        id => 0,
        name => Name,
        type => Type,
        sortorder => Sortorder,
        values => Values,
        children => Children,
        escaped => false
    }.

values(_Locale, undefined) -> #{};
values(Locale, V) -> #{ Locale => V }.


%% Repeaters and blocks: rows of `field_value'

%% Returns #{ {Type, Id} => #{ FieldName => RepeaterField } }.
repeaters(Rows, Locale) ->
    ByField = group(
        fun(R) -> {{maps:get(<<"contenttype">>, R), maps:get(<<"content_id">>, R)}, maps:get(<<"name">>, R)} end,
        Rows),
    maps:fold(
        fun({Key, Name}, FieldRows, Acc) ->
            Field = field(Name, <<"repeater">>, 0, #{}, items(FieldRows, Locale)),
            Acc#{ Key => (maps:get(Key, Acc, #{}))#{ Name => Field } }
        end,
        #{},
        ByField).

items(Rows, Locale) ->
    ByGroup = group(fun(R) -> maps:get(<<"grouping">>, R, 0) end, Rows),
    [
        begin
            [ First | _ ] = Sorted = lists:sort(fun row_order/2, GroupRows),
            SetName = case maps:get(<<"block">>, First, undefined) of
                B when is_binary(B), B =/= <<>> -> B;
                _ -> <<"item">>
            end,
            Children = [
                field(maps:get(<<"fieldname">>, R), maps:get(<<"fieldtype">>, R),
                      N, values(Locale, field_value(R)), [])
                || {N, R} <- lists:zip(lists:seq(0, length(Sorted) - 1), Sorted)
            ],
            field(SetName, <<"set">>, Grouping, #{}, Children)
        end
        || {Grouping, GroupRows} <- lists:sort(maps:to_list(ByGroup))
    ].

row_order(A, B) ->
    maps:get(<<"id">>, A, 0) =< maps:get(<<"id">>, B, 0).

%% The value of a `field_value' row, from the column for its field type.
%% Lists are in `value_json_array', but a select with one value is stored as
%% text (`nieuws/49'); the array then has its default `[]'.
field_value(#{ <<"fieldtype">> := <<"checkbox">> } = R) ->
    maps:get(<<"value_boolean">>, R, 0) =:= 1;
field_value(#{ <<"fieldtype">> := T } = R)
    when T =:= <<"select">>; T =:= <<"multiselect">>; T =:= <<"imagelist">>; T =:= <<"filelist">> ->
    case decode(maps:get(<<"value_json_array">>, R, undefined)) of
        [ _ | _ ] = L -> L;
        _ -> first_value(R)
    end;
field_value(R) ->
    first_value(R).

first_value(R) ->
    Columns = [
        <<"value_text">>, <<"value_string">>, <<"value_datetime">>, <<"value_date">>,
        <<"value_integer">>, <<"value_float">>, <<"value_decimal">>
    ],
    case [ V || C <- Columns, V <- [ maps:get(C, R, undefined) ], V =/= undefined, V =/= <<>> ] of
        [ V | _ ] -> decode(V);
        [] -> undefined
    end.


%% Taxonomies and relations

%% One term per {taxonomy type, slug}, numbered from 1 in sorted order.
terms(Rows) ->
    Unique = lists:usort([
        {maps:get(<<"taxonomytype">>, R), maps:get(<<"slug">>, R), maps:get(<<"name">>, R, undefined), sortorder(R)}
        || R <- Rows
    ]),
    Firsts = lists:foldl(
        fun({Type, Slug, Name, Sort}, Acc) ->
            case maps:is_key({Type, Slug}, Acc) of
                true -> Acc;
                false -> Acc#{ {Type, Slug} => {Name, Sort} }
            end
        end,
        #{},
        Unique),
    Sorted = lists:sort(maps:to_list(Firsts)),
    maps:from_list([
        {TypeSlug, #{ id => N, type => Type, slug => Slug, name => name(Name, Slug), sortorder => Sort }}
        || {N, {{Type, Slug} = TypeSlug, {Name, Sort}}} <- lists:zip(lists:seq(1, length(Sorted)), Sorted)
    ]).

terms_by_content(Rows, Terms) ->
    ByContent = group(fun(R) -> {maps:get(<<"contenttype">>, R), maps:get(<<"content_id">>, R)} end, Rows),
    maps:map(
        fun(_Key, Rs) ->
            lists:usort([ maps:get({maps:get(<<"taxonomytype">>, R), maps:get(<<"slug">>, R)}, Terms) || R <- Rs ])
        end,
        ByContent).

relations(Rows) ->
    Sorted = lists:sort(fun row_order/2, Rows),
    ByFrom = group(fun(R) -> {maps:get(<<"from_contenttype">>, R), maps:get(<<"from_id">>, R)} end, Sorted),
    maps:map(
        fun(_From, Rs) -> [ {maps:get(<<"to_contenttype">>, R), maps:get(<<"to_id">>, R)} || R <- Rs ] end,
        ByFrom).

sortorder(R) ->
    case maps:get(<<"sortorder">>, R, 0) of
        N when is_integer(N) -> N;
        _ -> 0
    end.

name(Name, _Slug) when is_binary(Name), Name =/= <<>> -> Name;
name(_, Slug) -> Slug.


%% Helpers

%% Group items by a key, keeping their order.
group(KeyFun, Items) ->
    Groups = lists:foldl(
        fun(Item, Acc) ->
            K = KeyFun(Item),
            Acc#{ K => [ Item | maps:get(K, Acc, []) ] }
        end,
        #{},
        Items),
    maps:map(fun(_K, L) -> lists:reverse(L) end, Groups).

%% JSON objects and arrays are decoded; other values are kept.
decode(<<C, _/binary>> = V) when C =:= ${; C =:= $[ ->
    try
        jsx:decode(V, [ return_maps ])
    catch
        error:_ -> V
    end;
decode(V) ->
    V.

datetime(<<Y:4/binary, "-", M:2/binary, "-", D:2/binary, " ", H:2/binary, ":", I:2/binary, ":", S:2/binary, _/binary>>) ->
    Date = {binary_to_integer(Y), binary_to_integer(M), binary_to_integer(D)},
    case calendar:valid_date(Date) of
        true -> {Date, {binary_to_integer(H), binary_to_integer(I), binary_to_integer(S)}};
        false -> undefined
    end;
datetime(_) ->
    undefined.
